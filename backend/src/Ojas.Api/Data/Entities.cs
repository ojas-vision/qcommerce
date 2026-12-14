namespace Ojas.Api.Data;

// ───────────────────────────── Users & roles ─────────────────────────────

/// <summary>The four roles of the platform. One user can hold several.</summary>
public enum Role
{
    Customer = 0,
    Rider = 1,
    StoreStaff = 2,
    Admin = 3,
}

public class User
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public required string Phone { get; set; }          // E.164-ish, e.g. +919000000001
    public string? Name { get; set; }
    public string? Email { get; set; }
    public bool IsActive { get; set; } = true;

    /// <summary>The dark store a StoreStaff member or Rider works at. Null for customers and admins.</summary>
    public Guid? StoreId { get; set; }
    public Store? Store { get; set; }

    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public List<UserRole> Roles { get; set; } = [];
}

public class UserRole
{
    public Guid UserId { get; set; }
    public Role Role { get; set; }
    public User? User { get; set; }
}

public class OtpCode
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public required string Phone { get; set; }
    public required string CodeHash { get; set; }
    public DateTimeOffset ExpiresAt { get; set; }
    public int Attempts { get; set; }
    public bool Consumed { get; set; }
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
}

public class RefreshToken
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid UserId { get; set; }
    public User? User { get; set; }
    public required string TokenHash { get; set; }
    public DateTimeOffset ExpiresAt { get; set; }
    public DateTimeOffset? RevokedAt { get; set; }
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
}

// ───────────────────────────── Stores & catalogue ─────────────────────────────

/// <summary>A dark store: a small warehouse that serves orders within a short radius.</summary>
public class Store
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public required string Name { get; set; }
    public required string Address { get; set; }
    public double Latitude { get; set; }
    public double Longitude { get; set; }
    public double ServiceRadiusKm { get; set; } = 5;
    public bool IsOpen { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
}

public class Category
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public required string Name { get; set; }
    public required string Slug { get; set; }
    public string? ImageUrl { get; set; }
    /// <summary>Emoji shown when there is no image (keeps the demo free of copyrighted pictures).</summary>
    public string? Icon { get; set; }
    /// <summary>Hex colour used as the tile background in the apps.</summary>
    public string Color { get; set; } = "#E8F5E9";
    public int SortOrder { get; set; }
    public bool IsActive { get; set; } = true;
}

public class Product
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid CategoryId { get; set; }
    public Category? Category { get; set; }
    public required string Name { get; set; }
    public string? Description { get; set; }
    public string? ImageUrl { get; set; }
    /// <summary>Emoji shown when there is no image.</summary>
    public string? Icon { get; set; }
    /// <summary>Pack size shown to the customer, e.g. "500 g" or "1 L".</summary>
    public required string Unit { get; set; }
    public decimal Mrp { get; set; }
    public decimal Price { get; set; }
    public bool IsActive { get; set; } = true;
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
}

/// <summary>Stock of one product in one store.</summary>
public class InventoryItem
{
    public Guid StoreId { get; set; }
    public Store? Store { get; set; }
    public Guid ProductId { get; set; }
    public Product? Product { get; set; }
    public int Quantity { get; set; }
    public DateTimeOffset UpdatedAt { get; set; } = DateTimeOffset.UtcNow;
}

// ───────────────────────────── Customer data ─────────────────────────────

public class Address
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid UserId { get; set; }
    public required string Label { get; set; }      // Home, Work…
    public required string Line1 { get; set; }
    public string? Line2 { get; set; }
    public required string City { get; set; }
    public required string Pincode { get; set; }
    public double Latitude { get; set; }
    public double Longitude { get; set; }
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
}

public class CartItem
{
    public Guid UserId { get; set; }
    public Guid ProductId { get; set; }
    public Product? Product { get; set; }
    public int Quantity { get; set; }
    public DateTimeOffset UpdatedAt { get; set; } = DateTimeOffset.UtcNow;
}

// ───────────────────────────── Orders ─────────────────────────────

public enum OrderStatus
{
    PendingPayment = 0, // online payment started, not yet confirmed
    Placed = 1,         // waiting for the store to accept
    Accepted = 2,       // store accepted, packing will start
    Packing = 3,
    ReadyForPickup = 4, // packed, waiting for the rider
    OutForDelivery = 5, // rider picked it up
    Delivered = 6,
    Cancelled = 7,      // by customer or admin
    Rejected = 8,       // by store
}

