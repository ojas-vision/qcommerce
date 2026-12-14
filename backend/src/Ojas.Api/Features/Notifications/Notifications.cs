using System.ComponentModel.DataAnnotations;
using System.Threading.Channels;
using FirebaseAdmin;
using FirebaseAdmin.Messaging;
using Google.Apis.Auth.OAuth2;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Ojas.Api.Common;
using Ojas.Api.Data;
using Ojas.Api.Features.Orders;
using Ojas.Api.Realtime;
using Notification = Ojas.Api.Data.Notification;

namespace Ojas.Api.Features.Notifications;

// How a notification reaches someone, in order:
//   1. saved in the database (the inbox behind the bell icon; survives app restarts),
//   2. sent live over SignalR ("notification"), so an open app shows a banner at once,
//   3. queued for push (Firebase Cloud Messaging), so a closed app shows it in the phone's tray.
// Push runs on a background queue so a slow Firebase call never slows down an order action.

public record NotificationDto(Guid Id, string Kind, string Title, string Body, Guid? OrderId, DateTimeOffset CreatedAt, bool Read)
{
    public static NotificationDto From(Notification n) => new(n.Id, n.Kind, n.Title, n.Body, n.OrderId, n.CreatedAt, n.ReadAt != null);
}

public record RegisterDeviceBody([Required, StringLength(512, MinimumLength = 10)] string Token, [StringLength(20)] string? Platform);
public record UnregisterDeviceBody([Required, StringLength(512)] string Token);

/// <summary>Turns order events into notifications for the right people. All the "who hears about what" rules live here.</summary>
public class OrderAlerts(AppDbContext db, NotificationService notifications, ILogger<OrderAlerts> logger)
{
    /// <param name="previous">Status before the change; null for a brand-new order.</param>
    /// <param name="riderAssigned">True when the change was a rider claiming the order.</param>
    /// <param name="byUserId">Who caused the change (to tell a customer's own cancel apart from the store's).</param>
    public async Task OrderChangedAsync(Order o, OrderStatus? previous, bool riderAssigned, Guid? byUserId, CancellationToken ct = default)
    {
        try
        {
            var storeName = o.Store?.Name ?? await db.Stores.Where(s => s.Id == o.StoreId).Select(s => s.Name).FirstAsync(ct);
            var no = $"#{o.OrderNumber}";
            var items = o.Items.Sum(i => i.Quantity);

            if (riderAssigned)
            {
                var rider = o.Rider?.Name ?? "A delivery partner";
                await notifications.SendAsync([o.CustomerId], "order.rider", "🛵 Rider assigned",
                    $"{rider} will deliver your order {no}.", o.Id, ct);
                return;
            }
            if (previous == o.Status) return;

            switch (o.Status)
            {
                case OrderStatus.Placed:
                    await notifications.SendAsync(await StoreStaffAsync(o.StoreId, ct), "order.new", $"🛎️ New order {no}",
                        $"{items} item{(items == 1 ? "" : "s")} · ₹{o.Total:0.##} · {(o.PaymentStatus == PaymentStatus.Paid ? "paid online" : "cash on delivery")}", o.Id, ct);
                    break;

                case OrderStatus.Accepted:
                    await notifications.SendAsync([o.CustomerId], "order.accepted", "✅ Order accepted",
                        $"{storeName} is preparing your order {no}.", o.Id, ct);
                    if (o.RiderId is null)
                        await notifications.SendAsync(await FreeRidersAsync(o.StoreId, ct), "delivery.available", "🛵 New delivery near you",
                            $"Order {no} from {storeName} is waiting for a rider.", o.Id, ct);
                    break;

                case OrderStatus.ReadyForPickup:
                    if (o.RiderId is { } riderId)
                        await notifications.SendAsync([riderId], "delivery.ready", $"📦 Order {no} is packed",
                            $"Pick it up at {storeName}.", o.Id, ct);
                    else
                        await notifications.SendAsync(await FreeRidersAsync(o.StoreId, ct), "delivery.available", "📦 Packed order waiting",
                            $"Order {no} at {storeName} is packed and needs a rider.", o.Id, ct);
                    break;

                case OrderStatus.OutForDelivery:
                    await notifications.SendAsync([o.CustomerId], "order.out", "🚀 On the way!",
                        $"Your order {no} is out for delivery. Keep your 4-digit delivery code ready.", o.Id, ct);
                    break;

                case OrderStatus.Delivered:
                    await notifications.SendAsync([o.CustomerId], "order.delivered", "🎉 Delivered",
                        $"Order {no} has been delivered. Enjoy your farsan!", o.Id, ct);
                    break;

                case OrderStatus.Cancelled or OrderStatus.Rejected:
                    var refund = o.PaymentStatus == PaymentStatus.Refunded ? " Your payment will be refunded." : "";
                    var byCustomer = byUserId == o.CustomerId;
                    if (!byCustomer)
                        await notifications.SendAsync([o.CustomerId], "order.cancelled",
                            o.Status == OrderStatus.Rejected ? "Order not accepted" : "Order cancelled",
                            $"Sorry, order {no} was {(o.Status == OrderStatus.Rejected ? "not accepted by the store" : "cancelled")}." +
                            (string.IsNullOrWhiteSpace(o.CancelReason) ? "" : $" Reason: {o.CancelReason}.") + refund, o.Id, ct);
                    else if (previous is not null and not OrderStatus.PendingPayment)
                        await notifications.SendAsync(await StoreStaffAsync(o.StoreId, ct), "order.cancelled", $"Order {no} cancelled",
                            "The customer cancelled this order. Its stock is back on the shelf.", o.Id, ct);
                    if (o.RiderId is { } assignedRider)
                        await notifications.SendAsync([assignedRider], "delivery.cancelled", $"Order {no} cancelled",
                            "You don't need to deliver this order any more.", o.Id, ct);
                    break;
            }
        }
        catch (Exception ex)
        {
            // Notifications must never break an order action.
            logger.LogWarning(ex, "Could not create notifications for order {OrderId}", o.Id);
        }
    }

