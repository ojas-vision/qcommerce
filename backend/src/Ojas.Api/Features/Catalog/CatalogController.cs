using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Ojas.Api.Common;
using Ojas.Api.Data;

namespace Ojas.Api.Features.Catalog;

public record DeleteResult(bool Deleted, bool Hidden, string Message);

public record CategoryDto(Guid Id, string Name, string Slug, string? ImageUrl, string? Icon, string Color, int SortOrder, bool IsActive);

/// <summary>Product as a customer sees it. <c>Stock</c> is the quantity in the chosen store (0 when no store given).</summary>
public record ProductDto(Guid Id, Guid CategoryId, string CategoryName, string Name, string? Description, string? ImageUrl, string? Icon,
    string Unit, decimal Mrp, decimal Price, int DiscountPercent, bool IsActive, int Stock);

public record ProductQuery(Guid? CategoryId, string? Search, Guid? StoreId, bool InStockOnly = false, int Page = 1, int PageSize = 20)
    : PageQuery(Page, PageSize);

public record StoreDto(Guid Id, string Name, string Address, double Latitude, double Longitude, double ServiceRadiusKm, bool IsOpen);
public record NearestStoreDto(StoreDto Store, double DistanceKm, int EtaMinutes);

[ApiController]
[Route("api/catalog")]
public class CatalogController(AppDbContext db) : ControllerBase
{
    [HttpGet("categories")]
    public async Task<List<CategoryDto>> Categories(CancellationToken ct) =>
        await db.Categories.Where(c => c.IsActive).OrderBy(c => c.SortOrder).ThenBy(c => c.Name)
            .Select(c => new CategoryDto(c.Id, c.Name, c.Slug, c.ImageUrl, c.Icon, c.Color, c.SortOrder, c.IsActive))
            .ToListAsync(ct);

    [HttpGet("products")]
    public async Task<PagedResult<ProductDto>> Products([FromQuery] ProductQuery q, CancellationToken ct) =>
        await CatalogQueries.Products(db, q, activeOnly: true).ToPagedAsync(q, ct);

    [HttpGet("products/{id:guid}")]
    public async Task<ProductDto> Product(Guid id, [FromQuery] Guid? storeId, CancellationToken ct) =>
        await CatalogQueries.Products(db, new ProductQuery(null, null, storeId), activeOnly: true, onlyId: id)
            .FirstOrDefaultAsync(ct) ?? throw AppException.NotFound("Product");
}

public static class CatalogQueries
{
    /// <param name="onlyId">Load just this product. Filter here, before the DTO projection: EF cannot filter on a DTO.</param>
    public static IQueryable<ProductDto> Products(AppDbContext db, ProductQuery q, bool activeOnly, Guid? onlyId = null)
    {
        var products = db.Products.AsQueryable();
        if (onlyId is { } id) products = products.Where(p => p.Id == id);
        if (activeOnly) products = products.Where(p => p.IsActive && p.Category!.IsActive);
        if (q.CategoryId is { } cat) products = products.Where(p => p.CategoryId == cat);
        if (!string.IsNullOrWhiteSpace(q.Search))
        {
            var term = $"%{q.Search.Trim()}%";
            products = products.Where(p => EF.Functions.ILike(p.Name, term) || EF.Functions.ILike(p.Category!.Name, term));
        }

        // Without a store there is no stock to look at: sort by name and report 0. (Keeping the two cases
        // apart matters: EF cannot translate "order by a constant", which a shared query would produce.)
        if (q.StoreId is not { } storeId)
            return products.OrderBy(p => p.Name).Select(p => new ProductWithStock { P = p, Stock = 0 }).Select(ToDto);

        var withStock = products.Select(p => new ProductWithStock
        {
            P = p,
            Stock = db.Inventory.Where(i => i.StoreId == storeId && i.ProductId == p.Id).Select(i => i.Quantity).FirstOrDefault(),
        });
        if (q.InStockOnly) withStock = withStock.Where(x => x.Stock > 0);
        return withStock.OrderByDescending(x => x.Stock > 0).ThenBy(x => x.P.Name).Select(ToDto);
    }

