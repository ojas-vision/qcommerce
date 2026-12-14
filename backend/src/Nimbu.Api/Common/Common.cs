using System.Security.Claims;
using Microsoft.AspNetCore.Diagnostics;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Nimbu.Api.Common;

/// <summary>
/// Throw this for any expected business error (not found, not allowed, out of stock…).
/// The global handler turns it into an RFC 7807 problem+json response with a stable <c>code</c>.
/// </summary>
public class AppException(int status, string code, string message) : Exception(message)
{
    public int Status { get; } = status;
    public string Code { get; } = code;

    public static AppException NotFound(string what) => new(404, "not_found", $"{what} not found.");
    public static AppException BadRequest(string code, string message) => new(400, code, message);
    public static AppException Conflict(string code, string message) => new(409, code, message);
    public static AppException Forbidden(string message = "You are not allowed to do this.") => new(403, "forbidden", message);
}

public class GlobalExceptionHandler(ILogger<GlobalExceptionHandler> logger, IProblemDetailsService problems) : IExceptionHandler
{
    public async ValueTask<bool> TryHandleAsync(HttpContext ctx, Exception ex, CancellationToken ct)
    {
        var (status, code, title) = ex switch
        {
            AppException a => (a.Status, a.Code, a.Message),
            DbUpdateConcurrencyException => (409, "concurrent_update", "Someone else changed this at the same time. Refresh and try again."),
            BadHttpRequestException b => (b.StatusCode, "bad_request", b.Message),
            _ => (500, "server_error", "Something went wrong on our side."),
        };
        if (status >= 500) logger.LogError(ex, "Unhandled error on {Path}", ctx.Request.Path);

        ctx.Response.StatusCode = status;
        var details = new ProblemDetails { Status = status, Title = title };
        details.Extensions["code"] = code;
        return await problems.TryWriteAsync(new ProblemDetailsContext { HttpContext = ctx, ProblemDetails = details, Exception = ex });
    }
}

public record PagedResult<T>(IReadOnlyList<T> Items, int Page, int PageSize, int Total)
{
    public int TotalPages => PageSize == 0 ? 0 : (int)Math.Ceiling(Total / (double)PageSize);
}

/// <summary>Query-string paging with safe limits: ?page=1&amp;pageSize=20</summary>
public record PageQuery(int Page = 1, int PageSize = 20)
{
    public int SafePage => Math.Max(1, Page);
    public int SafeSize => Math.Clamp(PageSize, 1, 100);
    public int Skip => (SafePage - 1) * SafeSize;
}

public static class PagingExtensions
{
    public static async Task<PagedResult<T>> ToPagedAsync<T>(this IQueryable<T> query, PageQuery q, CancellationToken ct = default)
    {
        var total = await query.CountAsync(ct);
        var items = await query.Skip(q.Skip).Take(q.SafeSize).ToListAsync(ct);
        return new PagedResult<T>(items, q.SafePage, q.SafeSize, total);
    }
}

public static class ClaimsExtensions
{
    public static Guid UserId(this ClaimsPrincipal user) =>
        Guid.TryParse(user.FindFirstValue(ClaimTypes.NameIdentifier) ?? user.FindFirstValue("sub"), out var id)
            ? id
            : throw new AppException(401, "unauthorized", "Not signed in.");
}

public static class Geo
{
    /// <summary>Great-circle distance in kilometres (haversine).</summary>
    public static double DistanceKm(double lat1, double lon1, double lat2, double lon2)
    {
        const double R = 6371;
        double ToRad(double d) => d * Math.PI / 180;
        var dLat = ToRad(lat2 - lat1);
        var dLon = ToRad(lon2 - lon1);
        var a = Math.Sin(dLat / 2) * Math.Sin(dLat / 2) +
                Math.Cos(ToRad(lat1)) * Math.Cos(ToRad(lat2)) * Math.Sin(dLon / 2) * Math.Sin(dLon / 2);
        return R * 2 * Math.Atan2(Math.Sqrt(a), Math.Sqrt(1 - a));
    }
}

public static class Phone
{
    /// <summary>Normalises Indian mobile numbers to +91XXXXXXXXXX. Other inputs must already be +E.164.</summary>
    public static string Normalize(string input)
    {
        var digits = new string(input.Where(c => char.IsDigit(c) || c == '+').ToArray());
        if (digits.StartsWith('+') && digits.Length is >= 11 and <= 16) return digits;
        if (digits.Length == 10) return "+91" + digits;
        if (digits.Length == 12 && digits.StartsWith("91")) return "+" + digits;
        throw AppException.BadRequest("invalid_phone", "Enter a valid 10-digit mobile number.");
    }
}

/// <summary>
/// Accepts either an Npgsql connection string or a postgres:// URL (the format Neon and Render show),
/// and returns an Npgsql connection string.
/// </summary>
public static class DatabaseUrl
{
    public static string ToNpgsql(string value)
    {
        if (!value.StartsWith("postgres://") && !value.StartsWith("postgresql://")) return value;

        var uri = new Uri(value);
        var userInfo = uri.UserInfo.Split(':', 2);
        var query = System.Web.HttpUtility.ParseQueryString(uri.Query);
        var b = new Npgsql.NpgsqlConnectionStringBuilder
        {
            Host = uri.Host,
            Port = uri.Port > 0 ? uri.Port : 5432,
            Database = uri.AbsolutePath.Trim('/'),
            Username = Uri.UnescapeDataString(userInfo[0]),
            Password = userInfo.Length > 1 ? Uri.UnescapeDataString(userInfo[1]) : null,
            // Free-tier friendly defaults: a small pool (Neon free allows few direct connections) and a
            // generous connect timeout because a suspended Neon compute takes a few seconds to wake.
            MaxPoolSize = int.TryParse(query["pool"], out var pool) ? pool : 10,
            Timeout = 30,
            KeepAlive = 30,
        };
        // Behind Neon's PgBouncer ("-pooler" host) session state is not kept between transactions.
        if (uri.Host.Contains("-pooler")) b.NoResetOnClose = true;
        var sslMode = query["sslmode"];
        if (!string.IsNullOrEmpty(sslMode) && Enum.TryParse<Npgsql.SslMode>(sslMode.Replace("-", ""), true, out var mode))
            b.SslMode = mode;
        return b.ConnectionString;
    }
}