    private Task<List<Guid>> StoreStaffAsync(Guid storeId, CancellationToken ct) =>
        db.Users.Where(u => u.IsActive && u.StoreId == storeId && u.Roles.Any(r => r.Role == Role.StoreStaff))
            .Select(u => u.Id).ToListAsync(ct);

    /// <summary>Riders of this store who are online and not already on a delivery.</summary>
    private Task<List<Guid>> FreeRidersAsync(Guid storeId, CancellationToken ct) =>
        db.Users.Where(u => u.IsActive && u.StoreId == storeId && u.Roles.Any(r => r.Role == Role.Rider))
            .Where(u => db.RiderStatuses.Any(s => s.UserId == u.Id && s.IsOnline))
            .Where(u => !db.Orders.Any(o => o.RiderId == u.Id && OrderWorkflow.Active.Contains(o.Status)))
            .Select(u => u.Id).ToListAsync(ct);
}

/// <summary>Saves notifications, sends them live, and queues push.</summary>
public class NotificationService(AppDbContext db, IHubContext<OrderHub> hub, PushQueue push, ILogger<NotificationService> logger)
{
    public async Task SendAsync(IReadOnlyCollection<Guid> userIds, string kind, string title, string body, Guid? orderId, CancellationToken ct = default)
    {
        if (userIds.Count == 0) return;
        var rows = userIds.Distinct().Select(u => new Notification { UserId = u, Kind = kind, Title = title, Body = body, OrderId = orderId }).ToList();
        db.Notifications.AddRange(rows);
        await db.SaveChangesAsync(ct);

        foreach (var n in rows)
        {
            try { await hub.Clients.Group(Groups_.User(n.UserId)).SendAsync("notification", NotificationDto.From(n), ct); }
            catch (Exception ex) { logger.LogWarning(ex, "Live notification to {UserId} failed", n.UserId); }
        }

        var tokens = await db.DeviceTokens.Where(d => userIds.Contains(d.UserId)).Select(d => new { d.Token, d.UserId }).ToListAsync(ct);
        foreach (var n in rows)
        {
            var mine = tokens.Where(t => t.UserId == n.UserId).Select(t => t.Token).ToList();
            push.Enqueue(new PushMessage(n.UserId, mine, title, body, new Dictionary<string, string>
            {
                ["notificationId"] = n.Id.ToString(), ["kind"] = kind, ["orderId"] = orderId?.ToString() ?? "",
            }));
        }
    }
}

// ---------------------------------------------------------------- push

public record PushMessage(Guid UserId, IReadOnlyList<string> Tokens, string Title, string Body, IReadOnlyDictionary<string, string> Data);

