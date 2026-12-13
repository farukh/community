using Community.Api.Controllers;
using Community.Api.Data;
using Community.Api.DTOs;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Xunit;

namespace Community.Api.Tests;

public class PromotionsTests
{
    private static readonly DateOnly Start = new(2027, 1, 1);
    private static readonly CancellationToken Ct = CancellationToken.None;
    private sealed class TestClock : TimeProvider
    {
        public DateTimeOffset Now = new(2027, 1, 1, 2, 0, 0, TimeSpan.Zero);
        public override DateTimeOffset GetUtcNow() => Now;
    }

    [Fact]
    public async Task Bundle_conflicts_are_atomic_and_cancellation_frees_the_slot()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var admin = new AdminPromotionsController(db, new TestClock());
        var featured = await Book(admin, PromotionPackage.Featured, 1);
        var conflict = await admin.Create(new(2, PromotionPackage.Both, Start, Start, 10), Ct);
        Assert.IsType<ConflictObjectResult>(conflict.Result);
        Assert.Single(await db.PromotionSlots.ToListAsync());
        Assert.Single(await db.Promotions.ToListAsync());

        var home = await Book(admin, PromotionPackage.Home, 2);
        var cancelled = GetOk(await admin.Cancel(featured.Id, Ct));
        Assert.Equal(0, cancelled.BalanceDue);
        Assert.Equal("Void", cancelled.PaymentStatus);
        await admin.Cancel(home.Id, Ct);
        await Book(admin, PromotionPackage.Both, 2);
        Assert.Equal(2, await db.PromotionSlots.CountAsync());
        var emergency = await admin.Create(new(3, PromotionPackage.Home, Start.AddDays(1), Start.AddDays(2), 10), Ct);
        Assert.IsType<BadRequestObjectResult>(emergency.Result);
    }

    [Fact]
    public async Task Partial_payment_retries_activation_pause_and_Pakistan_midnight_expiry()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var clock = new TestClock();
        var admin = new AdminPromotionsController(db, clock);
        var residents = new PromotionsController(db, clock);
        var booking = await Book(admin, PromotionPackage.Both, 1);
        Assert.Equal(new PublicPromotionsDto(null, null), await residents.Active(Ct));

        var payment = new RecordPromotionPaymentRequest(Guid.NewGuid(), Start, 30, "transfer", "TX-1");
        var partial = GetOk(await admin.RecordPayment(booking.Id, payment, Ct));
        Assert.Equal("Part-paid", partial.PaymentStatus);
        Assert.Equal(70, partial.BalanceDue);
        Assert.Equal(30, GetOk(await admin.RecordPayment(booking.Id, payment, Ct)).AmountReceived);
        Assert.Single(await db.PromotionPayments.ToListAsync());
        Assert.IsType<ConflictObjectResult>((await admin.RecordPayment(booking.Id,
            payment with { Id = Guid.NewGuid(), Reference = "tx-1" }, Ct)).Result);
        Assert.Null((await residents.Active(Ct)).Home);
        Assert.IsType<BadRequestObjectResult>((await admin.RecordPayment(booking.Id,
            new(Guid.NewGuid(), Start, 71, "cash", null), Ct)).Result);

        var full = GetOk(await admin.RecordPayment(booking.Id, new(Guid.NewGuid(), Start, 70, "cash", null), Ct));
        Assert.Equal("Active", full.Status);
        Assert.Equal(0, full.BalanceDue);
        Assert.Equal("Example shop", (await residents.Active(Ct)).Home?.Name);
        Assert.Equal(1, (await residents.Active(Ct)).FeaturedContactId);
        Assert.IsType<ConflictObjectResult>((await admin.Cancel(booking.Id, Ct)).Result);

        await admin.Pause(booking.Id, new(true), Ct);
        Assert.Equal(new PublicPromotionsDto(null, null), await residents.Active(Ct));
        await admin.Pause(booking.Id, new(false), Ct);
        clock.Now = new DateTimeOffset(2027, 1, 1, 18, 59, 59, TimeSpan.Zero);
        Assert.NotNull((await residents.Active(Ct)).Home);
        clock.Now = clock.Now.AddSeconds(1);
        Assert.Equal(new PublicPromotionsDto(null, null), await residents.Active(Ct));
    }

    [Fact]
    public void Sql_server_migration_is_additive_and_Admin_role_is_required()
    {
        using var db = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseSqlServer("Server=localhost;Database=ToolingOnly;Integrated Security=true").Options);
        Assert.False(db.Database.HasPendingModelChanges());
        var sql = db.GetService<IMigrator>().GenerateScript("20261210221500_AddContactCategories");
        Assert.Contains("CREATE TABLE [Promotions]", sql);
        Assert.Contains("PRIMARY KEY ([Placement], [Day])", sql);
        Assert.DoesNotContain("ALTER TABLE [Contacts]", sql);
        Assert.Equal("Admin", Assert.Single(typeof(AdminPromotionsController)
            .GetCustomAttributes(typeof(AuthorizeAttribute), false).Cast<AuthorizeAttribute>()).Roles);
    }

    private static PromotionDto GetOk(ActionResult<PromotionDto> result) =>
        Assert.IsType<PromotionDto>(Assert.IsType<OkObjectResult>(result.Result).Value);

    private static async Task<PromotionDto> Book(AdminPromotionsController controller, PromotionPackage package, int contact)
    {
        var result = await controller.Create(new(contact, package, Start, Start, 100), Ct);
        var created = Assert.IsType<ObjectResult>(result.Result);
        Assert.Equal(201, created.StatusCode);
        return Assert.IsType<PromotionDto>(created.Value);
    }

    private static async Task<ApplicationDbContext> CreateDatabase(SqliteConnection connection)
    {
        var db = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        db.Contacts.AddRange(
            new Contact { Id = 1, Category = "BusinessContacts", Name = "Example shop" },
            new Contact { Id = 2, Category = "BusinessContacts", Name = "Another shop" },
            new Contact { Id = 3, Category = "Emergency", Name = "Emergency operator" });
        await db.SaveChangesAsync();
        return db;
    }
}
