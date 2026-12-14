using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Tokens;
using Nimbu.Api.Common;
using Nimbu.Api.Data;

namespace Nimbu.Api.Features.Auth;

public class JwtOptions
{
    public const string Section = "Jwt";
    /// <summary>At least 32 characters. Set Jwt__Secret in the environment; never commit a real one.</summary>
    public string Secret { get; set; } = "";
    public string Issuer { get; set; } = "nimbu-api";
    public string Audience { get; set; } = "nimbu-clients";
    public int AccessTokenMinutes { get; set; } = 30;
    public int RefreshTokenDays { get; set; } = 30;
}

public class OtpOptions
{
    public const string Section = "Otp";
    public int TtlMinutes { get; set; } = 5;
    public int MaxAttempts { get; set; } = 5;
    /// <summary>Development / demo only: every OTP is this code (e.g. 123456). Leave empty in production.</summary>
    public string? DevFixedCode { get; set; }
    /// <summary>Development only: return the OTP in the API response so you can log in without SMS.</summary>
    public bool ExposeInResponse { get; set; }
}

/// <summary>Sends the OTP SMS. Swap <see cref="ConsoleSmsSender"/> for an MSG91 / Twilio implementation in production.</summary>
public interface ISmsSender
{
    Task SendAsync(string phone, string message, CancellationToken ct);
}

public class ConsoleSmsSender(ILogger<ConsoleSmsSender> logger) : ISmsSender
{
    public Task SendAsync(string phone, string message, CancellationToken ct)
    {
        logger.LogInformation("[MOCK SMS] to {Phone}: {Message}", phone, message);
        return Task.CompletedTask;
    }
}

public static class Hashing
{
    public static string Sha256(string value) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(value)));
}

public class OtpService(AppDbContext db, ISmsSender sms, IOptions<OtpOptions> options)
{
    private readonly OtpOptions _opt = options.Value;

    /// <returns>The code, only when ExposeInResponse is on (development).</returns>
    public async Task<string?> RequestAsync(string phone, CancellationToken ct)
    {
        var code = string.IsNullOrEmpty(_opt.DevFixedCode)
            ? RandomNumberGenerator.GetInt32(0, 1_000_000).ToString("D6")
            : _opt.DevFixedCode;

        // Invalidate earlier unused codes for this number.
        await db.OtpCodes.Where(o => o.Phone == phone && !o.Consumed)
            .ExecuteUpdateAsync(s => s.SetProperty(o => o.Consumed, true), ct);

        db.OtpCodes.Add(new OtpCode
        {
            Phone = phone,
            CodeHash = Hashing.Sha256(phone + ":" + code),
            ExpiresAt = DateTimeOffset.UtcNow.AddMinutes(_opt.TtlMinutes),
        });
        await db.SaveChangesAsync(ct);
        await sms.SendAsync(phone, $"{code} is your Nimbu login code. It expires in {_opt.TtlMinutes} minutes.", ct);
        return _opt.ExposeInResponse ? code : null;
    }

    public async Task VerifyAsync(string phone, string code, CancellationToken ct)
    {
        var otp = await db.OtpCodes
            .Where(o => o.Phone == phone && !o.Consumed && o.ExpiresAt > DateTimeOffset.UtcNow)
            .OrderByDescending(o => o.CreatedAt)
            .FirstOrDefaultAsync(ct)
            ?? throw AppException.BadRequest("otp_expired", "The code has expired. Request a new one.");

        if (otp.Attempts >= _opt.MaxAttempts)
            throw AppException.BadRequest("otp_locked", "Too many wrong attempts. Request a new code.");

        var ok = CryptographicOperations.FixedTimeEquals(
            Encoding.UTF8.GetBytes(otp.CodeHash), Encoding.UTF8.GetBytes(Hashing.Sha256(phone + ":" + code)));
        if (!ok)
        {
            otp.Attempts++;
            await db.SaveChangesAsync(ct);
            throw AppException.BadRequest("otp_invalid", "That code is not right.");
        }
        otp.Consumed = true;
        await db.SaveChangesAsync(ct);
    }
}

public record TokenPair(string AccessToken, DateTimeOffset AccessTokenExpiresAt, string RefreshToken);

public class TokenService(AppDbContext db, IOptions<JwtOptions> options)
{
    private readonly JwtOptions _opt = options.Value;

    public async Task<TokenPair> IssueAsync(User user, CancellationToken ct)
    {
        var expires = DateTimeOffset.UtcNow.AddMinutes(_opt.AccessTokenMinutes);
        var claims = new List<Claim>
        {
            new(JwtRegisteredClaimNames.Sub, user.Id.ToString()),
            new("phone", user.Phone),
            new(JwtRegisteredClaimNames.Jti, Guid.NewGuid().ToString()),
        };
        claims.AddRange(user.Roles.Select(r => new Claim("role", r.Role.ToString())));
        if (user.StoreId is { } storeId) claims.Add(new Claim("store_id", storeId.ToString()));

        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(_opt.Secret));
        var accessToken = new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = _opt.Issuer,
            Audience = _opt.Audience,
            Subject = new ClaimsIdentity(claims),
            Expires = expires.UtcDateTime,
            SigningCredentials = new SigningCredentials(key, SecurityAlgorithms.HmacSha256),
        });

        var refresh = Convert.ToBase64String(RandomNumberGenerator.GetBytes(48));
        db.RefreshTokens.Add(new RefreshToken
        {
            UserId = user.Id,
            TokenHash = Hashing.Sha256(refresh),
            ExpiresAt = DateTimeOffset.UtcNow.AddDays(_opt.RefreshTokenDays),
        });
        await db.SaveChangesAsync(ct);

        return new TokenPair(accessToken, expires, refresh);
    }

    /// <summary>Rotates a refresh token: the old one is revoked and a new pair is issued with fresh roles.</summary>
    public async Task<(User user, TokenPair tokens)> RefreshAsync(string refreshToken, CancellationToken ct)
    {
        var hash = Hashing.Sha256(refreshToken);
        var stored = await db.RefreshTokens.Include(r => r.User!).ThenInclude(u => u.Roles)
            .FirstOrDefaultAsync(r => r.TokenHash == hash, ct);
        if (stored is null || stored.RevokedAt is not null || stored.ExpiresAt < DateTimeOffset.UtcNow || !stored.User!.IsActive)
            throw new AppException(401, "invalid_refresh_token", "Please sign in again.");

        stored.RevokedAt = DateTimeOffset.UtcNow;
        var tokens = await IssueAsync(stored.User, ct);
        return (stored.User, tokens);
    }

    public async Task RevokeAsync(string refreshToken, CancellationToken ct)
    {
        var hash = Hashing.Sha256(refreshToken);
        await db.RefreshTokens.Where(r => r.TokenHash == hash && r.RevokedAt == null)
            .ExecuteUpdateAsync(s => s.SetProperty(r => r.RevokedAt, DateTimeOffset.UtcNow), ct);
    }
}
