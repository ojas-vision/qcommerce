using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.SignalR;
using Microsoft.EntityFrameworkCore;
using Nimbu.Api.Common;
using Nimbu.Api.Data;

namespace Nimbu.Api.Realtime;

/// <summary>
/// One SignalR hub for live updates. Clients connect to /hubs/orders?access_token=JWT and are put into groups:
///   user:{id}        – their own orders (customer) and assigned deliveries (rider)
///   store:{storeId}  – store staff of that store
///   riders:{storeId} / riders:any – riders looking for orders to pick up
///   admins           – everything
///   order:{id}       – joined on demand by whoever is looking at one order (gets rider location too)
/// Events sent to clients: "orderUpdated" (OrderEvent) and "riderLocation" (RiderLocationEvent).
/// Clients refetch what they show when an event arrives, which keeps the protocol tiny.
/// </summary>
[Authorize]
public class OrderHub(AppDbContext db) : Hub
{
    public override async Task OnConnectedAsync()
    {
        var user = Context.User!;
        var userId = user.UserId();
        await Groups.AddToGroupAsync(Context.ConnectionId, Groups_.User(userId));

        if (user.IsInRole(nameof(Role.Admin)))
            await Groups.AddToGroupAsync(Context.ConnectionId, Groups_.Admins);

        if (user.IsInRole(nameof(Role.StoreStaff)) || user.IsInRole(nameof(Role.Rider)))
        {
            var storeId = await db.Users.Where(u => u.Id == userId).Select(u => u.StoreId).FirstOrDefaultAsync();
            if (user.IsInRole(nameof(Role.StoreStaff)) && storeId is { } s)
                await Groups.AddToGroupAsync(Context.ConnectionId, Groups_.Store(s));
            if (user.IsInRole(nameof(Role.Rider)))
                await Groups.AddToGroupAsync(Context.ConnectionId, storeId is { } rs ? Groups_.Riders(rs) : Groups_.RidersAny);
        }
        await base.OnConnectedAsync();
    }

    /// <summary>Subscribe to one order (status + rider location). Only people involved in the order may join.</summary>
    public async Task JoinOrder(Guid orderId)
    {
        var user = Context.User!;
        var userId = user.UserId();
        var o = await db.Orders.AsNoTracking().Where(x => x.Id == orderId)
            .Select(x => new { x.CustomerId, x.RiderId, x.StoreId }).FirstOrDefaultAsync()
            ?? throw new HubException("Order not found.");

        var allowed = user.IsInRole(nameof(Role.Admin)) || o.CustomerId == userId || o.RiderId == userId;
        if (!allowed && user.IsInRole(nameof(Role.StoreStaff)))
            allowed = await db.Users.AnyAsync(u => u.Id == userId && u.StoreId == o.StoreId);
        if (!allowed) throw new HubException("Not allowed.");

        await Groups.AddToGroupAsync(Context.ConnectionId, Groups_.Order(orderId));
    }

    public Task LeaveOrder(Guid orderId) => Groups.RemoveFromGroupAsync(Context.ConnectionId, Groups_.Order(orderId));
}

public static class Groups_
{
    public const string Admins = "admins";
    public const string RidersAny = "riders:any";
    public static string User(Guid id) => $"user:{id}";
    public static string Store(Guid id) => $"store:{id}";
    public static string Riders(Guid storeId) => $"riders:{storeId}";
    public static string Order(Guid id) => $"order:{id}";
}

public record OrderEvent(Guid OrderId, string OrderNumber, string Status, Guid StoreId, Guid CustomerId, Guid? RiderId, DateTimeOffset UpdatedAt);
public record RiderLocationEvent(Guid OrderId, double Latitude, double Longitude, DateTimeOffset At);

public interface IOrderNotifier
{
    Task OrderChangedAsync(Order order);
    Task RiderMovedAsync(Guid orderId, double lat, double lng);
}

public class SignalROrderNotifier(IHubContext<OrderHub> hub, ILogger<SignalROrderNotifier> logger) : IOrderNotifier
{
    public async Task OrderChangedAsync(Order o)
    {
        var e = new OrderEvent(o.Id, o.OrderNumber, o.Status.ToString(), o.StoreId, o.CustomerId, o.RiderId, o.UpdatedAt);
        var groups = new List<string>
        {
            Groups_.Order(o.Id), Groups_.User(o.CustomerId), Groups_.Store(o.StoreId), Groups_.Admins,
            Groups_.Riders(o.StoreId), Groups_.RidersAny,
        };
        if (o.RiderId is { } r) groups.Add(Groups_.User(r));
        try
        {
            // A connection in several of these groups gets the event once per group; clients just refetch, so that's harmless.
            await hub.Clients.Groups(groups.Distinct().ToList()).SendAsync("orderUpdated", e);
        }
        catch (Exception ex)
        {
            // Never fail a business operation because a live update could not be pushed.
            logger.LogWarning(ex, "Could not push update for order {OrderId}", o.Id);
        }
    }

    public async Task RiderMovedAsync(Guid orderId, double lat, double lng)
    {
        try
        {
            await hub.Clients.Group(Groups_.Order(orderId)).SendAsync("riderLocation", new RiderLocationEvent(orderId, lat, lng, DateTimeOffset.UtcNow));
        }
        catch (Exception ex)
        {
            logger.LogWarning(ex, "Could not push rider location for order {OrderId}", orderId);
        }
    }
}
