using System.Security.Cryptography;
using Microsoft.EntityFrameworkCore;
using Ojas.Api.Common;
using Ojas.Api.Data;
using Ojas.Api.Features.Catalog;
using Ojas.Api.Realtime;

namespace Ojas.Api.Features.Orders;

public class OrderService(AppDbContext db, IOrderNotifier notifier, Features.Notifications.OrderAlerts alerts, ILogger<OrderService> logger)
{
    public IQueryable<Order> WithDetails() =>
        db.Orders.Include(o => o.Items).Include(o => o.History).Include(o => o.Customer).Include(o => o.Store).Include(o => o.Rider);

    public async Task<Order> GetAsync(Guid id, CancellationToken ct) =>
        await WithDetails().FirstOrDefaultAsync(o => o.Id == id, ct) ?? throw AppException.NotFound("Order");

    /// <summary>
    /// Checkout. In one transaction: reserve stock for every cart line (atomic "quantity >= n" update so two
    /// customers can never buy the last unit twice), create the order, and empty the cart.
    /// </summary>
    public async Task<Order> PlaceAsync(Guid customerId, PlaceOrderBody body, CancellationToken ct)
    {
        var address = await db.Addresses.AsNoTracking().FirstOrDefaultAsync(a => a.Id == body.AddressId && a.UserId == customerId, ct)
            ?? throw AppException.NotFound("Address");

        var store = await StoreLocator.FindAsync(db, address.Latitude, address.Longitude, ct)
            ?? throw new AppException(422, "not_serviceable", "Sorry, we don't deliver to this address yet.");

        if (body.SlotType == DeliverySlotType.Scheduled)
        {
            var at = body.ScheduledFor ?? throw AppException.BadRequest("slot_required", "Pick a delivery slot.");
            var now = DateTimeOffset.UtcNow;
            if (at < now.AddMinutes(30) || at > now.AddDays(2))
                throw AppException.BadRequest("invalid_slot", "Scheduled slots must be between 30 minutes and 2 days from now.");
        }

        var strategy = db.Database.CreateExecutionStrategy();
        var order = await strategy.ExecuteAsync(async () =>
        {
            db.ChangeTracker.Clear(); // safe to re-run if the connection drops and the strategy retries
            await using var tx = await db.Database.BeginTransactionAsync(ct);

            var cart = await db.CartItems.Where(c => c.UserId == customerId).Include(c => c.Product).ToListAsync(ct);
            if (cart.Count == 0) throw AppException.BadRequest("cart_empty", "Your cart is empty.");
            var inactive = cart.FirstOrDefault(c => !c.Product!.IsActive);
            if (inactive is not null)
                throw AppException.Conflict("product_unavailable", $"{inactive.Product!.Name} is no longer sold. Remove it from your cart.");

            foreach (var line in cart)
            {
                var reserved = await db.Inventory
                    .Where(i => i.StoreId == store.Id && i.ProductId == line.ProductId && i.Quantity >= line.Quantity)
                    .ExecuteUpdateAsync(s => s.SetProperty(i => i.Quantity, i => i.Quantity - line.Quantity)
                                              .SetProperty(i => i.UpdatedAt, DateTimeOffset.UtcNow), ct);
                if (reserved == 0)
                    throw AppException.Conflict("out_of_stock", $"Only limited stock of {line.Product!.Name} is left. Reduce the quantity and try again.");
            }

            var subtotal = cart.Sum(c => c.Product!.Price * c.Quantity);
            var fees = Pricing.Fees(subtotal);
            var online = body.PaymentMethod == PaymentMethod.Online;
            var o = new Order
            {
                OrderNumber = NewOrderNumber(),
                CustomerId = customerId,
                StoreId = store.Id,
                Status = online ? OrderStatus.PendingPayment : OrderStatus.Placed,
                SlotType = body.SlotType,
                ScheduledFor = body.SlotType == DeliverySlotType.Scheduled ? body.ScheduledFor : null,
                AddressText = FormatAddress(address),
                DeliveryLatitude = address.Latitude,
                DeliveryLongitude = address.Longitude,
                Subtotal = subtotal,
                DeliveryFee = fees.Delivery,
                HandlingFee = fees.Handling,
                Total = subtotal + fees.Delivery + fees.Handling,
                PaymentMethod = body.PaymentMethod,
                PaymentStatus = PaymentStatus.Pending,
                DeliveryCode = RandomNumberGenerator.GetInt32(1000, 10000).ToString(),
                Items = cart.Select(c => new OrderItem
                {
                    ProductId = c.ProductId,
                    ProductName = c.Product!.Name,
                    Unit = c.Product.Unit,
                    ImageUrl = c.Product.ImageUrl,
                    Icon = c.Product.Icon,
                    UnitPrice = c.Product.Price,
                    Quantity = c.Quantity,
                    LineTotal = c.Product.Price * c.Quantity,
                }).ToList(),
            };
            o.History.Add(new OrderStatusEvent { Status = o.Status, ByUserId = customerId, Note = online ? "Waiting for payment" : "Order placed" });
            db.Orders.Add(o);
            db.CartItems.RemoveRange(cart);
            await db.SaveChangesAsync(ct);
            await tx.CommitAsync(ct);
            return o;
        });

        logger.LogInformation("Order {OrderNumber} placed by {CustomerId} at store {StoreId}", order.OrderNumber, customerId, store.Id);
        var full = await GetAsync(order.Id, ct);
        await notifier.OrderChangedAsync(full);
        await alerts.OrderChangedAsync(full, previous: null, riderAssigned: false, byUserId: customerId, ct);
        return full;
    }

