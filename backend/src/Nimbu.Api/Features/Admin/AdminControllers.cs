using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Nimbu.Api.Common;
using Nimbu.Api.Data;
using Nimbu.Api.Features.Auth;
using Nimbu.Api.Features.Orders;

namespace Nimbu.Api.Features.Admin;

public record UserQuery(string? Search, string? Role, int Page = 1, int PageSize = 20) : PageQuery(Page, PageSize);

public record UpdateRolesBody([Required, MinLength(1)] string[] Roles, Guid? StoreId);
public record CreateUserBody(
    [Required, StringLength(20, MinimumLength = 10)] string Phone,
    [StringLength(100)] string? Name,
    [Required, MinLength(1)] string[] Roles,
    Guid? StoreId);
public record SetActiveBody(bool IsActive);

[ApiController]
[Authorize(Roles = nameof(Role.Admin))]
[Route("api/admin/users")]
public class AdminUsersController(AppDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<PagedResult<UserDto>> List([FromQuery] UserQuery q, CancellationToken ct)
    {
        var query = db.Users.Include(u => u.Roles).Include(u => u.Store).AsQueryable();
        if (!string.IsNullOrWhiteSpace(q.Search))
        {
            var term = $"%{q.Search.Trim()}%";
            query = query.Where(u => EF.Functions.ILike(u.Phone, term) || (u.Name != null && EF.Functions.ILike(u.Name, term)));
        }
        if (!string.IsNullOrWhiteSpace(q.Role))
        {
            var role = ParseRole(q.Role);
            query = query.Where(u => u.Roles.Any(r => r.Role == role));
        }
        var page = await query.OrderByDescending(u => u.CreatedAt).ToPagedAsync(q, ct);
        return new PagedResult<UserDto>(page.Items.Select(UserDto.From).ToList(), page.Page, page.PageSize, page.Total);
    }

    /// <summary>Pre-register staff or riders by phone; they log in with OTP like everyone else.</summary>
    [HttpPost]
    public async Task<UserDto> Create(CreateUserBody body, CancellationToken ct)
    {
        var phone = Phone.Normalize(body.Phone);
        if (await db.Users.AnyAsync(u => u.Phone == phone, ct))
            throw AppException.Conflict("duplicate", "A user with this phone already exists. Edit their roles instead.");
        var user = new User { Phone = phone, Name = body.Name?.Trim() };
        db.Users.Add(user);
        await ApplyRoles(user, body.Roles, body.StoreId, ct);
        await db.SaveChangesAsync(ct);
        return await Load(user.Id, ct);
    }

    /// <summary>
    /// Replace a user's roles. A user can hold several (e.g. Customer + Rider). StoreStaff needs a store;
    /// riders may have one (then they only see that store's orders). Takes effect at their next token refresh (≤30 min)
    /// or immediately for store-scoped checks, which read the database.
    /// </summary>
    [HttpPut("{id:guid}/roles")]
    public async Task<UserDto> UpdateRoles(Guid id, UpdateRolesBody body, CancellationToken ct)
    {
        var user = await db.Users.Include(u => u.Roles).FirstOrDefaultAsync(u => u.Id == id, ct) ?? throw AppException.NotFound("User");
        if (id == User.UserId() && !body.Roles.Contains(nameof(Role.Admin), StringComparer.OrdinalIgnoreCase))
            throw AppException.BadRequest("self_demote", "You cannot remove your own Admin role.");
        await ApplyRoles(user, body.Roles, body.StoreId, ct);
        await db.SaveChangesAsync(ct);
        return await Load(id, ct);
    }

    [HttpPut("{id:guid}/active")]
    public async Task<UserDto> SetActive(Guid id, SetActiveBody body, CancellationToken ct)
    {
        if (id == User.UserId()) throw AppException.BadRequest("self_disable", "You cannot disable yourself.");
        var user = await db.Users.FindAsync([id], ct) ?? throw AppException.NotFound("User");
        user.IsActive = body.IsActive;
        if (!body.IsActive) // sign them out everywhere
            await db.RefreshTokens.Where(r => r.UserId == id && r.RevokedAt == null)
                .ExecuteUpdateAsync(s => s.SetProperty(r => r.RevokedAt, DateTimeOffset.UtcNow), ct);
        await db.SaveChangesAsync(ct);
        return await Load(id, ct);
    }

    private async Task ApplyRoles(User user, string[] roleNames, Guid? storeId, CancellationToken ct)
    {
        var roles = roleNames.Select(ParseRole).Distinct().ToList();
        if (roles.Contains(Role.StoreStaff) && storeId is null)
            throw AppException.BadRequest("store_required", "Pick the store this staff member works at.");
        if (storeId is { } s && !await db.Stores.AnyAsync(x => x.Id == s, ct))
            throw AppException.BadRequest("invalid_store", "Store does not exist.");

        user.Roles.RemoveAll(r => !roles.Contains(r.Role));
        foreach (var r in roles.Where(r => user.Roles.All(x => x.Role != r)))
            user.Roles.Add(new UserRole { UserId = user.Id, Role = r });
        user.StoreId = roles.Contains(Role.StoreStaff) || roles.Contains(Role.Rider) ? storeId : null;
    }

    private static Role ParseRole(string s) =>
        Enum.TryParse<Role>(s, true, out var r) && Enum.IsDefined(r) ? r
            : throw AppException.BadRequest("invalid_role", $"Unknown role '{s}'. Use Customer, Rider, StoreStaff or Admin.");

    private async Task<UserDto> Load(Guid id, CancellationToken ct) =>
        UserDto.From(await db.Users.Include(u => u.Roles).Include(u => u.Store).FirstAsync(u => u.Id == id, ct));
}

