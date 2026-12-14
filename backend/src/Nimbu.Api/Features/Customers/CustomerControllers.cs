using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Nimbu.Api.Common;
using Nimbu.Api.Data;
using Nimbu.Api.Features.Orders;

namespace Nimbu.Api.Features.Customers;

public record AddressDto(Guid Id, string Label, string Line1, string? Line2, string City, string Pincode, double Latitude, double Longitude);
public record UpsertAddressBody(
    [Required, StringLength(30)] string Label,
    [Required, StringLength(200)] string Line1,
    [StringLength(200)] string? Line2,
    [Required, StringLength(80)] string City,
    [Required, RegularExpression(@"^\d{6}$", ErrorMessage = "Pincode must be 6 digits.")] string Pincode,
    [Range(-90, 90)] double Latitude,
    [Range(-180, 180)] double Longitude);

[ApiController]
[Authorize]
[Route("api/addresses")]
public class AddressesController(AppDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<List<AddressDto>> List(CancellationToken ct) =>
        await db.Addresses.Where(a => a.UserId == User.UserId()).OrderByDescending(a => a.CreatedAt)
            .Select(a => new AddressDto(a.Id, a.Label, a.Line1, a.Line2, a.City, a.Pincode, a.Latitude, a.Longitude))
            .ToListAsync(ct);

    [HttpPost]
    public async Task<AddressDto> Create(UpsertAddressBody body, CancellationToken ct)
    {
        var a = new Address { UserId = User.UserId(), Label = "", Line1 = "", City = "", Pincode = "" };
        Apply(a, body);
        db.Addresses.Add(a);
        await db.SaveChangesAsync(ct);
        return ToDto(a);
    }

    [HttpPut("{id:guid}")]
    public async Task<AddressDto> Update(Guid id, UpsertAddressBody body, CancellationToken ct)
    {
        var a = await db.Addresses.FirstOrDefaultAsync(x => x.Id == id && x.UserId == User.UserId(), ct) ?? throw AppException.NotFound("Address");
        Apply(a, body);
        await db.SaveChangesAsync(ct);
        return ToDto(a);
    }

    [HttpDelete("{id:guid}")]
    public async Task<IActionResult> Delete(Guid id, CancellationToken ct)
    {
        var n = await db.Addresses.Where(x => x.Id == id && x.UserId == User.UserId()).ExecuteDeleteAsync(ct);
        return n == 0 ? throw AppException.NotFound("Address") : NoContent();
    }

    private static void Apply(Address a, UpsertAddressBody b)
    {
        a.Label = b.Label.Trim(); a.Line1 = b.Line1.Trim(); a.Line2 = b.Line2?.Trim();
        a.City = b.City.Trim(); a.Pincode = b.Pincode; a.Latitude = b.Latitude; a.Longitude = b.Longitude;
    }

    internal static AddressDto ToDto(Address a) => new(a.Id, a.Label, a.Line1, a.Line2, a.City, a.Pincode, a.Latitude, a.Longitude);
}

public record CartLine(Guid ProductId, string Name, string Unit, string? ImageUrl, string? Icon, decimal Mrp, decimal Price, int Quantity, decimal LineTotal, int Stock);
public record CartDto(List<CartLine> Items, int ItemCount, decimal Subtotal, decimal DeliveryFee, decimal HandlingFee, decimal Total,
    decimal FreeDeliveryAbove, bool HasStockIssues);
public record SetCartItemBody([Required] Guid ProductId, [Range(0, 50)] int Quantity);

/// <summary>The cart lives on the server so it follows the customer across devices.</summary>
[ApiController]
[Authorize]
[Route("api/cart")]
public class CartController(AppDbContext db) : ControllerBase
{
    /// <param name="storeId">Store the customer is shopping from; used to show stock problems before checkout.</param>
    [HttpGet]
    public Task<CartDto> Get([FromQuery] Guid? storeId, CancellationToken ct) => Build(storeId, ct);

    /// <summary>Set the quantity of one product. Quantity 0 removes it.</summary>
    [HttpPut("items")]
    public async Task<CartDto> SetItem(SetCartItemBody body, [FromQuery] Guid? storeId, CancellationToken ct)
    {
        var userId = User.UserId();
        if (!await db.Products.AnyAsync(p => p.Id == body.ProductId && p.IsActive, ct))
            throw AppException.NotFound("Product");

        var item = await db.CartItems.FindAsync([userId, body.ProductId], ct);
        if (body.Quantity == 0)
        {
            if (item is not null) db.CartItems.Remove(item);
        }
        else if (item is null)
        {
            db.CartItems.Add(new CartItem { UserId = userId, ProductId = body.ProductId, Quantity = body.Quantity });
        }
        else
        {
            item.Quantity = body.Quantity;
            item.UpdatedAt = DateTimeOffset.UtcNow;
        }
        await db.SaveChangesAsync(ct);
        return await Build(storeId, ct);
    }

    [HttpDelete]
    public async Task<IActionResult> Clear(CancellationToken ct)
    {
        await db.CartItems.Where(c => c.UserId == User.UserId()).ExecuteDeleteAsync(ct);
        return NoContent();
    }

    private async Task<CartDto> Build(Guid? storeId, CancellationToken ct)
    {
        var userId = User.UserId();
        var lines = await db.CartItems.Where(c => c.UserId == userId && c.Product!.IsActive)
            .OrderBy(c => c.Product!.Name)
            .Select(c => new CartLine(c.ProductId, c.Product!.Name, c.Product.Unit, c.Product.ImageUrl, c.Product.Icon, c.Product.Mrp, c.Product.Price,
                c.Quantity, c.Product.Price * c.Quantity,
                storeId == null ? 0 : db.Inventory.Where(i => i.StoreId == storeId && i.ProductId == c.ProductId).Select(i => i.Quantity).FirstOrDefault()))
            .ToListAsync(ct);

        var subtotal = Math.Round(lines.Sum(l => l.LineTotal), 2);
        var fees = Pricing.Fees(subtotal);
        return new CartDto(lines, lines.Sum(l => l.Quantity), subtotal, fees.Delivery, fees.Handling, subtotal + fees.Delivery + fees.Handling,
            Pricing.FreeDeliveryAbove, storeId != null && lines.Any(l => l.Quantity > l.Stock));
    }
}