    /// <summary>Moves an order along the workflow and records who did it. Callers check permissions first.</summary>
    public async Task<Order> TransitionAsync(Order order, OrderAction action, Guid byUserId, string? note, CancellationToken ct)
    {
        var previous = order.Status;
        var next = OrderWorkflow.Apply(order.Status, action);
        var strategy = db.Database.CreateExecutionStrategy();
        await strategy.ExecuteAsync(async () =>
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            if (OrderWorkflow.ReleasesStock(action))
            {
                foreach (var item in order.Items)
                    await db.Inventory.Where(i => i.StoreId == order.StoreId && i.ProductId == item.ProductId)
                        .ExecuteUpdateAsync(s => s.SetProperty(i => i.Quantity, i => i.Quantity + item.Quantity), ct);
                order.CancelReason = note;
                if (order.PaymentStatus == PaymentStatus.Paid) order.PaymentStatus = PaymentStatus.Refunded; // mock refund
            }

            order.Status = next;
            order.UpdatedAt = DateTimeOffset.UtcNow;
            if (next == OrderStatus.Delivered)
            {
                order.DeliveredAt = order.UpdatedAt;
                if (order.PaymentMethod == PaymentMethod.CashOnDelivery) order.PaymentStatus = PaymentStatus.Paid; // cash collected
            }
            // Added through the DbSet: a new child with a preset Guid key would otherwise be treated as an existing row.
            db.OrderStatusEvents.Add(new OrderStatusEvent { OrderId = order.Id, Status = next, ByUserId = byUserId, Note = note });
            await db.SaveChangesAsync(ct); // throws DbUpdateConcurrencyException (→ 409) if someone else moved it first
            await tx.CommitAsync(ct);
        });

        await notifier.OrderChangedAsync(order);
        await alerts.OrderChangedAsync(order, previous, riderAssigned: false, byUserId, ct);
        return order;
    }

    /// <summary>Rider takes an order. The xmin concurrency token makes sure only one rider wins.</summary>
    public async Task<Order> ClaimAsync(Guid orderId, Guid riderId, CancellationToken ct)
    {
        var order = await GetAsync(orderId, ct);
        if (order.RiderId is not null)
            throw AppException.Conflict("already_assigned", order.RiderId == riderId ? "You already have this order." : "Another rider took this order.");
        if (!OrderWorkflow.ClaimableByRider.Contains(order.Status))
            throw AppException.Conflict("not_claimable", "This order is not ready for a rider.");

        var busy = await db.Orders.AnyAsync(o => o.RiderId == riderId && OrderWorkflow.Active.Contains(o.Status), ct);
        if (busy) throw AppException.Conflict("rider_busy", "Finish your current delivery first.");

        order.RiderId = riderId;
        order.UpdatedAt = DateTimeOffset.UtcNow;
        db.OrderStatusEvents.Add(new OrderStatusEvent { OrderId = order.Id, Status = order.Status, ByUserId = riderId, Note = "Rider assigned" });
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { throw AppException.Conflict("already_assigned", "Another rider took this order."); }

        await db.Entry(order).Reference(o => o.Rider).LoadAsync(ct);
        await notifier.OrderChangedAsync(order);
        await alerts.OrderChangedAsync(order, order.Status, riderAssigned: true, riderId, ct);
        return order;
    }

    /// <summary>Cancels online-payment orders that were never paid, releasing their stock. Run by a background job.</summary>
    public async Task<int> ExpireUnpaidAsync(TimeSpan olderThan, CancellationToken ct)
    {
        var cutoff = DateTimeOffset.UtcNow - olderThan;
        var stale = await WithDetails().Where(o => o.Status == OrderStatus.PendingPayment && o.CreatedAt < cutoff).Take(50).ToListAsync(ct);
        foreach (var o in stale)
        {
            try { await TransitionAsync(o, OrderAction.Cancel, o.CustomerId, "Payment not completed in time", ct); }
            catch (Exception ex) { logger.LogWarning(ex, "Could not expire order {OrderId}", o.Id); }
        }
        return stale.Count;
    }

    private static string NewOrderNumber()
    {
        const string alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"; // no 0/O/1/I to avoid confusion on the phone
        Span<char> chars = stackalloc char[8];
        for (var i = 0; i < chars.Length; i++) chars[i] = alphabet[RandomNumberGenerator.GetInt32(alphabet.Length)];
        return "OJ" + new string(chars);
    }

    private static string FormatAddress(Address a) =>
        string.Join(", ", new[] { $"{a.Label}: {a.Line1}", a.Line2, a.City, a.Pincode }.Where(s => !string.IsNullOrWhiteSpace(s)));
}

/// <summary>Every minute, cancel online orders whose payment never completed (15 min window).</summary>
public class UnpaidOrderExpiryJob(IServiceScopeFactory scopes, ILogger<UnpaidOrderExpiryJob> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMinutes(1));
        while (await timer.WaitForNextTickAsync(stoppingToken))
        {
            try
            {
                using var scope = scopes.CreateScope();
                var n = await scope.ServiceProvider.GetRequiredService<OrderService>().ExpireUnpaidAsync(TimeSpan.FromMinutes(15), stoppingToken);
                if (n > 0) logger.LogInformation("Expired {Count} unpaid orders", n);
            }
            catch (Exception ex) when (!stoppingToken.IsCancellationRequested)
            {
                logger.LogWarning(ex, "Unpaid order expiry failed; will retry next minute");
            }
        }
    }
}