/// <summary>In-memory queue between the request and the push sender. At scale: a durable queue (see README).</summary>
public class PushQueue
{
    private readonly Channel<PushMessage> _channel = Channel.CreateBounded<PushMessage>(new BoundedChannelOptions(5000)
    { FullMode = BoundedChannelFullMode.DropOldest });
    public void Enqueue(PushMessage m) => _channel.Writer.TryWrite(m);
    public IAsyncEnumerable<PushMessage> ReadAllAsync(CancellationToken ct) => _channel.Reader.ReadAllAsync(ct);
}

public interface IPushSender
{
    bool IsReal { get; }
    /// <returns>Tokens Firebase says are no longer valid (app uninstalled, signed out), to be forgotten.</returns>
    Task<IReadOnlyList<string>> SendAsync(PushMessage m, CancellationToken ct);
}

public class FirebaseOptions
{
    public const string Section = "Firebase";
    /// <summary>Path to the service-account JSON (local development). Relative paths start at the API folder.</summary>
    public string? CredentialsPath { get; set; } = "../../secrets/firebase-service-account.json";
    /// <summary>The service-account JSON itself (hosting: paste the file's contents into Firebase__CredentialsJson).</summary>
    public string? CredentialsJson { get; set; }
}

/// <summary>Used when Firebase is not set up: logs what would have been pushed, like the mock SMS sender.</summary>
public class LogPushSender(ILogger<LogPushSender> logger) : IPushSender
{
    public bool IsReal => false;
    public Task<IReadOnlyList<string>> SendAsync(PushMessage m, CancellationToken ct)
    {
        logger.LogInformation("[MOCK PUSH] to user {UserId} ({Devices} device(s)): {Title} - {Body}", m.UserId, m.Tokens.Count, m.Title, m.Body);
        return Task.FromResult<IReadOnlyList<string>>([]);
    }
}

public class FirebasePushSender(FirebaseMessaging messaging, ILogger<FirebasePushSender> logger) : IPushSender
{
    public bool IsReal => true;

    public static FirebaseMessaging? TryCreate(FirebaseOptions o, string contentRoot, ILogger logger)
    {
        string? json = o.CredentialsJson;
        if (string.IsNullOrWhiteSpace(json) && !string.IsNullOrWhiteSpace(o.CredentialsPath))
        {
            var path = Path.GetFullPath(Path.Combine(contentRoot, o.CredentialsPath));
            if (File.Exists(path)) json = File.ReadAllText(path);
        }
        if (string.IsNullOrWhiteSpace(json))
        {
            logger.LogInformation("Firebase is not configured: push notifications are logged instead of sent. See docs/FIREBASE.md.");
            return null;
        }
        var app = FirebaseApp.DefaultInstance ?? FirebaseApp.Create(new AppOptions
        {
            Credential = CredentialFactory.FromJson<ServiceAccountCredential>(json).ToGoogleCredential(),
        });
        logger.LogInformation("Firebase push notifications are on (project {Project}).", app.Options.ProjectId ?? "from credentials");
        return FirebaseMessaging.GetMessaging(app);
    }

    public async Task<IReadOnlyList<string>> SendAsync(PushMessage m, CancellationToken ct)
    {
        if (m.Tokens.Count == 0) return [];
        // One message per device (SendEachAsync). Each device answers separately, so a dead token is easy to spot.
#pragma warning disable CS0618 // "Token" is still the documented way to address an app install; "Fid" is a newer alias.
        var messages = m.Tokens.Select(token => new Message
        {
            Token = token,
            Notification = new FirebaseAdmin.Messaging.Notification { Title = m.Title, Body = m.Body },
            Data = m.Data,
            Android = new AndroidConfig
            {
                Priority = Priority.High,
                Notification = new AndroidNotification { Color = "#C2410C", Icon = "ic_notification" },
            },
        }).ToList();
#pragma warning restore CS0618
        var result = await messaging.SendEachAsync(messages, ct);
        var dead = new List<string>();
        for (var i = 0; i < result.Responses.Count; i++)
        {
            var r = result.Responses[i];
            if (r.IsSuccess) continue;
            var code = r.Exception?.MessagingErrorCode;
            if (code is MessagingErrorCode.Unregistered or MessagingErrorCode.InvalidArgument) dead.Add(m.Tokens[i]);
            else logger.LogWarning(r.Exception, "Push to a device of user {UserId} failed", m.UserId);
        }
        return dead;
    }
}