public record DayPoint(string Date, int Orders, decimal Revenue);
public record DashboardDto(
    int OrdersToday, decimal RevenueToday, int ActiveOrders, Dictionary<string, int> ActiveByStatus,
    int Customers, int Riders, int RidersOnline, int StoreStaff, int Stores, int Products, int LowStockItems,
    double? AvgDeliveryMinutesToday, List<DayPoint> Last7Days, List<OrderSummaryDto> RecentOrders);

[ApiController]
[Authorize(Roles = nameof(Role.Admin))]
[Route("api/admin/dashboard")]
public class AdminDashboardController(AppDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<DashboardDto> Get(CancellationToken ct)
    {
        // "Today" in India Standard Time, where the demo business runs.
        var ist = TimeSpan.FromHours(5.5);
        var nowIst = DateTimeOffset.UtcNow.ToOffset(ist);
        var todayStartIst = new DateTimeOffset(nowIst.Date, ist);
        var todayStart = todayStartIst.ToUniversalTime(); // Npgsql only accepts UTC values for timestamptz
        var weekStart = todayStart.AddDays(-6);

        var todayOrders = db.Orders.Where(o => o.CreatedAt >= todayStart && o.Status != OrderStatus.PendingPayment);
        var ordersToday = await todayOrders.CountAsync(ct);
        var revenueToday = await db.Orders.Where(o => o.DeliveredAt >= todayStart).SumAsync(o => (decimal?)o.Total, ct) ?? 0;

        var activeByStatus = await db.Orders.Where(o => OrderWorkflow.Active.Contains(o.Status))
            .GroupBy(o => o.Status).Select(g => new { g.Key, Count = g.Count() }).ToListAsync(ct);

        var roleCounts = await db.UserRoles.GroupBy(r => r.Role).Select(g => new { g.Key, Count = g.Count() }).ToListAsync(ct);
        int CountOf(Role r) => roleCounts.FirstOrDefault(x => x.Key == r)?.Count ?? 0;

        var deliveredToday = await db.Orders.Where(o => o.DeliveredAt >= todayStart)
            .Select(o => new { o.CreatedAt, o.DeliveredAt }).ToListAsync(ct);
        double? avgMinutes = deliveredToday.Count == 0 ? null
            : Math.Round(deliveredToday.Average(o => (o.DeliveredAt!.Value - o.CreatedAt).TotalMinutes), 1);

        var week = await db.Orders.Where(o => o.CreatedAt >= weekStart && o.Status != OrderStatus.PendingPayment)
            .Select(o => new { o.CreatedAt, o.Total, o.Status }).ToListAsync(ct);
        var last7 = Enumerable.Range(0, 7).Select(i =>
        {
            var day = todayStartIst.AddDays(-6 + i);
            var inDay = week.Where(o => o.CreatedAt >= day && o.CreatedAt < day.AddDays(1)).ToList();
            return new DayPoint(day.ToString("yyyy-MM-dd"), inDay.Count,
                inDay.Where(o => o.Status == OrderStatus.Delivered).Sum(o => o.Total));
        }).ToList();

        return new DashboardDto(
            ordersToday, revenueToday,
            activeByStatus.Sum(x => x.Count),
            activeByStatus.ToDictionary(x => x.Key.ToString(), x => x.Count),
            CountOf(Role.Customer), CountOf(Role.Rider),
            await db.RiderStatuses.CountAsync(r => r.IsOnline, ct),
            CountOf(Role.StoreStaff),
            await db.Stores.CountAsync(ct),
            await db.Products.CountAsync(p => p.IsActive, ct),
            await db.Inventory.CountAsync(i => i.Quantity <= Inventory.InventoryController.LowStockThreshold, ct),
            avgMinutes, last7,
            await db.Orders.OrderByDescending(o => o.CreatedAt).Take(8).Summaries().ToListAsync(ct));
    }
}
