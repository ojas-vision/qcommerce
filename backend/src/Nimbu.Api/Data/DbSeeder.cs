using Microsoft.EntityFrameworkCore;

namespace Nimbu.Api.Data;

/// <summary>
/// Demo data: two dark stores in Bengaluru, 8 categories, ~45 unbranded products with stock, and one user per role.
/// Safe to run on every start: it only inserts what is missing.
/// </summary>
public static class DbSeeder
{
    public static readonly (string Phone, string Name, Role[] Roles, string? Store)[] DemoUsers =
    [
        ("+919000000001", "Asha (Admin)", [Role.Admin, Role.Customer], null),
        ("+919000000002", "Sanjay (Store staff)", [Role.StoreStaff], "Nimbu Koramangala"),
        ("+919000000003", "Ravi (Rider)", [Role.Rider], "Nimbu Koramangala"),
        ("+919000000004", "Chitra (Customer)", [Role.Customer], null),
        ("+919000000005", "Meera (Customer + Rider)", [Role.Customer, Role.Rider], "Nimbu Indiranagar"),
    ];

    public static async Task SeedAsync(AppDbContext db, ILogger logger, CancellationToken ct = default)
    {
        if (!await db.Stores.AnyAsync(ct))
        {
            db.Stores.AddRange(
                new Store { Name = "Nimbu Koramangala", Address = "80 Feet Rd, Koramangala 4th Block, Bengaluru 560034", Latitude = 12.9352, Longitude = 77.6245, ServiceRadiusKm = 4 },
                new Store { Name = "Nimbu Indiranagar", Address = "100 Feet Rd, Indiranagar, Bengaluru 560038", Latitude = 12.9719, Longitude = 77.6412, ServiceRadiusKm = 4 });
            await db.SaveChangesAsync(ct);
            logger.LogInformation("Seeded stores");
        }
        var stores = await db.Stores.ToListAsync(ct);

        if (!await db.Categories.AnyAsync(ct))
        {
            var sort = 0;
            foreach (var (name, icon, color, products) in Catalog)
            {
                var cat = new Category
                {
                    Name = name, Slug = Slug(name), Icon = icon, Color = color, SortOrder = sort++,
                };
                db.Categories.Add(cat);
                foreach (var (pName, pIcon, unit, mrp, price) in products)
                {
                    var product = new Product { CategoryId = cat.Id, Name = pName, Icon = pIcon, Unit = unit, Mrp = mrp, Price = price,
                        Description = $"{pName}, {unit}. Delivered fresh from your nearest Nimbu store." };
                    db.Products.Add(product);
                    // Deterministic but varied stock so some items show as low or out of stock.
                    var i = 0;
                    foreach (var store in stores)
                    {
                        var seed = pName.Length * 31 + (int)price * 7 + i++ * 13 + unit.Length;
                        var qty = seed % 11 == 0 ? 0 : seed % 7 == 0 ? 3 : 10 + seed % 40;
                        db.Inventory.Add(new InventoryItem { StoreId = store.Id, ProductId = product.Id, Quantity = qty });
                    }
                }
            }
            await db.SaveChangesAsync(ct);
            logger.LogInformation("Seeded catalogue");
        }

        foreach (var (phone, name, roles, storeName) in DemoUsers)
        {
            if (await db.Users.AnyAsync(u => u.Phone == phone, ct)) continue;
            var user = new User
            {
                Phone = phone, Name = name,
                StoreId = storeName is null ? null : stores.First(s => s.Name == storeName).Id,
                Roles = roles.Select(r => new UserRole { Role = r }).ToList(),
            };
            db.Users.Add(user);
            if (roles.Contains(Role.Customer))
                db.Addresses.Add(new Address
                {
                    UserId = user.Id, Label = "Home", Line1 = "12, 5th Cross, 6th Block", Line2 = "Near Sony Signal",
                    City = "Bengaluru", Pincode = "560095", Latitude = 12.9372, Longitude = 77.6271,
                });
            if (roles.Contains(Role.Rider))
                db.RiderStatuses.Add(new RiderStatus { UserId = user.Id, IsOnline = false });
        }
        await db.SaveChangesAsync(ct);
    }