/// <summary>Sends queued pushes in the background and forgets devices Firebase says are gone.</summary>
public class PushWorker(PushQueue queue, IPushSender sender, IServiceScopeFactory scopes, ILogger<PushWorker> logger) : BackgroundService
{
    protected override async Task ExecuteAsync(CancellationToken stoppingToken)
    {
        await foreach (var m in queue.ReadAllAsync(stoppingToken))
        {
            try
            {
                var dead = await sender.SendAsync(m, stoppingToken);
                if (dead.Count > 0)
                {
                    using var scope = scopes.CreateScope();
                    var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
                    await db.DeviceTokens.Where(d => dead.Contains(d.Token)).ExecuteDeleteAsync(stoppingToken);
                }
            }
            catch (OperationCanceledException) when (stoppingToken.IsCancellationRequested) { }
            catch (Exception ex) { logger.LogWarning(ex, "Push to user {UserId} failed", m.UserId); }
        }
    }
}

// ---------------------------------------------------------------- API

[ApiController]
[Authorize]
[Route("api/notifications")]
public class NotificationsController(AppDbContext db, NotificationService notifications, IPushSender push) : ControllerBase
{
    [HttpGet]
    public async Task<PagedResult<NotificationDto>> List([FromQuery] PageQuery q, CancellationToken ct)
    {
        var me = User.UserId();
        return await db.Notifications.Where(n => n.UserId == me).OrderByDescending(n => n.CreatedAt)
            .Select(n => new NotificationDto(n.Id, n.Kind, n.Title, n.Body, n.OrderId, n.CreatedAt, n.ReadAt != null))
            .ToPagedAsync(q, ct);
    }

    [HttpGet("unread-count")]
    public async Task<object> UnreadCount(CancellationToken ct)
    {
        var me = User.UserId();
        return new { count = await db.Notifications.CountAsync(n => n.UserId == me && n.ReadAt == null, ct) };
    }

    [HttpPost("{id:guid}/read")]
    public async Task<IActionResult> Read(Guid id, CancellationToken ct)
    {
        var me = User.UserId();
        await db.Notifications.Where(n => n.Id == id && n.UserId == me && n.ReadAt == null)
            .ExecuteUpdateAsync(s => s.SetProperty(n => n.ReadAt, DateTimeOffset.UtcNow), ct);
        return NoContent();
    }

    [HttpPost("read-all")]
    public async Task<IActionResult> ReadAll(CancellationToken ct)
    {
        var me = User.UserId();
        await db.Notifications.Where(n => n.UserId == me && n.ReadAt == null)
            .ExecuteUpdateAsync(s => s.SetProperty(n => n.ReadAt, DateTimeOffset.UtcNow), ct);
        return NoContent();
    }

    /// <summary>Sends a test notification to yourself: handy to check that push works on your phone.</summary>
    [HttpPost("test")]
    public async Task<object> Test(CancellationToken ct)
    {
        var me = User.UserId();
        await notifications.SendAsync([me], "test", "🔔 Test notification", "Notifications from Ojas are working.", null, ct);
        var devices = await db.DeviceTokens.CountAsync(d => d.UserId == me, ct);
        return new { devices, pushEnabled = push.IsReal };
    }

    /// <summary>The app calls this after login with its Firebase token. A token moves to whoever signed in last on that phone.</summary>
    [HttpPut("devices")]
    public async Task<IActionResult> RegisterDevice(RegisterDeviceBody body, CancellationToken ct)
    {
        var me = User.UserId();
        var existing = await db.DeviceTokens.FindAsync([body.Token], ct);
        if (existing is null)
            db.DeviceTokens.Add(new DeviceToken { Token = body.Token, UserId = me, Platform = body.Platform ?? "android" });
        else
        {
            existing.UserId = me;
            existing.Platform = body.Platform ?? existing.Platform;
            existing.LastSeenAt = DateTimeOffset.UtcNow;
        }
        await db.SaveChangesAsync(ct);
        return NoContent();
    }

    /// <summary>Called on sign-out so the phone stops getting this user's notifications.</summary>
    [HttpPost("devices/unregister")]
    public async Task<IActionResult> UnregisterDevice(UnregisterDeviceBody body, CancellationToken ct)
    {
        var me = User.UserId();
        await db.DeviceTokens.Where(d => d.Token == body.Token && d.UserId == me).ExecuteDeleteAsync(ct);
        return NoContent();
    }
}
