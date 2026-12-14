using System.Text;
using System.Text.Json.Serialization;
using System.Threading.RateLimiting;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.HttpOverrides;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;
using Ojas.Api.Common;
using Ojas.Api.Data;
using Ojas.Api.Features.Auth;
using Ojas.Api.Features.Notifications;
using Ojas.Api.Features.Orders;
using Ojas.Api.Features.Payments;
using Ojas.Api.Realtime;
using Scalar.AspNetCore;

var builder = WebApplication.CreateBuilder(args);
var config = builder.Configuration;

// Render sets PORT; locally launchSettings.json decides.
if (Environment.GetEnvironmentVariable("PORT") is { Length: > 0 } port)
    builder.WebHost.UseUrls($"http://0.0.0.0:{port}");

// ── Database ──────────────────────────────────────────────────────────────
// DATABASE_URL (postgres://… as Neon/Render show it) wins over ConnectionStrings:Default.
var rawConnection = config["DATABASE_URL"] is { Length: > 0 } url ? url : config.GetConnectionString("Default");
if (string.IsNullOrWhiteSpace(rawConnection))
    throw new InvalidOperationException("Set DATABASE_URL or ConnectionStrings__Default.");
var connectionString = DatabaseUrl.ToNpgsql(rawConnection);

builder.Services.AddDbContext<AppDbContext>(o => o.UseNpgsql(connectionString, npg =>
{
    // Neon's free tier suspends idle databases; the first query after a pause can fail while it wakes up.
    npg.EnableRetryOnFailure(maxRetryCount: 5, maxRetryDelay: TimeSpan.FromSeconds(5), errorCodesToAdd: null);
    npg.CommandTimeout(30);
}));

// ── Auth ──────────────────────────────────────────────────────────────────
builder.Services.Configure<JwtOptions>(config.GetSection(JwtOptions.Section));
builder.Services.Configure<OtpOptions>(config.GetSection(OtpOptions.Section));
builder.Services.Configure<PaymentOptions>(config.GetSection(PaymentOptions.Section));
var jwt = config.GetSection(JwtOptions.Section).Get<JwtOptions>() ?? new JwtOptions();
if (jwt.Secret.Length < 32)
    throw new InvalidOperationException("Jwt:Secret must be at least 32 characters. Set the Jwt__Secret environment variable.");

builder.Services.AddAuthentication(JwtBearerDefaults.AuthenticationScheme).AddJwtBearer(o =>
{
    o.MapInboundClaims = false;
    o.TokenValidationParameters = new TokenValidationParameters
    {
        ValidIssuer = jwt.Issuer,
        ValidAudience = jwt.Audience,
        IssuerSigningKey = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(jwt.Secret)),
        NameClaimType = "sub",
        RoleClaimType = "role",
        ClockSkew = TimeSpan.FromSeconds(30),
    };
    // Browsers can't set headers on WebSocket connections, so SignalR sends the token in the query string.
    o.Events = new JwtBearerEvents
    {
        OnMessageReceived = ctx =>
        {
            var token = ctx.Request.Query["access_token"];
            if (!string.IsNullOrEmpty(token) && ctx.HttpContext.Request.Path.StartsWithSegments("/hubs"))
                ctx.Token = token;
            return Task.CompletedTask;
        },
    };
});
builder.Services.AddAuthorization();

// ── App services ──────────────────────────────────────────────────────────
builder.Services.AddScoped<OtpService>();
builder.Services.AddScoped<TokenService>();
builder.Services.AddSingleton<ISmsSender, ConsoleSmsSender>();
builder.Services.AddScoped<OrderService>();
builder.Services.AddSingleton<IOrderNotifier, SignalROrderNotifier>();
builder.Services.AddSingleton<IPaymentGateway, MockRazorpayGateway>();
builder.Services.AddHostedService<UnpaidOrderExpiryJob>();