public enum PaymentMethod { CashOnDelivery = 0, Online = 1 }
public enum PaymentStatus { Pending = 0, Paid = 1, Failed = 2, Refunded = 3 }

/// <summary>"Express" means as soon as possible; "Scheduled" uses <see cref="Order.ScheduledFor"/>.</summary>
public enum DeliverySlotType { Express = 0, Scheduled = 1 }

public class Order
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public required string OrderNumber { get; set; }
    public Guid CustomerId { get; set; }
    public User? Customer { get; set; }
    public Guid StoreId { get; set; }
    public Store? Store { get; set; }
    public Guid? RiderId { get; set; }
    public User? Rider { get; set; }

    public OrderStatus Status { get; set; }
    public DeliverySlotType SlotType { get; set; }
    public DateTimeOffset? ScheduledFor { get; set; }

    // Address is copied onto the order so later edits to the address book don't change history.
    public required string AddressText { get; set; }
    public double DeliveryLatitude { get; set; }
    public double DeliveryLongitude { get; set; }

    public decimal Subtotal { get; set; }
    public decimal DeliveryFee { get; set; }
    public decimal HandlingFee { get; set; }
    public decimal Total { get; set; }

    public PaymentMethod PaymentMethod { get; set; }
    public PaymentStatus PaymentStatus { get; set; }

    /// <summary>4-digit code the customer tells the rider at the door.</summary>
    public required string DeliveryCode { get; set; }
    public string? CancelReason { get; set; }

    // Last known rider position while out for delivery.
    public double? RiderLatitude { get; set; }
    public double? RiderLongitude { get; set; }

    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset UpdatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? DeliveredAt { get; set; }

    public List<OrderItem> Items { get; set; } = [];
    public List<OrderStatusEvent> History { get; set; } = [];

    /// <summary>Optimistic concurrency token (PostgreSQL xmin) so two people can't move the same order at once.</summary>
    public uint Version { get; set; }
}

public class OrderItem
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid OrderId { get; set; }
    public Guid ProductId { get; set; }
    public required string ProductName { get; set; }
    public required string Unit { get; set; }
    public string? ImageUrl { get; set; }
    public string? Icon { get; set; }
    public decimal UnitPrice { get; set; }
    public int Quantity { get; set; }
    public decimal LineTotal { get; set; }
}

public class OrderStatusEvent
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid OrderId { get; set; }
    public OrderStatus Status { get; set; }
    public Guid? ByUserId { get; set; }
    public string? Note { get; set; }
    public DateTimeOffset At { get; set; } = DateTimeOffset.UtcNow;
}

public class Payment
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid OrderId { get; set; }
    public required string Provider { get; set; }        // "mock-razorpay"
    public required string ProviderOrderId { get; set; }
    public string? ProviderPaymentId { get; set; }
    public decimal Amount { get; set; }
    public PaymentStatus Status { get; set; }
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
}

/// <summary>Live state of a delivery partner.</summary>
public class RiderStatus
{
    public Guid UserId { get; set; }
    public bool IsOnline { get; set; }
    public double? Latitude { get; set; }
    public double? Longitude { get; set; }
    public DateTimeOffset UpdatedAt { get; set; } = DateTimeOffset.UtcNow;
}

/// <summary>One message in a user's notification inbox (the bell in the app).</summary>
public class Notification
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid UserId { get; set; }
    public required string Kind { get; set; }      // e.g. "order.accepted": lets the app pick an icon or screen
    public required string Title { get; set; }
    public required string Body { get; set; }
    public Guid? OrderId { get; set; }
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset? ReadAt { get; set; }
}

/// <summary>A phone that can receive push notifications (a Firebase Cloud Messaging token).</summary>
public class DeviceToken
{
    public required string Token { get; set; }
    public Guid UserId { get; set; }
    public string Platform { get; set; } = "android";
    public DateTimeOffset CreatedAt { get; set; } = DateTimeOffset.UtcNow;
    public DateTimeOffset LastSeenAt { get; set; } = DateTimeOffset.UtcNow;
}