    private static string Slug(string s) =>
        System.Text.RegularExpressions.Regex.Replace(s.ToLowerInvariant(), "[^a-z0-9]+", "-").Trim('-');

    private static readonly (string Name, string Icon, string Color, (string, string, string, decimal, decimal)[] Products)[] Catalog =
    [
        ("Fruits & Vegetables", "🥦", "#E3F4E1",
        [
            ("Bananas (Robusta)", "🍌", "6 pcs", 60, 49), ("Apples (Shimla)", "🍎", "4 pcs", 180, 149),
            ("Onions", "🧅", "1 kg", 50, 39), ("Tomatoes (Local)", "🍅", "500 g", 40, 29),
            ("Potatoes", "🥔", "1 kg", 45, 35), ("Fresh Coriander", "🌿", "100 g", 20, 12),
            ("Carrots (Ooty)", "🥕", "500 g", 50, 42), ("Green Chillies", "🌶️", "100 g", 15, 10),
            ("Lemons", "🍋", "4 pcs", 30, 22),
        ]),
        ("Dairy, Bread & Eggs", "🥛", "#E8F1FB",
        [
            ("Toned Milk", "🥛", "500 ml", 28, 27), ("Farm Eggs", "🥚", "6 pcs", 60, 54),
            ("Whole Wheat Bread", "🍞", "400 g", 55, 50), ("Fresh Paneer", "🧀", "200 g", 95, 85),
            ("Salted Butter", "🧈", "100 g", 58, 56), ("Set Curd", "🥣", "400 g", 45, 40),
        ]),
        ("Snacks & Munchies", "🍿", "#FFF3DC",
        [
            ("Salted Potato Chips", "🥔", "52 g", 20, 20), ("Roasted Peanuts", "🥜", "200 g", 70, 59),
            ("Butter Popcorn", "🍿", "90 g", 45, 38), ("Masala Peanuts", "🥜", "150 g", 55, 45),
            ("Dark Chocolate Bar", "🍫", "100 g", 120, 99), ("Digestive Biscuits", "🍪", "250 g", 60, 52),
        ]),
        ("Cold Drinks & Juices", "🧃", "#FDE7EC",
        [
            ("Mango Juice", "🥭", "1 L", 110, 95), ("Orange Juice", "🍊", "1 L", 120, 99),
            ("Sparkling Water", "💧", "750 ml", 60, 55), ("Coconut Water", "🥥", "200 ml", 50, 45),
            ("Iced Lemon Tea", "🍋", "350 ml", 40, 35),
        ]),
        ("Atta, Rice & Dal", "🌾", "#F5EEE0",
        [
            ("Whole Wheat Atta", "🌾", "5 kg", 290, 249), ("Basmati Rice", "🍚", "1 kg", 160, 135),
            ("Toor Dal", "🫘", "1 kg", 180, 159), ("Moong Dal", "🫘", "500 g", 90, 79),
            ("Sunflower Oil", "🫗", "1 L", 165, 145), ("Iodised Salt", "🧂", "1 kg", 28, 25),
        ]),
        ("Breakfast & Instant Food", "🥣", "#EEE8FB",
        [
            ("Rolled Oats", "🥣", "1 kg", 199, 169), ("Corn Flakes", "🥣", "475 g", 190, 165),
            ("Instant Noodles", "🍜", "4 x 70 g", 60, 56), ("Poha (Thick)", "🍚", "500 g", 50, 42),
            ("Wildflower Honey", "🍯", "250 g", 160, 139),
        ]),
        ("Personal Care", "🧴", "#E2F6F4",
        [
            ("Herbal Bath Soap", "🧼", "3 x 100 g", 120, 99), ("Mint Toothpaste", "🪥", "150 g", 99, 89),
            ("Aloe Shampoo", "🧴", "340 ml", 260, 219), ("Hand Wash Refill", "🧴", "750 ml", 149, 119),
        ]),
        ("Cleaning Essentials", "🧽", "#F0F0F0",
        [
            ("Dishwash Liquid", "🧽", "500 ml", 110, 99), ("Detergent Powder", "🧺", "1 kg", 140, 119),
            ("Floor Cleaner", "🫧", "1 L", 199, 169), ("Garbage Bags (Medium)", "🗑️", "30 pcs", 120, 95),
        ]),
    ];
}
