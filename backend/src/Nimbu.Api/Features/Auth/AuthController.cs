using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.EntityFrameworkCore;
using Nimbu.Api.Common;
using Nimbu.Api.Data;

namespace Nimbu.Api.Features.Auth;

public record RequestOtpBody([Required, StringLength(20, MinimumLength = 10)] string Phone);
public record RequestOtpResponse(string Phone, int ExpiresInSeconds, string? DevCode);
public record VerifyOtpBody(
    [Required, StringLength(20, MinimumLength = 10)] string Phone,
    [Required, RegularExpression(@"^\d{4,6}$")] string Code,
    [StringLength(100)] string? Name);
public record RefreshBody([Required] string RefreshToken);

public record StoreRef(Guid Id, string Name);
public record UserDto(Guid Id, string Phone, string? Name, string? Email, string[] Roles, StoreRef? Store, bool IsActive, DateTimeOffset CreatedAt)
{
    public static UserDto From(User u) => new(u.Id, u.Phone, u.Name, u.Email,
        u.Roles.Select(r => r.Role.ToString()).OrderBy(r => r).ToArray(),
        u.Store is null ? null : new StoreRef(u.Store.Id, u.Store.Name), u.IsActive, u.CreatedAt);
}
public record AuthResponse(string AccessToken, DateTimeOffset AccessTokenExpiresAt, string RefreshToken, UserDto User);

[ApiController]
[Route("api/auth")]
public class AuthController(AppDbContext db, OtpService otp, TokenService tokens) : ControllerBase
{
    /// <summary>Step 1: send a one-time code to the phone. In development the SMS is only logged.</summary>
    [HttpPost("otp/request")]
    [EnableRateLimiting("otp")]
    public async Task<RequestOtpResponse> RequestOtp(RequestOtpBody body, CancellationToken ct)
    {
        var phone = Phone.Normalize(body.Phone);
        var devCode = await otp.RequestAsync(phone, ct);
        return new RequestOtpResponse(phone, 300, devCode);
    }

    /// <summary>Step 2: verify the code. New phone numbers are registered as customers automatically.</summary>
    [HttpPost("otp/verify")]
    [EnableRateLimiting("otp")]
    public async Task<AuthResponse> VerifyOtp(VerifyOtpBody body, CancellationToken ct)
    {
        var phone = Phone.Normalize(body.Phone);
        await otp.VerifyAsync(phone, body.Code, ct);

        var user = await db.Users.Include(u => u.Roles).Include(u => u.Store).FirstOrDefaultAsync(u => u.Phone == phone, ct);
        if (user is null)
        {
            user = new User { Phone = phone, Name = body.Name?.Trim() };
            user.Roles.Add(new UserRole { Role = Role.Customer });
            db.Users.Add(user);
            await db.SaveChangesAsync(ct);
        }
        else if (!user.IsActive)
        {
            throw AppException.Forbidden("This account is disabled. Contact support.");
        }
        else if (string.IsNullOrWhiteSpace(user.Name) && !string.IsNullOrWhiteSpace(body.Name))
        {
            user.Name = body.Name.Trim();
            await db.SaveChangesAsync(ct);
        }

        var pair = await tokens.IssueAsync(user, ct);
        return new AuthResponse(pair.AccessToken, pair.AccessTokenExpiresAt, pair.RefreshToken, UserDto.From(user));
    }

    /// <summary>Swap a refresh token for a new token pair. Roles are re-read, so role changes apply here.</summary>
    [HttpPost("refresh")]
    public async Task<AuthResponse> Refresh(RefreshBody body, CancellationToken ct)
    {
        var (user, pair) = await tokens.RefreshAsync(body.RefreshToken, ct);
        await db.Entry(user).Reference(u => u.Store).LoadAsync(ct);
        return new AuthResponse(pair.AccessToken, pair.AccessTokenExpiresAt, pair.RefreshToken, UserDto.From(user));
    }

    [HttpPost("logout")]
    public async Task<IActionResult> Logout(RefreshBody body, CancellationToken ct)
    {
        await tokens.RevokeAsync(body.RefreshToken, ct);
        return NoContent();
    }
}

public record UpdateMeBody([StringLength(100, MinimumLength = 1)] string? Name, [EmailAddress, StringLength(200)] string? Email);

[ApiController]
[Authorize]
[Route("api/me")]
public class MeController(AppDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<UserDto> Get(CancellationToken ct) => UserDto.From(await Load(ct));

    [HttpPatch]
    public async Task<UserDto> Update(UpdateMeBody body, CancellationToken ct)
    {
        var user = await Load(ct);
        if (body.Name is not null) user.Name = body.Name.Trim();
        if (body.Email is not null) user.Email = body.Email.Trim();
        await db.SaveChangesAsync(ct);
        return UserDto.From(user);
    }

    private async Task<User> Load(CancellationToken ct) =>
        await db.Users.Include(u => u.Roles).Include(u => u.Store).FirstOrDefaultAsync(u => u.Id == User.UserId(), ct)
        ?? throw AppException.NotFound("User");
}
