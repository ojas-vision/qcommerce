using System.ComponentModel.DataAnnotations;
using Nimbu.Api.Common;
using Nimbu.Api.Data;

namespace Nimbu.Api.Features.Orders;

public static class Pricing
{
    public const decimal FreeDeliveryAbove = 199m;
    public const decimal StandardDeliveryFee = 25m;
    public const decimal HandlingFee = 4m;

    public static (decimal Delivery, decimal Handling) Fees(decimal subtotal) =>
        subtotal <= 0 ? (0, 0) : (subtotal >= FreeDeliveryAbove ? 0 : StandardDeliveryFee, HandlingFee);
}

/// <summary>Things people can do to an order. Who may do which is checked in <see cref="OrderService"/>.</summary>
public enum OrderAction { ConfirmPayment, Accept, StartPacking, MarkReady, Reject, Cancel, PickUp, Deliver }

/// <summary>
/// The order life cycle as a pure state machine (no database), so it is easy to read and unit-test.
///
///   PendingPayment ─pay─▶ Placed ─accept─▶ Accepted ─pack─▶ Packing ─ready─▶ ReadyForPickup ─pickup─▶ OutForDelivery ─deliver─▶ Delivered
///         │                 │                 │                │                    │
///         └── cancel ───────┴── reject/cancel ┴──── cancel (admin only after Placed) ┘
/// </summary>
public static class OrderWorkflow
{
    private static readonly Dictionary<OrderAction, (OrderStatus[] From, OrderStatus To)> Rules = new()
    {
        [OrderAction.ConfirmPayment] = ([OrderStatus.PendingPayment], OrderStatus.Placed),
        [OrderAction.Accept] = ([OrderStatus.Placed], OrderStatus.Accepted),
        [OrderAction.StartPacking] = ([OrderStatus.Accepted], OrderStatus.Packing),
        [OrderAction.MarkReady] = ([OrderStatus.Packing], OrderStatus.ReadyForPickup),
        [OrderAction.Reject] = ([OrderStatus.Placed, OrderStatus.Accepted], OrderStatus.Rejected),
        [OrderAction.Cancel] = ([OrderStatus.PendingPayment, OrderStatus.Placed, OrderStatus.Accepted, OrderStatus.Packing, OrderStatus.ReadyForPickup], OrderStatus.Cancelled),
        [OrderAction.PickUp] = ([OrderStatus.ReadyForPickup], OrderStatus.OutForDelivery),
        [OrderAction.Deliver] = ([OrderStatus.OutForDelivery], OrderStatus.Delivered),
    };

    /// <summary>Statuses a customer may still cancel from (before the store starts work).</summary>
    public static readonly OrderStatus[] CustomerCancellable = [OrderStatus.PendingPayment, OrderStatus.Placed];

    /// <summary>A rider may claim an order from the moment the store accepts it, so they can head over while it is packed.</summary>
    public static readonly OrderStatus[] ClaimableByRider = [OrderStatus.Accepted, OrderStatus.Packing, OrderStatus.ReadyForPickup];

    public static readonly OrderStatus[] Active =
        [OrderStatus.Placed, OrderStatus.Accepted, OrderStatus.Packing, OrderStatus.ReadyForPickup, OrderStatus.OutForDelivery];

    public static bool IsFinal(OrderStatus s) => s is OrderStatus.Delivered or OrderStatus.Cancelled or OrderStatus.Rejected;

    public static bool CanApply(OrderStatus current, OrderAction action) => Rules[action].From.Contains(current);

    public static OrderStatus Apply(OrderStatus current, OrderAction action) =>
        CanApply(current, action)
            ? Rules[action].To
            : throw AppException.Conflict("invalid_transition", $"Cannot {Humanize(action)} an order that is {current}.");

    /// <summary>Stock was reserved at checkout; give it back when the order ends without delivery.</summary>
    public static bool ReleasesStock(OrderAction action) => action is OrderAction.Cancel or OrderAction.Reject;

    private static string Humanize(OrderAction a) => a switch
    {
        OrderAction.ConfirmPayment => "confirm payment for",
        OrderAction.StartPacking => "start packing",
        OrderAction.MarkReady => "mark ready",
        OrderAction.PickUp => "pick up",
        _ => a.ToString().ToLowerInvariant(),
    };
}

