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

    [Theory]
    [InlineData(18, 00, 18, 15)]
    [InlineData(18, 55, 19, 00)]
    [InlineData(19, 00, 19, 15)]
    public async Task Home_cache_expires_at_midnight_in_Pakistan_or_after_15_minutes(
        int hour, int minute, int expiryHour, int expiryMinute)
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var clock = new TestClock { Now = new(2027, 1, 1, hour, minute, 0, TimeSpan.Zero) };

        var placement = await new PromotionsController(db, clock).ActiveV11(Ct);

        Assert.Equal(new DateTimeOffset(2027, 1, 1, expiryHour, expiryMinute, 0, TimeSpan.Zero),
            placement.HomeSponsorsExpiresAtUtc);
    }

    [Fact]
    public void Sponsor_migration_is_additive()
    {
        using var db = new ApplicationDbContext(
            new DbContextOptionsBuilder<ApplicationDbContext>()
                .UseSqlServer("Server=localhost;Database=ModelOnly;Integrated Security=true")
                .Options);
        Assert.False(db.Database.HasPendingModelChanges());
        var sql = db.GetService<IMigrator>().GenerateScript(
            "20261215213000_AddNoDefaultBlockWaterReminder", "20261219050000_AddHomeSponsorCreative");
        Assert.Contains("ALTER TABLE [Promotions] ADD [HomeImage]", sql);
        Assert.Contains("ALTER TABLE [Promotions] ADD [ShowVisitingCard]", sql);
        Assert.DoesNotContain("DROP", sql);
    }

    [Fact]
    public async Task Home_design_is_separate_from_payment_and_only_visible_for_active_home()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var clock = new TestClock();
        var admin = new AdminPromotionsController(db, clock);
        var publicFeed = new PromotionsController(db, clock);
        var card = Convert.FromBase64String(
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jqGQAAAAASUVORK5CYII=");
        var home = await Book(admin, PromotionPackage.Both, 1);
        var featured = await Book(admin, PromotionPackage.Featured, 2);

        Assert.IsType<BadRequestObjectResult>(await admin.SetHomeCreative(home.Id, new(true, null), Ct));
        Assert.IsType<BadRequestObjectResult>(await admin.SetHomeCreative(home.Id, new(false, [1, 2, 3]), Ct));
        Assert.IsType<BadRequestObjectResult>(await admin.SetHomeCreative(featured.Id, new(false, card), Ct));
        Assert.IsType<NoContentResult>(await admin.SetHomeCreative(home.Id, new(false, card), Ct));
        Assert.Empty((await publicFeed.ActiveV11(Ct, includeCreative: true)).HomeSponsors);
        Assert.False((await admin.GetHomeCreative(home.Id, Ct)).Value!.ShowVisitingCard);

        await admin.RecordPayment(home.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        Assert.Null(Assert.Single((await publicFeed.ActiveV11(Ct)).HomeSponsors).HomeImage);
        var logo = Assert.Single((await publicFeed.ActiveV11(Ct, includeCreative: true)).HomeSponsors);
        Assert.False(logo.ShowVisitingCard);
        Assert.Equal(card, logo.HomeImage);

        Assert.IsType<NoContentResult>(await admin.SetHomeCreative(home.Id, new(true, card), Ct));
        var visible = Assert.Single((await publicFeed.ActiveV11(Ct, includeCreative: true)).HomeSponsors);
        Assert.True(visible.ShowVisitingCard);
        Assert.Equal(card, visible.HomeImage);
        Assert.IsType<NoContentResult>(await admin.SetHomeCreative(home.Id, new(false, null), Ct));
        Assert.Null(Assert.Single((await publicFeed.ActiveV11(Ct, includeCreative: true)).HomeSponsors).HomeImage);
        Assert.Single(await db.PromotionPayments.ToListAsync());
    }

    [Fact]
    public async Task Featured_capacity_is_per_category_and_exclusive_Home_uses_all_lanes()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var admin = new AdminPromotionsController(db, new TestClock());

        var both = await Book(admin, PromotionPackage.Both, 1);
        await Book(admin, PromotionPackage.Featured, 2);
        await Book(admin, PromotionPackage.Featured, 4);
        await Book(admin, PromotionPackage.Featured, 6); // Plumbers is independent.
        Assert.IsType<ConflictObjectResult>((await admin.Create(
            new(5, PromotionPackage.Featured, Start, Start, 50), Ct)).Result);
        Assert.IsType<ConflictObjectResult>((await admin.Create(
            new(5, PromotionPackage.Both, Start, Start, 50, SharedHome: true), Ct)).Result);

        var cancelled = GetOk(await admin.Cancel(both.Id, Ct));
        Assert.Equal(0, cancelled.BalanceDue);
        Assert.Equal("Void", cancelled.PaymentStatus);
        await Book(admin, PromotionPackage.Featured, 5);
        var home = await Book(admin, PromotionPackage.Home, 5, shared: true);
        await Book(admin, PromotionPackage.Home, 4, shared: true);
        await Book(admin, PromotionPackage.Home, 1, shared: true);
        Assert.IsType<ConflictObjectResult>((await admin.Create(
            new(6, PromotionPackage.Home, Start, Start, 50, SharedHome: true), Ct)).Result);
        Assert.IsType<ConflictObjectResult>((await admin.Create(
            new(6, PromotionPackage.Home, Start, Start, 50), Ct)).Result);
        Assert.IsType<BadRequestObjectResult>((await admin.Create(
            new(3, PromotionPackage.Home, Start, Start, 50), Ct)).Result);
        Assert.IsType<BadRequestObjectResult>(await admin.SetCategory("Emergency", new(true), Ct));

        await admin.RecordPayment(home.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        var active = await new PromotionsController(db, new TestClock()).ActiveV11(Ct);
        var sponsor = Assert.Single(active.HomeSponsors);
        Assert.Equal(5, sponsor.ContactId);
        Assert.Equal("Business Contacts", sponsor.CategoryName);
        Assert.Equal("+923001234567", sponsor.WhatsAppNumber);
        await admin.SetCategory("BusinessContacts", new(false), Ct);
        Assert.Empty((await new PromotionsController(db, new TestClock()).ActiveV11(Ct)).HomeSponsors);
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
    public async Task Editing_an_unpaid_booking_keeps_unchanged_slots_and_releases_moved_dates()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var admin = new AdminPromotionsController(db, new TestClock());
        var initial = await Book(admin, PromotionPackage.Home, 1);
        var next = Start.AddDays(1);
        var other = await admin.Create(new(2, PromotionPackage.Home, next, next, 100), Ct);
        Assert.Equal(201, Assert.IsType<ObjectResult>(other.Result).StatusCode);
        var conflict = await admin.Edit(initial.Id, new(1, PromotionPackage.Both, Start, next, 200), Ct);
        Assert.IsType<ConflictObjectResult>(conflict.Result);
        Assert.Equal(3, await db.PromotionSlots.CountAsync(s => s.PromotionId == initial.Id));
        Assert.Equal(100, (await db.Promotions.FindAsync(initial.Id))!.AmountBilled);

        var same = GetOk(await admin.Edit(initial.Id, new(1, PromotionPackage.Home, Start, Start, 125), Ct));
        Assert.Equal(125, same.BalanceDue);
        var later = Start.AddDays(2);
        var changed = GetOk(await admin.Edit(initial.Id, new(4, PromotionPackage.Both, later, later, 150, true), Ct));
        Assert.Equal(initial.Id, changed.Id);
        Assert.Equal(4, changed.ContactId);
        Assert.Equal(later, changed.StartsOn);
        Assert.True(changed.SharedHome);
        var moved = await db.PromotionSlots.Where(s => s.PromotionId == initial.Id).ToListAsync();
        Assert.Equal(2, moved.Count);
        Assert.All(moved, s => Assert.Equal(later, s.Day));
        await Book(admin, PromotionPackage.Home, 1); // Original date is available again.
    }

    [Theory]
    [InlineData(40)]
    [InlineData(100)]
    public async Task Cancelling_a_partly_or_fully_paid_booking_preserves_the_payment_and_frees_both_slots(int amount)
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var clock = new TestClock();
        var admin = new AdminPromotionsController(db, clock);
        var booking = await Book(admin, PromotionPackage.Both, 1);
        var payment = new RecordPromotionPaymentRequest(Guid.NewGuid(), Start, amount, "transfer", "TX-CANCEL");
        await admin.RecordPayment(booking.Id, payment, Ct);
        Assert.IsType<ConflictObjectResult>((await admin.Edit(booking.Id,
            new(1, PromotionPackage.Both, Start, Start, 120), Ct)).Result);
        Assert.IsType<ConflictObjectResult>((await admin.Cancel(booking.Id, Ct)).Result);

        var cancelled = GetOk(await admin.Cancel(booking.Id, Ct, paymentAcknowledged: true));
        Assert.Equal("Cancelled", cancelled.Status);
        Assert.Equal("Payment recorded", cancelled.PaymentStatus);
        Assert.Equal(amount, cancelled.AmountReceived);
        Assert.Equal(0, cancelled.BalanceDue);
        Assert.Equal("TX-CANCEL", Assert.Single(cancelled.Payments).Reference);
        Assert.Equal(payment.Id, Assert.Single(await db.PromotionPayments.ToListAsync()).Id);
        Assert.Empty(await db.PromotionSlots.Where(s => s.PromotionId == booking.Id).ToListAsync());
        Assert.Empty((await new PromotionsController(db, clock).ActiveV11(Ct)).HomeSponsors);
        Assert.IsType<ConflictObjectResult>((await admin.RecordPayment(booking.Id,
            new(Guid.NewGuid(), Start, 1, "cash", null), Ct)).Result);
        await Book(admin, PromotionPackage.Both, 1);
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
        Assert.Contains("ADD [WhatsAppNumber]", sql);
        Assert.Contains("[Day], [Lane]", sql);
        Assert.Equal("Admin", Assert.Single(typeof(AdminPromotionsController)
            .GetCustomAttributes(typeof(AuthorizeAttribute), false).Cast<AuthorizeAttribute>()).Roles);
    }

    [Fact]
    public async Task Home_sponsor_reporting_counts_active_bookings_only_in_Pakistan_date_ranges()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var clock = new TestClock();
        var admin = new AdminPromotionsController(db, clock);
        var events = new HomeSponsorEventsController(db, clock);
        var stats = new AdminHomeSponsorStatsController(db, clock);
        var feed = new PromotionsController(db, clock);
        var home = await Book(admin, PromotionPackage.Both, 5, shared: true);
        var featured = await Book(admin, PromotionPackage.Featured, 2);
        var different = await Book(admin, PromotionPackage.Home, 4, shared: true);

        Assert.IsType<BadRequestResult>(await events.Record(home.Id, new("open"), Ct));
        Assert.IsType<NotFoundResult>(await events.Record(home.Id, new("impression"), Ct));
        Assert.Equal(new HomeSponsorStatsDto(0, 0, 0), (await stats.Get(home.Id, Start, Start, Ct)).Value);
        await admin.RecordPayment(home.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        await admin.RecordPayment(featured.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        Assert.IsType<NotFoundResult>(await events.Record(featured.Id, new("impression"), Ct));
        Assert.Null(Assert.Single((await feed.ActiveV11(Ct)).HomeSponsors).BookingId);
        Assert.Equal(home.Id, Assert.Single((await feed.ActiveV11(Ct, true)).HomeSponsors).BookingId);
        Assert.IsType<BadRequestResult>(await events.Record(home.Id, new("call"), Ct));
        Assert.IsType<NoContentResult>(await events.Record(home.Id, new("impression"), Ct));
        Assert.IsType<NoContentResult>(await events.Record(home.Id, new("impression"), Ct));
        Assert.IsType<NoContentResult>(await events.Record(home.Id, new("whatsapp"), Ct));
        Assert.Equal(new HomeSponsorStatsDto(2, 0, 1), (await stats.Get(home.Id, Start, Start, Ct)).Value);
        Assert.Equal(new HomeSponsorStatsDto(0, 0, 0), (await stats.Get(different.Id, Start, Start, Ct)).Value);
        Assert.IsType<NotFoundResult>((await stats.Get(featured.Id, Start, Start, Ct)).Result);

        clock.Now = new DateTimeOffset(2027, 1, 1, 19, 0, 0, TimeSpan.Zero); // Midnight PKT
        Assert.IsType<NotFoundResult>(await events.Record(home.Id, new("impression"), Ct));
        Assert.Equal(new HomeSponsorStatsDto(0, 0, 0),
            (await stats.Get(home.Id, Start.AddDays(1), Start.AddDays(1), Ct)).Value);
        Assert.Equal(new HomeSponsorStatsDto(2, 0, 1), (await stats.Get(home.Id, Start, Start, Ct)).Value);
        Assert.IsType<BadRequestObjectResult>((await stats.Get(home.Id, Start, Start.AddDays(2), Ct)).Result);
        Assert.Equal(Start, (await db.HomeSponsorDays.SingleAsync()).Day);
    }

    [Fact]
    public void Sponsor_reporting_migration_is_additive_and_read_access_is_admin_only()
    {
        using var db = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseSqlServer("Server=localhost;Database=ToolingOnly;Integrated Security=true").Options);
        Assert.False(db.Database.HasPendingModelChanges());
        var sql = db.GetService<IMigrator>().GenerateScript(
            "20261219050000_AddHomeSponsorCreative", "20261219140000_AddHomeSponsorReporting");
        Assert.Contains("CREATE TABLE [HomeSponsorDays]", sql);
        Assert.DoesNotContain("DROP", sql);
        Assert.Equal("Admin", Assert.Single(typeof(AdminHomeSponsorStatsController)
            .GetCustomAttributes(typeof(AuthorizeAttribute), false).Cast<AuthorizeAttribute>()).Roles);
    }

    private static PromotionDto GetOk(ActionResult<PromotionDto> result) =>
        Assert.IsType<PromotionDto>(Assert.IsType<OkObjectResult>(result.Result).Value);

    private static async Task<PromotionDto> Book(AdminPromotionsController controller, PromotionPackage package, int contact, bool shared = false)
    {
        var result = await controller.Create(new(contact, package, Start, Start, 100, shared), Ct);
        var created = Assert.IsType<ObjectResult>(result.Result);
        Assert.Equal(201, created.StatusCode);
        return Assert.IsType<PromotionDto>(created.Value);
    }

    private static async Task<ApplicationDbContext> CreateDatabase(SqliteConnection connection)
    {
        var db = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        db.ContactCategories.AddRange(
            new ContactCategory { Code = "BusinessContacts", Name = "Business Contacts", NormalizedName = "BUSINESS CONTACTS", AllowPromotions = true },
            new ContactCategory { Code = "Plumbers", Name = "Plumbers", NormalizedName = "PLUMBERS", AllowPromotions = true },
            new ContactCategory { Code = "Emergency", Name = "Emergency", NormalizedName = "EMERGENCY" });
        db.Contacts.AddRange(
            new Contact { Id = 1, Category = "BusinessContacts", Name = "Example shop" },
            new Contact { Id = 2, Category = "BusinessContacts", Name = "Another shop" },
            new Contact { Id = 3, Category = "Emergency", Name = "Emergency operator" },
            new Contact { Id = 4, Category = "BusinessContacts", Name = "Another listing" },
            new Contact { Id = 5, Category = "BusinessContacts", Name = "WhatsApp Shop", WhatsAppNumber = "+923001234567" },
            new Contact { Id = 6, Category = "Plumbers", Name = "A plumber" });
        await db.SaveChangesAsync();
        return db;
    }
}