    private static readonly System.Linq.Expressions.Expression<Func<ProductWithStock, ProductDto>> ToDto = x =>
        new ProductDto(x.P.Id, x.P.CategoryId, x.P.Category!.Name, x.P.Name, x.P.Description, x.P.ImageUrl, x.P.Icon,
            x.P.Unit, x.P.Mrp, x.P.Price,
            x.P.Mrp > 0 ? (int)Math.Round((x.P.Mrp - x.P.Price) * 100 / x.P.Mrp) : 0,
            x.P.IsActive, x.Stock);

    public sealed class ProductWithStock
    {
        public required Product P { get; init; }
        public int Stock { get; init; }
    }
}

[ApiController]
[Route("api/stores")]
public class StoresController(AppDbContext db) : ControllerBase
{
    /// <summary>Finds the open dark store that delivers to a location. 404 means "we don't deliver here yet".</summary>
    [HttpGet("nearest")]
    public async Task<NearestStoreDto> Nearest([FromQuery, Range(-90, 90)] double lat, [FromQuery, Range(-180, 180)] double lng, CancellationToken ct)
    {
        var store = await StoreLocator.FindAsync(db, lat, lng, ct)
            ?? throw new AppException(404, "not_serviceable", "Sorry, we don't deliver to this location yet.");
        var km = Geo.DistanceKm(lat, lng, store.Latitude, store.Longitude);
        return new NearestStoreDto(ToDto(store), Math.Round(km, 2), StoreLocator.EtaMinutes(km));
    }

    internal static StoreDto ToDto(Store s) => new(s.Id, s.Name, s.Address, s.Latitude, s.Longitude, s.ServiceRadiusKm, s.IsOpen);
}

public static class StoreLocator
{
    // A handful of stores fits in memory; at scale use PostGIS (ST_DWithin) or a geohash index.
    public static async Task<Store?> FindAsync(AppDbContext db, double lat, double lng, CancellationToken ct)
    {
        var stores = await db.Stores.AsNoTracking().Where(s => s.IsOpen).ToListAsync(ct);
        return stores
            .Select(s => (s, km: Geo.DistanceKm(lat, lng, s.Latitude, s.Longitude)))
            .Where(x => x.km <= x.s.ServiceRadiusKm)
            .OrderBy(x => x.km)
            .Select(x => x.s)
            .FirstOrDefault();
    }

    /// <summary>Rough promise: 4 minutes to pack plus ~2.5 minutes per km on a two-wheeler.</summary>
    public static int EtaMinutes(double km) => (int)Math.Ceiling(4 + km * 2.5);
}

// ───────────────────────────── Admin: catalogue & stores ─────────────────────────────

public record UpsertCategoryBody(
    [Required, StringLength(80, MinimumLength = 2)] string Name,
    [StringLength(500)] string? ImageUrl,
    [StringLength(16)] string? Icon,
    [RegularExpression("^#[0-9A-Fa-f]{6}$")] string? Color,
    int SortOrder = 0,
    bool IsActive = true);

public record UpsertProductBody(
    [Required] Guid CategoryId,
    [Required, StringLength(150, MinimumLength = 2)] string Name,
    [StringLength(2000)] string? Description,
    [StringLength(500)] string? ImageUrl,
    [StringLength(16)] string? Icon,
    [Required, StringLength(30)] string Unit,
    [Range(0.01, 1_000_000)] decimal Mrp,
    [Range(0.01, 1_000_000)] decimal Price,
    bool IsActive = true,
    // Only used when creating: puts this many in stock at every store, so the product can be sold right away.
    [Range(0, 100_000)] int? InitialStock = null) : IValidatableObject
{
    public IEnumerable<ValidationResult> Validate(ValidationContext _)
    {
        if (Price > Mrp) yield return new ValidationResult("Price cannot be higher than MRP.", [nameof(Price)]);
    }
}

public record UpsertStoreBody(
    [Required, StringLength(100, MinimumLength = 2)] string Name,
    [Required, StringLength(300)] string Address,
    [Range(-90, 90)] double Latitude,
    [Range(-180, 180)] double Longitude,
    [Range(0.5, 30)] double ServiceRadiusKm = 5,
    bool IsOpen = true);

