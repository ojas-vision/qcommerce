using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Nimbu.Api.Common;
using Nimbu.Api.Data;

namespace Nimbu.Api.Features.Inventory;

public static class StoreAccess
{
    /// <summary>
    /// Store staff always work on their own assigned store; admins may pick any store with ?storeId=.
    /// The assignment is read from the database so an admin's change applies immediately.
    /// </summary>
    public static async Task<Guid> ResolveAsync(AppDbContext db, ClaimsPrincipal principal, Guid? requested, CancellationToken ct)
    {
        if (principal.IsInRole(nameof(Role.Admin)))
        {
            if (requested is { } id) return id;
            var assigned = await db.Users.Where(u => u.Id == principal.UserId()).Select(u => u.StoreId).FirstOrDefaultAsync(ct);
            return assigned ?? await db.Stores.OrderBy(s => s.CreatedAt).Select(s => s.Id).FirstOrDefaultAsync(ct);
        }
        var storeId = await db.Users.Where(u => u.Id == principal.UserId()).Select(u => u.StoreId).FirstOrDefaultAsync(ct);
        return storeId ?? throw AppException.Forbidden("You are not assigned to a store yet. Ask an admin.");
    }
}

public record InventoryRow(Guid ProductId, string ProductName, string CategoryName, string Unit, string? ImageUrl, string? Icon, decimal Price, int Quantity, DateTimeOffset? UpdatedAt);
public record InventoryQuery(Guid? StoreId, string? Search, bool LowStockOnly = false, int Page = 1, int PageSize = 50) : PageQuery(Page, PageSize);
public record SetStockBody([Range(0, 100_000)] int Quantity);
public record AdjustStockBody([Range(-100_000, 100_000)] int Delta);

[ApiController]
[Authorize(Roles = $"{nameof(Role.StoreStaff)},{nameof(Role.Admin)}")]
[Route("api/store/inventory")]
public class InventoryController(AppDbContext db) : ControllerBase
{
    public const int LowStockThreshold = 5;

    /// <summary>All active products with their stock in this store (missing rows count as 0).</summary>
    [HttpGet]
    public async Task<PagedResult<InventoryRow>> List([FromQuery] InventoryQuery q, CancellationToken ct)
    {
        var storeId = await StoreAccess.ResolveAsync(db, User, q.StoreId, ct);
        var products = db.Products.Where(p => p.IsActive);
        if (!string.IsNullOrWhiteSpace(q.Search)) products = products.Where(p => EF.Functions.ILike(p.Name, $"%{q.Search.Trim()}%"));

        // Filter and sort on an anonymous shape (EF can translate that), then project to the DTO last.
        // Products without an inventory row count as 0 in stock.
        var rows = products.Select(p => new
        {
            p,
            Item = db.Inventory.FirstOrDefault(i => i.StoreId == storeId && i.ProductId == p.Id),
        });
        if (q.LowStockOnly) rows = rows.Where(x => x.Item == null || x.Item.Quantity <= LowStockThreshold);

        return await rows
            .OrderBy(x => x.Item == null ? 0 : x.Item.Quantity).ThenBy(x => x.p.Name)
            .Select(x => new InventoryRow(x.p.Id, x.p.Name, x.p.Category!.Name, x.p.Unit, x.p.ImageUrl, x.p.Icon, x.p.Price,
                x.Item == null ? 0 : x.Item.Quantity, x.Item == null ? null : x.Item.UpdatedAt))
            .ToPagedAsync(q, ct);
    }

    [HttpPut("{productId:guid}")]
    public async Task<InventoryRow> Set(Guid productId, SetStockBody body, [FromQuery] Guid? storeId, CancellationToken ct)
    {
        var sid = await StoreAccess.ResolveAsync(db, User, storeId, ct);
        var item = await GetOrCreate(sid, productId, ct);
        item.Quantity = body.Quantity;
        item.UpdatedAt = DateTimeOffset.UtcNow;
        await db.SaveChangesAsync(ct);
        return await Row(sid, productId, ct);
    }

    /// <summary>Add or remove stock relative to the current amount (e.g. +24 after a delivery from the warehouse).</summary>
    [HttpPost("{productId:guid}/adjust")]
    public async Task<InventoryRow> Adjust(Guid productId, AdjustStockBody body, [FromQuery] Guid? storeId, CancellationToken ct)
    {
        var sid = await StoreAccess.ResolveAsync(db, User, storeId, ct);
        await GetOrCreate(sid, productId, ct);
        await db.SaveChangesAsync(ct);
        // Atomic in SQL, so two staff adjusting at once don't overwrite each other.
        var n = await db.Inventory
            .Where(i => i.StoreId == sid && i.ProductId == productId && i.Quantity + body.Delta >= 0)
            .ExecuteUpdateAsync(s => s.SetProperty(i => i.Quantity, i => i.Quantity + body.Delta)
                                      .SetProperty(i => i.UpdatedAt, DateTimeOffset.UtcNow), ct);
        if (n == 0) throw AppException.BadRequest("insufficient_stock", "Stock cannot go below zero.");
        return await Row(sid, productId, ct);
    }

    private async Task<InventoryItem> GetOrCreate(Guid storeId, Guid productId, CancellationToken ct)
    {
        if (!await db.Products.AnyAsync(p => p.Id == productId, ct)) throw AppException.NotFound("Product");
        var item = await db.Inventory.FindAsync([storeId, productId], ct);
        if (item is null)
        {
            item = new InventoryItem { StoreId = storeId, ProductId = productId };
            db.Inventory.Add(item);
        }
        return item;
    }

    private async Task<InventoryRow> Row(Guid storeId, Guid productId, CancellationToken ct) =>
        await db.Inventory.AsNoTracking().Where(i => i.StoreId == storeId && i.ProductId == productId)
            .Select(i => new InventoryRow(i.ProductId, i.Product!.Name, i.Product.Category!.Name, i.Product.Unit, i.Product.ImageUrl, i.Product.Icon,
                i.Product.Price, i.Quantity, i.UpdatedAt))
            .FirstAsync(ct);
}
