using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Nimbu.Api.Common;
using Nimbu.Api.Data;
using Nimbu.Api.Features.Inventory;
using Nimbu.Api.Realtime;

namespace Nimbu.Api.Features.Orders;

public static class OrderQueries
{
    public static IQueryable<OrderSummaryDto> Summaries(this IQueryable<Order> q) =>
        q.Select(o => new OrderSummaryDto(o.Id, o.OrderNumber, o.Status.ToString(), o.SlotType.ToString(), o.ScheduledFor,
            o.Total, o.PaymentMethod.ToString(), o.PaymentStatus.ToString(), o.Items.Sum(i => i.Quantity),
            o.Customer!.Name, o.Store!.Name, o.StoreId, o.RiderId, o.Rider != null ? o.Rider.Name : null,
            o.AddressText, o.CreatedAt, o.UpdatedAt));

    /// <summary>?status=Placed,Accepted filters by one or more statuses; ?status=active means not finished.</summary>
    public static IQueryable<Order> FilterStatus(this IQueryable<Order> q, string? status)
    {
        if (string.IsNullOrWhiteSpace(status)) return q;
        if (status.Equals("active", StringComparison.OrdinalIgnoreCase))
            return q.Where(o => OrderWorkflow.Active.Contains(o.Status));
        var wanted = status.Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
            .Select(s => Enum.TryParse<OrderStatus>(s, true, out var v) ? v : throw AppException.BadRequest("invalid_status", $"Unknown status '{s}'."))
            .ToArray();
        return q.Where(o => wanted.Contains(o.Status));
    }
}

// ───────────────────────────── Customer ─────────────────────────────

[ApiController]
[Authorize]
[Route("api/orders")]
public class OrdersController(AppDbContext db, OrderService orders) : ControllerBase
{
    [HttpPost]
    public async Task<ActionResult<OrderDto>> Place(PlaceOrderBody body, CancellationToken ct)
    {
        var order = await orders.PlaceAsync(User.UserId(), body, ct);
        return CreatedAtAction(nameof(Get), new { id = order.Id }, OrderDto.From(order, showCode: true));
    }

    [HttpGet]
    public async Task<PagedResult<OrderSummaryDto>> Mine([FromQuery] OrderListQuery q, CancellationToken ct) =>
        await db.Orders.Where(o => o.CustomerId == User.UserId()).FilterStatus(q.Status)
            .OrderByDescending(o => o.CreatedAt).Summaries().ToPagedAsync(q, ct);

    /// <summary>Anyone involved in the order can read it: its customer, its rider, staff of its store, admins.</summary>
    [HttpGet("{id:guid}")]
    public async Task<OrderDto> Get(Guid id, CancellationToken ct)
    {
        var o = await orders.GetAsync(id, ct);
        var me = User.UserId();
        var isAdmin = User.IsInRole(nameof(Role.Admin));
        var allowed = isAdmin || o.CustomerId == me || o.RiderId == me;
        if (!allowed && User.IsInRole(nameof(Role.StoreStaff)))
            allowed = await db.Users.AnyAsync(u => u.Id == me && u.StoreId == o.StoreId, ct);
        if (!allowed && User.IsInRole(nameof(Role.Rider)) && o.RiderId is null && OrderWorkflow.ClaimableByRider.Contains(o.Status))
            allowed = true; // riders may preview an open order before claiming it
        if (!allowed) throw AppException.NotFound("Order");
        return OrderDto.From(o, showCode: isAdmin || o.CustomerId == me);
    }

    [HttpPost("{id:guid}/cancel")]
    public async Task<OrderDto> Cancel(Guid id, CancelBody body, CancellationToken ct)
    {
        var o = await orders.GetAsync(id, ct);
        if (o.CustomerId != User.UserId()) throw AppException.NotFound("Order");
        if (!OrderWorkflow.CustomerCancellable.Contains(o.Status))
            throw AppException.Conflict("cannot_cancel", "The store has started on this order, so it can no longer be cancelled.");
        await orders.TransitionAsync(o, OrderAction.Cancel, User.UserId(), body.Reason ?? "Cancelled by customer", ct);
        return OrderDto.From(o, showCode: true);
    }
}

// ───────────────────────────── Store staff ─────────────────────────────

[ApiController]
[Authorize(Roles = $"{nameof(Role.StoreStaff)},{nameof(Role.Admin)}")]
[Route("api/store/orders")]
public class StoreOrdersController(AppDbContext db, OrderService orders) : ControllerBase
{
    /// <summary>The store's queue. Default shows active orders, oldest first (first in, first packed).</summary>
    [HttpGet]
    public async Task<PagedResult<OrderSummaryDto>> Queue([FromQuery] OrderListQuery q, CancellationToken ct)
    {
        var storeId = await StoreAccess.ResolveAsync(db, User, q.StoreId, ct);
        var query = db.Orders.Where(o => o.StoreId == storeId).FilterStatus(q.Status ?? "active");
        query = (q.Status ?? "active").Equals("active", StringComparison.OrdinalIgnoreCase)
            ? query.OrderBy(o => o.CreatedAt)
            : query.OrderByDescending(o => o.CreatedAt);
        return await query.Summaries().ToPagedAsync(q, ct);
    }

