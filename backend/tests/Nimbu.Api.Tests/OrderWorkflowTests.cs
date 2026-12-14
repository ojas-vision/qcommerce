using Nimbu.Api.Common;
using Nimbu.Api.Data;
using Nimbu.Api.Features.Orders;

namespace Nimbu.Api.Tests;

public class OrderWorkflowTests
{
    [Fact]
    public void Happy_path_moves_through_every_stage()
    {
        var s = OrderStatus.PendingPayment;
        s = OrderWorkflow.Apply(s, OrderAction.ConfirmPayment);
        Assert.Equal(OrderStatus.Placed, s);
        s = OrderWorkflow.Apply(s, OrderAction.Accept);
        s = OrderWorkflow.Apply(s, OrderAction.StartPacking);
        s = OrderWorkflow.Apply(s, OrderAction.MarkReady);
        s = OrderWorkflow.Apply(s, OrderAction.PickUp);
        s = OrderWorkflow.Apply(s, OrderAction.Deliver);
        Assert.Equal(OrderStatus.Delivered, s);
        Assert.True(OrderWorkflow.IsFinal(s));
    }

    [Theory]
    [InlineData(OrderStatus.Placed, OrderAction.PickUp)]
    [InlineData(OrderStatus.Packing, OrderAction.Deliver)]
    [InlineData(OrderStatus.Delivered, OrderAction.Cancel)]
    [InlineData(OrderStatus.OutForDelivery, OrderAction.Cancel)]
    [InlineData(OrderStatus.Packing, OrderAction.Reject)]
    [InlineData(OrderStatus.Cancelled, OrderAction.Accept)]
    public void Illegal_moves_are_refused_with_409(OrderStatus from, OrderAction action)
    {
        Assert.False(OrderWorkflow.CanApply(from, action));
        var ex = Assert.Throws<AppException>(() => OrderWorkflow.Apply(from, action));
        Assert.Equal(409, ex.Status);
    }

    [Fact]
    public void Cancel_and_reject_release_stock_but_delivery_does_not()
    {
        Assert.True(OrderWorkflow.ReleasesStock(OrderAction.Cancel));
        Assert.True(OrderWorkflow.ReleasesStock(OrderAction.Reject));
        Assert.False(OrderWorkflow.ReleasesStock(OrderAction.Deliver));
    }

    [Fact]
    public void Customers_can_only_cancel_before_the_store_starts()
    {
        Assert.Contains(OrderStatus.Placed, OrderWorkflow.CustomerCancellable);
        Assert.DoesNotContain(OrderStatus.Accepted, OrderWorkflow.CustomerCancellable);
    }

    [Theory]
    [InlineData(100, 25, 4)]
    [InlineData(199, 0, 4)]
    [InlineData(0, 0, 0)]
    public void Fees_follow_the_free_delivery_threshold(decimal subtotal, decimal delivery, decimal handling)
    {
        var fees = Pricing.Fees(subtotal);
        Assert.Equal(delivery, fees.Delivery);
        Assert.Equal(handling, fees.Handling);
    }
}

public class HelperTests
{
    [Theory]
    [InlineData("9000000001", "+919000000001")]
    [InlineData("+91 90000 00001", "+919000000001")]
    [InlineData("919000000001", "+919000000001")]
    public void Phone_numbers_are_normalised(string input, string expected) => Assert.Equal(expected, Phone.Normalize(input));

    [Fact]
    public void Bad_phone_number_is_a_400() => Assert.Equal(400, Assert.Throws<AppException>(() => Phone.Normalize("12345")).Status);

    [Fact]
    public void Postgres_url_becomes_an_npgsql_connection_string()
    {
        var cs = DatabaseUrl.ToNpgsql("postgresql://app:p%40ss@ep-cool-1-pooler.ap-southeast-1.aws.neon.tech/nimbu?sslmode=require");
        var b = new Npgsql.NpgsqlConnectionStringBuilder(cs);
        Assert.Equal("ep-cool-1-pooler.ap-southeast-1.aws.neon.tech", b.Host);
        Assert.Equal(5432, b.Port);
        Assert.Equal("nimbu", b.Database);
        Assert.Equal("app", b.Username);
        Assert.Equal("p@ss", b.Password);
        Assert.Equal(Npgsql.SslMode.Require, b.SslMode);
        Assert.Equal(10, b.MaxPoolSize);
        Assert.True(b.NoResetOnClose);
    }

    [Fact]
    public void Plain_connection_strings_pass_through() =>
        Assert.Equal("Host=localhost;Database=x", DatabaseUrl.ToNpgsql("Host=localhost;Database=x"));

    [Fact]
    public void Distance_between_the_two_demo_stores_is_about_4_km() =>
        Assert.InRange(Geo.DistanceKm(12.9352, 77.6245, 12.9719, 77.6412), 4.0, 4.8);

    [Fact]
    public void Snake_case_names() => Assert.Equal("order_status_events", AppDbContext.ToSnake("OrderStatusEvents"));
}