[ApiController]
[Authorize(Roles = nameof(Role.Admin))]
[Route("api/admin")]
public class AdminCatalogController(AppDbContext db) : ControllerBase
{
    [HttpGet("categories")]
    public async Task<List<CategoryDto>> Categories(CancellationToken ct) =>
        await db.Categories.OrderBy(c => c.SortOrder).ThenBy(c => c.Name)
            .Select(c => new CategoryDto(c.Id, c.Name, c.Slug, c.ImageUrl, c.Icon, c.Color, c.SortOrder, c.IsActive)).ToListAsync(ct);

    [HttpPost("categories")]
    public async Task<CategoryDto> CreateCategory(UpsertCategoryBody body, CancellationToken ct)
    {
        var c = new Category { Name = body.Name.Trim(), Slug = Slugify(body.Name) };
        Apply(c, body);
        db.Categories.Add(c);
        await SaveUnique(ct, "A category with this name already exists.");
        return ToDto(c);
    }

    [HttpPut("categories/{id:guid}")]
    public async Task<CategoryDto> UpdateCategory(Guid id, UpsertCategoryBody body, CancellationToken ct)
    {
        var c = await db.Categories.FindAsync([id], ct) ?? throw AppException.NotFound("Category");
        c.Name = body.Name.Trim();
        c.Slug = Slugify(body.Name);
        Apply(c, body);
        await SaveUnique(ct, "A category with this name already exists.");
        return ToDto(c);
    }

    [HttpGet("products")]
    public async Task<PagedResult<ProductDto>> Products([FromQuery] ProductQuery q, CancellationToken ct) =>
        await CatalogQueries.Products(db, q, activeOnly: false).ToPagedAsync(q, ct);

    [HttpPost("products")]
    public async Task<ProductDto> CreateProduct(UpsertProductBody body, CancellationToken ct)
    {
        await EnsureCategory(body.CategoryId, ct);
        var p = new Product { Name = "", Unit = "" };
        Apply(p, body);
        db.Products.Add(p);
        if (body.InitialStock is > 0)
            foreach (var storeId in await db.Stores.Select(s => s.Id).ToListAsync(ct))
                db.Inventory.Add(new InventoryItem { StoreId = storeId, ProductId = p.Id, Quantity = body.InitialStock.Value });
        await db.SaveChangesAsync(ct);
        return await LoadProduct(p.Id, ct);
    }

    [HttpPut("products/{id:guid}")]
    public async Task<ProductDto> UpdateProduct(Guid id, UpsertProductBody body, CancellationToken ct)
    {
        await EnsureCategory(body.CategoryId, ct);
        var p = await db.Products.FindAsync([id], ct) ?? throw AppException.NotFound("Product");
        Apply(p, body);
        await db.SaveChangesAsync(ct);
        return await LoadProduct(p.Id, ct);
    }

    /// <summary>
    /// Deletes a product. A product that was ever ordered is hidden instead (old orders keep a copy of its
    /// name and price, but reports still group by it), so the answer says which one happened.
    /// </summary>
    [HttpDelete("products/{id:guid}")]
    public async Task<DeleteResult> DeleteProduct(Guid id, CancellationToken ct)
    {
        if (!await db.Products.AnyAsync(p => p.Id == id, ct)) throw AppException.NotFound("Product");
        if (await db.OrderItems.AnyAsync(i => i.ProductId == id, ct))
        {
            await db.Products.Where(p => p.Id == id).ExecuteUpdateAsync(s => s.SetProperty(p => p.IsActive, false), ct);
            return new DeleteResult(Deleted: false, Hidden: true,
                "This product is in past orders, so it was hidden from customers instead of deleted.");
        }
        var strategy = db.Database.CreateExecutionStrategy();
        await strategy.ExecuteAsync(async () =>
        {
            await using var tx = await db.Database.BeginTransactionAsync(ct);
            await db.CartItems.Where(c => c.ProductId == id).ExecuteDeleteAsync(ct);
            await db.Inventory.Where(i => i.ProductId == id).ExecuteDeleteAsync(ct);
            await db.Products.Where(p => p.Id == id).ExecuteDeleteAsync(ct);
            await tx.CommitAsync(ct);
        });
        return new DeleteResult(Deleted: true, Hidden: false, "Product deleted.");
    }