    [HttpPost("{id:guid}/accept")] public Task<OrderDto> Accept(Guid id, CancellationToken ct) => Move(id, OrderAction.Accept, null, ct);
    [HttpPost("{id:guid}/start-packing")] public Task<OrderDto> StartPacking(Guid id, CancellationToken ct) => Move(id, OrderAction.StartPacking, null, ct);
    [HttpPost("{id:guid}/ready")] public Task<OrderDto> Ready(Guid id, CancellationToken ct) => Move(id, OrderAction.MarkReady, null, ct);
    [HttpPost("{id:guid}/reject")] public Task<OrderDto> Reject(Guid id, CancelBody body, CancellationToken ct) => Move(id, OrderAction.Reject, body.Reason ?? "Rejected by store", ct);

    private async Task<OrderDto> Move(Guid id, OrderAction action, string? note, CancellationToken ct)
    {
        var o = await orders.GetAsync(id, ct);
        if (!User.IsInRole(nameof(Role.Admin)))
        {
            var myStore = await StoreAccess.ResolveAsync(db, User, null, ct);
            if (o.StoreId != myStore) throw AppException.NotFound("Order");
        }
        await orders.TransitionAsync(o, action, User.UserId(), note, ct);
        return OrderDto.From(o, showCode: false);
    }
}

// ───────────────────────────── Rider ─────────────────────────────

public record RiderStatusDto(bool IsOnline, double? Latitude, double? Longitude, OrderSummaryDto? ActiveOrder, int DeliveredToday);
public record SetOnlineBody(bool IsOnline);

[ApiController]
[Authorize(Roles = nameof(Role.Rider))]
[Route("api/rider")]
public class RiderController(AppDbContext db, OrderService orders, IOrderNotifier notifier) : ControllerBase
{
    [HttpGet("status")]
    public async Task<RiderStatusDto> Status(CancellationToken ct)
    {
        var me = User.UserId();
        var s = await db.RiderStatuses.FindAsync([me], ct);
        var active = await db.Orders.Where(o => o.RiderId == me && OrderWorkflow.Active.Contains(o.Status)).Summaries().FirstOrDefaultAsync(ct);
        var today = new DateTimeOffset(DateTime.UtcNow.Date, TimeSpan.Zero);
        var delivered = await db.Orders.CountAsync(o => o.RiderId == me && o.Status == OrderStatus.Delivered && o.DeliveredAt >= today, ct);
        return new RiderStatusDto(s?.IsOnline ?? false, s?.Latitude, s?.Longitude, active, delivered);
    }

    [HttpPut("status")]
    public async Task<RiderStatusDto> SetOnline(SetOnlineBody body, CancellationToken ct)
    {
        var s = await GetOrCreateStatus(ct);
        s.IsOnline = body.IsOnline;
        s.UpdatedAt = DateTimeOffset.UtcNow;
        await db.SaveChangesAsync(ct);
        return await Status(ct);
    }

    /// <summary>
    /// Rider app sends its GPS position every few seconds while on duty. The position is copied onto the active
    /// order and pushed to whoever is watching it. At scale this moves to a separate location service (see README).
    /// </summary>
    [HttpPost("location")]
    public async Task<IActionResult> Location(LocationBody body, CancellationToken ct)
    {
        var me = User.UserId();
        var s = await GetOrCreateStatus(ct);
        s.Latitude = body.Latitude;
        s.Longitude = body.Longitude;
        s.UpdatedAt = DateTimeOffset.UtcNow;
        await db.SaveChangesAsync(ct);

        var activeIds = await db.Orders.Where(o => o.RiderId == me && o.Status == OrderStatus.OutForDelivery).Select(o => o.Id).ToListAsync(ct);
        if (activeIds.Count > 0)
        {
            await db.Orders.Where(o => activeIds.Contains(o.Id)).ExecuteUpdateAsync(u => u
                .SetProperty(o => o.RiderLatitude, body.Latitude).SetProperty(o => o.RiderLongitude, body.Longitude), ct);
            foreach (var id in activeIds) await notifier.RiderMovedAsync(id, body.Latitude, body.Longitude);
        }
        return NoContent();
    }