// ───────────────────────────── Requests & responses ─────────────────────────────

public record PlaceOrderBody(
    [Required] Guid AddressId,
    DeliverySlotType SlotType = DeliverySlotType.Express,
    DateTimeOffset? ScheduledFor = null,
    PaymentMethod PaymentMethod = PaymentMethod.CashOnDelivery);

public record CancelBody([StringLength(200)] string? Reason);
public record DeliverBody([Required, RegularExpression(@"^\d{4}$", ErrorMessage = "Enter the 4-digit code from the customer.")] string DeliveryCode);
public record LocationBody([Range(-90, 90)] double Latitude, [Range(-180, 180)] double Longitude);

public record PersonDto(Guid Id, string? Name, string Phone);
public record OrderStoreDto(Guid Id, string Name, string Address, double Latitude, double Longitude);
public record OrderItemDto(Guid ProductId, string ProductName, string Unit, string? ImageUrl, string? Icon, decimal UnitPrice, int Quantity, decimal LineTotal);
public record OrderEventDto(string Status, string? Note, DateTimeOffset At);

public record OrderDto(
    Guid Id, string OrderNumber, string Status, string SlotType, DateTimeOffset? ScheduledFor,
    string AddressText, double DeliveryLatitude, double DeliveryLongitude,
    decimal Subtotal, decimal DeliveryFee, decimal HandlingFee, decimal Total,
    string PaymentMethod, string PaymentStatus,
    string? DeliveryCode, string? CancelReason,
    PersonDto Customer, OrderStoreDto Store, PersonDto? Rider,
    double? RiderLatitude, double? RiderLongitude,
    int ItemCount, List<OrderItemDto> Items, List<OrderEventDto> History,
    DateTimeOffset CreatedAt, DateTimeOffset UpdatedAt, DateTimeOffset? DeliveredAt)
{
    /// <param name="showCode">Only the customer (and admins) see the delivery code; the rider must ask for it.</param>
    public static OrderDto From(Order o, bool showCode) => new(
        o.Id, o.OrderNumber, o.Status.ToString(), o.SlotType.ToString(), o.ScheduledFor,
        o.AddressText, o.DeliveryLatitude, o.DeliveryLongitude,
        o.Subtotal, o.DeliveryFee, o.HandlingFee, o.Total,
        o.PaymentMethod.ToString(), o.PaymentStatus.ToString(),
        showCode ? o.DeliveryCode : null, o.CancelReason,
        new PersonDto(o.CustomerId, o.Customer?.Name, o.Customer?.Phone ?? ""),
        new OrderStoreDto(o.StoreId, o.Store?.Name ?? "", o.Store?.Address ?? "", o.Store?.Latitude ?? 0, o.Store?.Longitude ?? 0),
        o.Rider is null ? null : new PersonDto(o.Rider.Id, o.Rider.Name, o.Rider.Phone),
        o.RiderLatitude, o.RiderLongitude,
        o.Items.Sum(i => i.Quantity),
        o.Items.Select(i => new OrderItemDto(i.ProductId, i.ProductName, i.Unit, i.ImageUrl, i.Icon, i.UnitPrice, i.Quantity, i.LineTotal)).ToList(),
        o.History.OrderBy(h => h.At).Select(h => new OrderEventDto(h.Status.ToString(), h.Note, h.At)).ToList(),
        o.CreatedAt, o.UpdatedAt, o.DeliveredAt);
}

/// <summary>Compact row for lists (order history, store queue, admin table).</summary>
public record OrderSummaryDto(Guid Id, string OrderNumber, string Status, string SlotType, DateTimeOffset? ScheduledFor,
    decimal Total, string PaymentMethod, string PaymentStatus, int ItemCount, string? CustomerName, string StoreName,
    Guid StoreId, Guid? RiderId, string? RiderName, string AddressText, DateTimeOffset CreatedAt, DateTimeOffset UpdatedAt);

public record OrderListQuery(string? Status, Guid? StoreId, string? Search, int Page = 1, int PageSize = 20) : PageQuery(Page, PageSize);