    /// <summary>Deletes an empty category. One that still has products must be emptied (or hidden) first.</summary>
    [HttpDelete("categories/{id:guid}")]
    public async Task<DeleteResult> DeleteCategory(Guid id, CancellationToken ct)
    {
        if (!await db.Categories.AnyAsync(c => c.Id == id, ct)) throw AppException.NotFound("Category");
        var count = await db.Products.CountAsync(p => p.CategoryId == id, ct);
        if (count > 0)
            throw AppException.Conflict("category_not_empty",
                $"This category still has {count} product{(count == 1 ? "" : "s")}. Move or delete them first, or untick \"Visible in the app\" to hide the category.");
        await db.Categories.Where(c => c.Id == id).ExecuteDeleteAsync(ct);
        return new DeleteResult(Deleted: true, Hidden: false, "Category deleted.");
    }

    [HttpGet("stores")]
    public async Task<List<StoreDto>> Stores(CancellationToken ct) =>
        (await db.Stores.OrderBy(s => s.Name).ToListAsync(ct)).Select(StoresController.ToDto).ToList();

    [HttpPost("stores")]
    public async Task<StoreDto> CreateStore(UpsertStoreBody body, CancellationToken ct)
    {
        var s = new Store { Name = "", Address = "" };
        Apply(s, body);
        db.Stores.Add(s);
        await db.SaveChangesAsync(ct);
        return StoresController.ToDto(s);
    }

    [HttpPut("stores/{id:guid}")]
    public async Task<StoreDto> UpdateStore(Guid id, UpsertStoreBody body, CancellationToken ct)
    {
        var s = await db.Stores.FindAsync([id], ct) ?? throw AppException.NotFound("Store");
        Apply(s, body);
        await db.SaveChangesAsync(ct);
        return StoresController.ToDto(s);
    }

    private static void Apply(Category c, UpsertCategoryBody b)
    {
        c.ImageUrl = b.ImageUrl;
        c.Icon = b.Icon;
        c.Color = b.Color ?? c.Color;
        c.SortOrder = b.SortOrder;
        c.IsActive = b.IsActive;
    }

    private static void Apply(Product p, UpsertProductBody b)
    {
        p.CategoryId = b.CategoryId;
        p.Name = b.Name.Trim();
        p.Description = b.Description;
        p.ImageUrl = b.ImageUrl;
        p.Icon = b.Icon;
        p.Unit = b.Unit.Trim();
        p.Mrp = b.Mrp;
        p.Price = b.Price;
        p.IsActive = b.IsActive;
    }

    private static void Apply(Store s, UpsertStoreBody b)
    {
        s.Name = b.Name.Trim();
        s.Address = b.Address.Trim();
        s.Latitude = b.Latitude;
        s.Longitude = b.Longitude;
        s.ServiceRadiusKm = b.ServiceRadiusKm;
        s.IsOpen = b.IsOpen;
    }

    private async Task EnsureCategory(Guid id, CancellationToken ct)
    {
        if (!await db.Categories.AnyAsync(c => c.Id == id, ct))
            throw AppException.BadRequest("invalid_category", "Category does not exist.");
    }

    private async Task<ProductDto> LoadProduct(Guid id, CancellationToken ct) =>
        await CatalogQueries.Products(db, new ProductQuery(null, null, null), activeOnly: false, onlyId: id).FirstAsync(ct);

    private async Task SaveUnique(CancellationToken ct, string message)
    {
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateException e) when (e.InnerException is Npgsql.PostgresException { SqlState: "23505" })
        { throw AppException.Conflict("duplicate", message); }
    }

    private static CategoryDto ToDto(Category c) => new(c.Id, c.Name, c.Slug, c.ImageUrl, c.Icon, c.Color, c.SortOrder, c.IsActive);

    internal static string Slugify(string s) =>
        System.Text.RegularExpressions.Regex.Replace(s.Trim().ToLowerInvariant(), "[^a-z0-9]+", "-").Trim('-');
}