    /// <summary>Orders waiting for a rider at the rider's store (or all stores if the rider has none).</summary>
    [HttpGet("available")]
    public async Task<List<OrderSummaryDto>> Available(CancellationToken ct)
    {
        var storeId = await db.Users.Where(u => u.Id == User.UserId()).Select(u => u.StoreId).FirstOrDefaultAsync(ct);
        return await db.Orders
            .Where(o => o.RiderId == null && OrderWorkflow.ClaimableByRider.Contains(o.Status) && (storeId == null || o.StoreId == storeId))
            .OrderBy(o => o.CreatedAt).Take(30).Summaries().ToListAsync(ct);
    }

    [HttpGet("orders")]
    public async Task<PagedResult<OrderSummaryDto>> MyDeliveries([FromQuery] OrderListQuery q, CancellationToken ct) =>
        await db.Orders.Where(o => o.RiderId == User.UserId()).FilterStatus(q.Status)
            .OrderByDescending(o => o.UpdatedAt).Summaries().ToPagedAsync(q, ct);

    [HttpPost("orders/{id:guid}/claim")]
    public async Task<OrderDto> Claim(Guid id, CancellationToken ct)
    {
        var s = await db.RiderStatuses.FindAsync([User.UserId()], ct);
        if (s is not { IsOnline: true }) throw AppException.Conflict("offline", "Go online to take orders.");
        var storeId = await db.Users.Where(u => u.Id == User.UserId()).Select(u => u.StoreId).FirstOrDefaultAsync(ct);
        if (storeId is not null && !await db.Orders.AnyAsync(o => o.Id == id && o.StoreId == storeId, ct))
            throw AppException.NotFound("Order");
        return OrderDto.From(await orders.ClaimAsync(id, User.UserId(), ct), showCode: false);
    }

    [HttpPost("orders/{id:guid}/pickup")]
    public async Task<OrderDto> PickUp(Guid id, CancellationToken ct)
    {
        var o = await MyOrder(id, ct);
        await orders.TransitionAsync(o, OrderAction.PickUp, User.UserId(), "Picked up from store", ct);
        return OrderDto.From(o, showCode: false);
    }

    /// <summary>Completes the delivery. The customer's 4-digit code proves the rider was at the door.</summary>
    [HttpPost("orders/{id:guid}/deliver")]
    public async Task<OrderDto> Deliver(Guid id, DeliverBody body, CancellationToken ct)
    {
        var o = await MyOrder(id, ct);
        if (!System.Security.Cryptography.CryptographicOperations.FixedTimeEquals(
                System.Text.Encoding.UTF8.GetBytes(o.DeliveryCode), System.Text.Encoding.UTF8.GetBytes(body.DeliveryCode)))
            throw AppException.BadRequest("wrong_delivery_code", "That code doesn't match. Ask the customer to check their app.");
        await orders.TransitionAsync(o, OrderAction.Deliver, User.UserId(), "Delivered", ct);
        return OrderDto.From(o, showCode: false);
    }

    private async Task<Order> MyOrder(Guid id, CancellationToken ct)
    {
        var o = await orders.GetAsync(id, ct);
        return o.RiderId == User.UserId() ? o : throw AppException.NotFound("Order");
    }

    private async Task<RiderStatus> GetOrCreateStatus(CancellationToken ct)
    {
        var s = await db.RiderStatuses.FindAsync([User.UserId()], ct);
        if (s is null)
        {
            s = new RiderStatus { UserId = User.UserId() };
            db.RiderStatuses.Add(s);
        }
        return s;
    }
}

// ───────────────────────────── Admin ─────────────────────────────

[ApiController]
[Authorize(Roles = nameof(Role.Admin))]
[Route("api/admin/orders")]
public class AdminOrdersController(AppDbContext db, OrderService orders) : ControllerBase
{
    [HttpGet]
    public async Task<PagedResult<OrderSummaryDto>> List([FromQuery] OrderListQuery q, CancellationToken ct)
    {
        var query = db.Orders.FilterStatus(q.Status);
        if (q.StoreId is { } s) query = query.Where(o => o.StoreId == s);
        if (!string.IsNullOrWhiteSpace(q.Search))
        {
            var term = $"%{q.Search.Trim()}%";
            query = query.Where(o => EF.Functions.ILike(o.OrderNumber, term) || EF.Functions.ILike(o.Customer!.Phone, term)
                                     || (o.Customer.Name != null && EF.Functions.ILike(o.Customer.Name, term)));
        }
        return await query.OrderByDescending(o => o.CreatedAt).Summaries().ToPagedAsync(q, ct);
    }

    [HttpPost("{id:guid}/cancel")]
    public async Task<OrderDto> Cancel(Guid id, CancelBody body, CancellationToken ct)
    {
        var o = await orders.GetAsync(id, ct);
        await orders.TransitionAsync(o, OrderAction.Cancel, User.UserId(), body.Reason ?? "Cancelled by admin", ct);
        return OrderDto.From(o, showCode: true);
    }
}