// Notifications: inbox + live banner + push. Push goes through Firebase when its credentials are present
// (see docs/FIREBASE.md); otherwise pushes are only logged, so everything else still works.
builder.Services.Configure<FirebaseOptions>(config.GetSection(FirebaseOptions.Section));
builder.Services.AddSingleton<PushQueue>();
builder.Services.AddSingleton<IPushSender>(sp =>
{
    var options = sp.GetRequiredService<Microsoft.Extensions.Options.IOptions<FirebaseOptions>>().Value;
    var log = sp.GetRequiredService<ILoggerFactory>().CreateLogger("Firebase");
    var messaging = FirebasePushSender.TryCreate(options, builder.Environment.ContentRootPath, log);
    return messaging is null
        ? new LogPushSender(sp.GetRequiredService<ILogger<LogPushSender>>())
        : new FirebasePushSender(messaging, sp.GetRequiredService<ILogger<FirebasePushSender>>());
});
builder.Services.AddScoped<NotificationService>();
builder.Services.AddScoped<OrderAlerts>();
builder.Services.AddHostedService<PushWorker>();

// ── Web plumbing ──────────────────────────────────────────────────────────
builder.Services.AddControllers().AddJsonOptions(o => o.JsonSerializerOptions.Converters.Add(new JsonStringEnumConverter()));
builder.Services.AddSignalR().AddJsonProtocol(o => o.PayloadSerializerOptions.Converters.Add(new JsonStringEnumConverter()));
builder.Services.AddProblemDetails();
builder.Services.AddExceptionHandler<GlobalExceptionHandler>();
builder.Services.AddOpenApi();
builder.Services.AddHealthChecks().AddDbContextCheck<AppDbContext>("database");

// Allowed web origins, comma separated (the Angular dashboard; Flutter web during development).
var origins = (config["Cors:Origins"] ?? "http://localhost:4200")
    .Split(',', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
var isDev = builder.Environment.IsDevelopment();
builder.Services.AddCors(o => o.AddDefaultPolicy(p => p
    // In development any localhost port is fine (Flutter web picks a random one).
    .SetIsOriginAllowed(origin => origins.Contains(origin) || (isDev && new Uri(origin).Host is "localhost" or "127.0.0.1"))
    .AllowAnyHeader().AllowAnyMethod().AllowCredentials()));

// OTP endpoints are the obvious abuse target: 10 requests per minute per IP.
builder.Services.AddRateLimiter(o =>
{
    o.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
    o.AddPolicy("otp", ctx => RateLimitPartition.GetFixedWindowLimiter(
        ctx.Connection.RemoteIpAddress?.ToString() ?? "unknown",
        _ => new FixedWindowRateLimiterOptions { PermitLimit = 10, Window = TimeSpan.FromMinutes(1) }));
});

builder.Services.Configure<ForwardedHeadersOptions>(o =>
{
    // Render terminates TLS in a proxy in front of the app.
    o.ForwardedHeaders = ForwardedHeaders.XForwardedFor | ForwardedHeaders.XForwardedProto;
    o.KnownIPNetworks.Clear();
    o.KnownProxies.Clear();
});

var app = builder.Build();

// ── Database migrations and seed data ─────────────────────────────────────
// Render's free plan has no pre-deploy step, so the app migrates itself on start.
// Turn off with Database__MigrateOnStartup=false once you run migrations from CI.
using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider.GetRequiredService<AppDbContext>();
    var log = scope.ServiceProvider.GetRequiredService<ILoggerFactory>().CreateLogger("Startup");
    if (config.GetValue("Database:MigrateOnStartup", true))
    {
        log.LogInformation("Applying database migrations…");
        await db.Database.MigrateAsync();
    }
    if (config.GetValue("Database:Seed", true))
        await DbSeeder.SeedAsync(db, log);
}

app.UseForwardedHeaders();
app.UseExceptionHandler();
app.UseStatusCodePages();
app.UseCors();
app.UseRateLimiter();
app.UseAuthentication();
app.UseAuthorization();

app.MapOpenApi();                       // /openapi/v1.json
app.MapScalarApiReference("/docs");     // interactive API docs at /docs
app.MapGet("/", () => Results.Redirect("/docs")).ExcludeFromDescription();
app.MapHealthChecks("/health");
app.MapControllers();
app.MapHub<OrderHub>("/hubs/orders");

app.Run();

public partial class Program;
