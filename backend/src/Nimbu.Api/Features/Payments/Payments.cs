using System.ComponentModel.DataAnnotations;
using System.Security.Cryptography;
using System.Text;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Options;
using Nimbu.Api.Common;
using Nimbu.Api.Data;
using Nimbu.Api.Features.Orders;

namespace Nimbu.Api.Features.Payments;

public class PaymentOptions
{
    public const string Section = "Payments";
    /// <summary>Public key id the app passes to the checkout widget (test keys start with rzp_test_).</summary>
    public string KeyId { get; set; } = "rzp_test_mock";
    /// <summary>Secret used to verify signatures. The mock uses it to sign too. Never commit a live secret.</summary>
    public string KeySecret { get; set; } = "mock_secret_change_me";
    /// <summary>Exposes /api/payments/mock-checkout, which plays the role of Razorpay's hosted checkout. Off in production.</summary>
    public bool MockCheckoutEnabled { get; set; } = true;
}

/// <summary>
/// The slice of a payment gateway we use. It follows Razorpay's flow: create a gateway order on the server,
/// let the app collect payment, then verify the signature the gateway returns. To go live, add a RazorpayGateway
/// that calls https://api.razorpay.com/v1/orders with the key pair, and register it instead of the mock.
/// </summary>
public interface IPaymentGateway
{
    string Name { get; }
    Task<string> CreateOrderAsync(decimal amount, string receipt, CancellationToken ct);
    bool VerifySignature(string providerOrderId, string providerPaymentId, string signature);
}

public class MockRazorpayGateway(IOptions<PaymentOptions> options) : IPaymentGateway
{
    public string Name => "mock-razorpay";

    public Task<string> CreateOrderAsync(decimal amount, string receipt, CancellationToken ct) =>
        Task.FromResult("order_mock_" + Convert.ToHexString(RandomNumberGenerator.GetBytes(7)).ToLowerInvariant());

    // Same scheme Razorpay uses: HMAC_SHA256(order_id + "|" + payment_id, key_secret), hex encoded.
    public string Sign(string providerOrderId, string providerPaymentId) =>
        Convert.ToHexString(HMACSHA256.HashData(Encoding.UTF8.GetBytes(options.Value.KeySecret),
            Encoding.UTF8.GetBytes($"{providerOrderId}|{providerPaymentId}"))).ToLowerInvariant();

    public bool VerifySignature(string providerOrderId, string providerPaymentId, string signature) =>
        CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(Sign(providerOrderId, providerPaymentId)),
            Encoding.UTF8.GetBytes(signature.ToLowerInvariant()));
}

public record CreatePaymentResponse(string Provider, string KeyId, string ProviderOrderId, long AmountPaise, string Currency, string OrderNumber);
public record VerifyPaymentBody([Required] string ProviderOrderId, [Required] string ProviderPaymentId, [Required] string Signature);
public record MockCheckoutBody(bool Success = true);
public record MockCheckoutResponse(string ProviderOrderId, string? ProviderPaymentId, string? Signature, bool Success);

[ApiController]
[Authorize]
[Route("api/payments")]
public class PaymentsController(AppDbContext db, IPaymentGateway gateway, OrderService orders, IOptions<PaymentOptions> options) : ControllerBase
{
    /// <summary>Step 1 (online payment): create a gateway order for an order waiting for payment.</summary>
    [HttpPost("orders/{orderId:guid}")]
    public async Task<CreatePaymentResponse> Create(Guid orderId, CancellationToken ct)
    {
        var order = await db.Orders.FirstOrDefaultAsync(o => o.Id == orderId && o.CustomerId == User.UserId(), ct)
            ?? throw AppException.NotFound("Order");
        if (order.Status != OrderStatus.PendingPayment)
            throw AppException.Conflict("not_payable", "This order is not waiting for payment.");

        var providerOrderId = await gateway.CreateOrderAsync(order.Total, order.OrderNumber, ct);
        db.Payments.Add(new Payment
        {
            OrderId = order.Id, Provider = gateway.Name, ProviderOrderId = providerOrderId,
            Amount = order.Total, Status = PaymentStatus.Pending,
        });
        await db.SaveChangesAsync(ct);
        return new CreatePaymentResponse(gateway.Name, options.Value.KeyId, providerOrderId, (long)(order.Total * 100), "INR", order.OrderNumber);
    }

    /// <summary>Step 3: the app sends back what the checkout returned; we check the signature and confirm the order.</summary>
    [HttpPost("verify")]
    public async Task<OrderDto> Verify(VerifyPaymentBody body, CancellationToken ct)
    {
        var payment = await db.Payments.FirstOrDefaultAsync(p => p.ProviderOrderId == body.ProviderOrderId, ct)
            ?? throw AppException.NotFound("Payment");
        var order = await orders.GetAsync(payment.OrderId, ct);
        if (order.CustomerId != User.UserId()) throw AppException.NotFound("Payment");

        if (!gateway.VerifySignature(body.ProviderOrderId, body.ProviderPaymentId, body.Signature))
        {
            payment.Status = PaymentStatus.Failed;
            await db.SaveChangesAsync(ct);
            throw AppException.BadRequest("payment_verification_failed", "We could not verify this payment.");
        }

        if (order.Status == OrderStatus.PendingPayment)
        {
            payment.Status = PaymentStatus.Paid;
            payment.ProviderPaymentId = body.ProviderPaymentId;
            order.PaymentStatus = PaymentStatus.Paid;
            await orders.TransitionAsync(order, OrderAction.ConfirmPayment, User.UserId(), "Payment received", ct);
        }
        return OrderDto.From(order, showCode: true);
    }

    /// <summary>
    /// Step 2, mock only: stands in for Razorpay's checkout screen. Returns a payment id and a valid signature
    /// (or a failure). Disabled when Payments__MockCheckoutEnabled=false.
    /// </summary>
    [HttpPost("mock-checkout/{providerOrderId}")]
    public async Task<MockCheckoutResponse> MockCheckout(string providerOrderId, MockCheckoutBody body, CancellationToken ct)
    {
        if (!options.Value.MockCheckoutEnabled || gateway is not MockRazorpayGateway mock) throw AppException.NotFound("Endpoint");
        var payment = await db.Payments.AsNoTracking()
            .Where(p => p.ProviderOrderId == providerOrderId)
            .Select(p => new { p.OrderId })
            .FirstOrDefaultAsync(ct) ?? throw AppException.NotFound("Payment");
        if (!await db.Orders.AnyAsync(o => o.Id == payment.OrderId && o.CustomerId == User.UserId(), ct)) throw AppException.NotFound("Payment");

        if (!body.Success) return new MockCheckoutResponse(providerOrderId, null, null, false);
        var paymentId = "pay_mock_" + Convert.ToHexString(RandomNumberGenerator.GetBytes(7)).ToLowerInvariant();
        return new MockCheckoutResponse(providerOrderId, paymentId, mock.Sign(providerOrderId, paymentId), true);
    }
}
