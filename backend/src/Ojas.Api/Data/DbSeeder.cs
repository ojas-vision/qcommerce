using Microsoft.EntityFrameworkCore;

namespace Ojas.Api.Data;

/// <summary>
/// Sample data so the app has something to show: two stores in Ahmedabad, 8 categories, ~55 products with stock, and
/// one user per role. Only loaded into an empty database; after that the catalogue is whatever the admin sets up.
/// Safe to run on every start: it only inserts what is missing.
/// </summary>
public static class DbSeeder
{
    public static readonly (string Phone, string Name, Role[] Roles, string? Store)[] DemoUsers =
    [
        ("+919000000001", "Asha (Admin)", [Role.Admin, Role.Customer], null),
        ("+919000000002", "Sanjay (Store staff)", [Role.StoreStaff], "Ojas Navrangpura"),
        ("+919000000003", "Ravi (Rider)", [Role.Rider], "Ojas Navrangpura"),
        ("+919000000004", "Chitra (Customer)", [Role.Customer], null),
        ("+919000000005", "Meera (Customer + Rider)", [Role.Customer, Role.Rider], "Ojas Satellite"),
    ];

    public static async Task SeedAsync(AppDbContext db, ILogger logger, CancellationToken ct = default)
    {
        if (!await db.Stores.AnyAsync(ct))
        {
            db.Stores.AddRange(
                new Store { Name = "Ojas Navrangpura", Address = "C G Road, Navrangpura, Ahmedabad 380009", Latitude = 23.0365, Longitude = 72.5611, ServiceRadiusKm = 4 },
                new Store { Name = "Ojas Satellite", Address = "Jodhpur Cross Road, Satellite, Ahmedabad 380015", Latitude = 23.0258, Longitude = 72.5073, ServiceRadiusKm = 4 });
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
                        Description = $"{pName}, {unit}. Made fresh and delivered from your nearest Ojas store." };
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
                    UserId = user.Id, Label = "Home", Line1 = "B-14, Shanti Park Society", Line2 = "Near Swastik Char Rasta",
                    City = "Ahmedabad", Pincode = "380009", Latitude = 23.0395, Longitude = 72.5580,
                });
            if (roles.Contains(Role.Rider))
                db.RiderStatuses.Add(new RiderStatus { UserId = user.Id, IsOnline = false });
        }
        await db.SaveChangesAsync(ct);
    }

    private static string Slug(string s) =>
        System.Text.RegularExpressions.Regex.Replace(s.ToLowerInvariant(), "[^a-z0-9]+", "-").Trim('-');

    // (category, emoji, tile colour, products: (name, emoji, pack size, MRP, price))
    private static readonly (string Name, string Icon, string Color, (string, string, string, decimal, decimal)[] Products)[] Catalog =
    [
        ("Fresh Snacks", "🥟", "#FFE8D6",
        [
            ("Fafda", "🥖", "250 g", 100, 90), ("Khaman Dhokla", "🧀", "500 g", 130, 120),
            ("Nylon Khaman", "🧀", "500 g", 150, 135), ("White Dhokla", "🍰", "500 g", 120, 110),
            ("Khandvi", "🌯", "250 g", 140, 125), ("Patra", "🥬", "250 g", 120, 105),
            ("Punjabi Samosa", "🥟", "4 pcs", 80, 72), ("Lilva Kachori", "🧆", "6 pcs", 120, 108),
            ("Methi Gota", "🧆", "250 g", 90, 80), ("Kutchi Dabeli", "🍔", "2 pcs", 70, 60),
        ]),
        ("Jalebi & Mithai", "🍥", "#FFE0E6",
        [
            ("Jalebi", "🍥", "250 g", 120, 110), ("Mohanthal", "🍫", "250 g", 220, 199),
            ("Kaju Katli", "💠", "250 g", 380, 345), ("Kesar Shrikhand", "🍨", "500 g", 180, 160),
            ("Sweet Ghughra", "🥟", "250 g", 160, 145), ("Sukhdi", "🍪", "250 g", 140, 125),
            ("Basundi", "🍮", "500 ml", 190, 175), ("Gulab Jamun", "🍡", "8 pcs", 150, 135),
        ]),
        ("Namkeen & Sev", "🥜", "#FFF1C2",
        [
            ("Ratlami Sev", "🌶️", "400 g", 140, 125), ("Nylon Sev", "🍝", "400 g", 120, 108),
            ("Bhavnagari Gathiya", "🥢", "400 g", 150, 135), ("Tikha Gathiya", "🌶️", "400 g", 150, 135),
            ("Aloo Bhujia", "🥔", "400 g", 130, 115), ("Salted Moong Dal", "🫘", "400 g", 140, 125),
            ("Masala Peanuts", "🥜", "400 g", 110, 95), ("Navratan Mixture", "🥣", "400 g", 160, 142),
            ("Poha Chevdo", "🍚", "400 g", 120, 105), ("Cornflakes Chevdo", "🌽", "400 g", 140, 125),
        ]),
        ("Khakhra & Thepla", "🫓", "#F5E6D0",
        [
            ("Plain Khakhra", "🫓", "200 g", 80, 72), ("Methi Khakhra", "🫓", "200 g", 85, 76),
            ("Jeera Khakhra", "🫓", "200 g", 85, 76), ("Masala Khakhra", "🫓", "200 g", 90, 80),
            ("Methi Thepla", "🫓", "8 pcs", 100, 90), ("Bajra Bhakhri", "🫓", "6 pcs", 90, 80),
        ]),
        ("Chakri, Mathri & Puri", "🌀", "#EDE4FF",
        [
            ("Rice Chakri", "🌀", "250 g", 120, 108), ("Methi Mathri", "🍪", "250 g", 110, 99),
            ("Farsi Puri", "🫓", "250 g", 100, 90), ("Masala Puri", "🍘", "250 g", 100, 90),
            ("Chorafali", "🥢", "200 g", 120, 105), ("Sakkarpara", "🍬", "250 g", 110, 99),
        ]),
        ("Chutneys & Pickles", "🫙", "#E3F5E6",
        [
            ("Kadhi Chutney (for Fafda)", "🥣", "200 g", 60, 50), ("Green Chutney", "🌿", "200 g", 60, 50),
            ("Sweet Tamarind Chutney", "🫙", "250 g", 80, 70), ("Mango Chhundo", "🥭", "400 g", 220, 195),
            ("Gor Keri Pickle", "🥭", "400 g", 200, 179), ("Papaya Sambharo", "🥗", "200 g", 70, 60),
            ("Fried Green Chillies", "🌶️", "100 g", 40, 35),
        ]),
        ("Gift Boxes & Combos", "🎁", "#FFE3EC",
        [
            ("Fafda-Jalebi Breakfast Combo", "🍥", "Serves 2", 240, 199), ("Diwali Namkeen Box", "🎁", "1 kg", 650, 549),
            ("Mithai Gift Box", "🎁", "500 g", 600, 520), ("Tea-time Snack Hamper", "🧺", "4 packs", 520, 449),
        ]),
        ("Chai & Drinks", "☕", "#E6F0FA",
        [
            ("Masala Chai Premix", "☕", "200 g", 150, 129), ("Chaas (Buttermilk)", "🥛", "500 ml", 30, 25),
            ("Kesar Lassi", "🥛", "200 ml", 50, 45), ("Variyali Sharbat", "🧃", "750 ml", 160, 140),
            ("Kokum Sharbat", "🧃", "750 ml", 170, 150),
        ]),
    ];
}
