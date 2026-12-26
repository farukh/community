using Community.Api.Controllers;
using Community.Api.Data;
using Community.Api.DTOs;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;
using System.Net;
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

    [Fact]
    public async Task Campaign_drafts_are_private_revocable_expiring_and_pay_gate_is_preserved()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var clock = new TestClock();
        var drafts = new AdminPromotionDraftsController(db, clock);
        var preview = new PromotionPreviewController(db, clock);
        var admin = new AdminPromotionsController(db, clock);
        var feed = new PromotionsController(db, clock);
        var stage = Environment.GetEnvironmentVariable("NH_CAMPAIGN_STAGING_TEST") == "1";
        var request = new PreviewDraftRequest(5, false, null, "New Year: 20% off");
        if (!stage)
        {
            Assert.IsType<NotFoundResult>((await drafts.Create(request, Ct)).Result);
            Assert.IsType<NotFoundResult>((await preview.Read(new("not-a-code"), Ct)).Result);
            Assert.IsType<NotFoundResult>((await drafts.List(Ct)).Result);
            return;
        }
        Assert.Equal("Admin", Assert.Single(typeof(AdminPromotionDraftsController)
            .GetCustomAttributes(typeof(AuthorizeAttribute), false).Cast<AuthorizeAttribute>()).Roles);
        Assert.IsType<BadRequestObjectResult>((await drafts.Create(request with { ContactId = 3 }, Ct)).Result);
        var draft = Assert.IsType<PreviewDraftDto>(Assert.IsType<OkObjectResult>((await drafts.Create(request, Ct)).Result).Value);
        Assert.Empty(await db.Promotions.ToListAsync());
        Assert.Empty(await db.PromotionSlots.ToListAsync());
        Assert.Empty((await feed.ActiveV11(Ct, true)).HomeSponsors);
        Assert.IsType<NotFoundResult>((await preview.Read(new("not-a-code"), Ct)).Result);
        async Task<PreviewLinkDto> Share() =>
            Assert.IsType<PreviewLinkDto>(Assert.IsType<OkObjectResult>((await drafts.Share(draft.Id, Ct)).Result).Value);
        async Task<PrivatePreviewDto> Read(string code) =>
            Assert.IsType<PrivatePreviewDto>(Assert.IsType<OkObjectResult>((await preview.Read(new(code), Ct)).Result).Value);

        var first = await Share();
        Assert.Equal(43, first.Token.Length);
        Assert.NotEqual(first.Token, (await db.PromotionPreviewDrafts.SingleAsync()).TokenHash);
        var view = await Read(first.Token);
        Assert.Null(view.Business.BookingId);
        Assert.Equal(request.CampaignOffer, view.Business.CampaignOffer);
        Assert.Empty(await db.HomeSponsorDays.ToListAsync());
        Assert.Empty(await db.PromotionPayments.ToListAsync());
        var rotated = await Share();
        Assert.NotEqual(first.Token, rotated.Token);
        Assert.IsType<NotFoundResult>((await preview.Read(new(first.Token), Ct)).Result);
        Assert.IsType<NoContentResult>(await drafts.Revoke(draft.Id, Ct));
        Assert.IsType<NotFoundResult>((await preview.Read(new(rotated.Token), Ct)).Result);
        var expiring = await Share();
        clock.Now = clock.Now.AddHours(24);
        Assert.IsType<NotFoundResult>((await preview.Read(new(expiring.Token), Ct)).Result);
        clock.Now = clock.Now.AddHours(-24);
        var editLink = await Share();
        Assert.IsType<OkObjectResult>((await drafts.Edit(draft.Id, request with { CampaignOffer = "New Year: 25% off" }, Ct)).Result);
        Assert.IsType<NotFoundResult>((await preview.Read(new(editLink.Token), Ct)).Result);
        var liveLink = await Share();

        var other = await Book(admin, PromotionPackage.Home, 1);
        var bookingRequest = new CreatePromotionRequest(5, PromotionPackage.Home, Start, Start, 100, true, draft.Id);
        Assert.IsType<ConflictObjectResult>((await admin.Create(bookingRequest, Ct)).Result);
        Assert.NotNull(await Read(liveLink.Token)); // conflict did not consume draft
        await admin.Cancel(other.Id, Ct);
        Assert.IsType<BadRequestObjectResult>((await admin.Create(bookingRequest with { Package = PromotionPackage.Featured }, Ct)).Result);
        var booked = Assert.IsType<PromotionDto>(Assert.IsType<ObjectResult>((await admin.Create(bookingRequest, Ct)).Result).Value);
        Assert.IsType<ConflictObjectResult>((await admin.Create(bookingRequest, Ct)).Result);
        Assert.IsType<NotFoundResult>((await preview.Read(new(liveLink.Token), Ct)).Result);
        Assert.Empty((await feed.ActiveV11(Ct, true)).HomeSponsors);
        await admin.RecordPayment(booked.Id, new(Guid.NewGuid(), Start, 40, "cash", null), Ct);
        Assert.Empty((await feed.ActiveV11(Ct, true)).HomeSponsors);
        await admin.RecordPayment(booked.Id, new(Guid.NewGuid(), Start, 60, "cash", null), Ct);
        var active = Assert.Single((await feed.ActiveV11(Ct, true)).HomeSponsors);
        Assert.Equal("New Year: 25% off", active.CampaignOffer);
        Assert.Equal(Start, active.OfferStartsOn);
        Assert.Equal(Start, active.OfferEndsOn);
        Assert.Equal(booked.Id, active.BookingId);
        Assert.Empty(await db.HomeSponsorDays.ToListAsync());
        await admin.SetCategory("BusinessContacts", new(false), Ct);
        Assert.Empty((await feed.ActiveV11(Ct, true)).HomeSponsors);
    }

    [Fact]
    public async Task Campaign_drafts_are_private_trial_is_bounded_and_paid_lanes_win()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var clock = new TestClock();
        var drafts = new AdminPromotionDraftsController(db, clock);
        var trials = new AdminPromotionTrialsController(db, clock);
        var admin = new AdminPromotionsController(db, clock);
        var feed = new PromotionsController(db, clock);
        var stage = Environment.GetEnvironmentVariable("NH_CAMPAIGN_STAGING_TEST") == "1";
        var request = new PreviewDraftRequest(5, false, null, "Sample offer");
        if (!stage)
        {
            Assert.IsType<NotFoundResult>((await trials.Start(Guid.NewGuid(), new(), Ct)).Result);
            Assert.IsType<NotFoundResult>((await trials.Stop(Guid.NewGuid(), Ct)).Result);
            Assert.IsType<NotFoundResult>((await trials.Status(Ct)).Result);
            Assert.Empty((await feed.ActiveV11(Ct, true, true)).HomeSponsors);
            return;
        }
        Assert.Equal("Admin", Assert.Single(typeof(AdminPromotionTrialsController)
            .GetCustomAttributes(typeof(AuthorizeAttribute), false).Cast<AuthorizeAttribute>()).Roles);

        var draft = Assert.IsType<PreviewDraftDto>(Assert.IsType<OkObjectResult>(
            (await drafts.Create(request, Ct)).Result).Value);
        var otherDraft = Assert.IsType<PreviewDraftDto>(Assert.IsType<OkObjectResult>(
            (await drafts.Create(request with { ContactId = 6 }, Ct)).Result).Value);
        var link = Assert.IsType<PreviewLinkDto>(Assert.IsType<OkObjectResult>(
            (await drafts.Share(draft.Id, Ct)).Result).Value);

        async Task<PromotionTrialDto> Status() => Assert.IsType<PromotionTrialDto>(
            Assert.IsType<OkObjectResult>((await trials.Status(Ct)).Result).Value);
        async Task<PromotionTrialDto> StartTrial() => Assert.IsType<PromotionTrialDto>(
            Assert.IsType<OkObjectResult>((await trials.Start(draft.Id, new(), Ct)).Result).Value);

        Assert.Equal("Idle", (await Status()).State);
        Assert.IsType<BadRequestObjectResult>((await trials.Start(draft.Id, new(61), Ct)).Result);
        await using var racing = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseSqlite(connection).Options);
        await racing.PromotionTrials.SingleAsync(); // simulate stale concurrent reader
        var started = await StartTrial();
        Assert.IsType<ConflictObjectResult>((await new AdminPromotionTrialsController(racing, clock)
            .Start(otherDraft.Id, new(), Ct)).Result);
        Assert.Equal("Active", started.State);
        Assert.Equal(clock.Now.AddMinutes(30), started.EndsAtUtc);
        Assert.IsType<ConflictObjectResult>((await trials.Start(otherDraft.Id, new(), Ct)).Result);
        Assert.Empty((await feed.ActiveV11(Ct, true)).HomeSponsors); // old builds
        Assert.Null((await feed.Active(Ct)).Home);
        Assert.Empty((await feed.ActiveV11(Ct, false, true)).HomeSponsors);
        var trial = Assert.Single((await feed.ActiveV11(Ct, true, true)).HomeSponsors);
        Assert.Equal(started.EndsAtUtc, trial.TrialEndsAtUtc);
        Assert.Null(trial.BookingId);
        Assert.Empty(await db.Promotions.ToListAsync());
        Assert.Empty(await db.PromotionSlots.ToListAsync());
        Assert.Empty(await db.PromotionPayments.ToListAsync());
        Assert.Empty(await db.HomeSponsorDays.ToListAsync());
        Assert.IsType<OkObjectResult>((await new PromotionPreviewController(db, clock).Read(new(link.Token), Ct)).Result);
        await drafts.Share(draft.Id, Ct); // preview rotation doesn't change the design or trial
        Assert.Single((await feed.ActiveV11(Ct, true, true)).HomeSponsors);

        clock.Now = clock.Now.AddMinutes(30);
        Assert.Equal("Expired", (await Status()).State);
        Assert.Empty((await feed.ActiveV11(Ct, true, true)).HomeSponsors);
        await StartTrial();
        Assert.IsType<NotFoundResult>((await trials.Stop(otherDraft.Id, Ct)).Result);
        Assert.IsType<OkObjectResult>((await trials.Stop(draft.Id, Ct)).Result);
        Assert.Equal("Stopped", (await Status()).State);
        Assert.Empty((await feed.ActiveV11(Ct, true, true)).HomeSponsors);

        // An unpaid exclusive booking reserves real inventory, but trial is a display only.
        // Payment activates all three paid lanes and immediately wins on the next feed response.
        var exclusive = await Book(admin, PromotionPackage.Home, 1);
        await StartTrial();
        Assert.Single((await feed.ActiveV11(Ct, true, true)).HomeSponsors);
        await admin.RecordPayment(exclusive.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        var onlyPaid = Assert.Single((await feed.ActiveV11(Ct, true, true)).HomeSponsors);
        Assert.Equal(exclusive.Id, onlyPaid.BookingId);
        Assert.Null(onlyPaid.TrialEndsAtUtc);
        Assert.Equal("Suppressed", (await Status()).State);
        await trials.Stop(draft.Id, Ct);
        Assert.IsType<ConflictObjectResult>((await trials.Start(draft.Id, new(), Ct)).Result);
        await admin.Cancel(exclusive.Id, Ct, true);

        // Two paid shared lanes leave one trial lane; paying a third booking suppresses it.
        var paidA = await Book(admin, PromotionPackage.Home, 1, true);
        var paidB = await Book(admin, PromotionPackage.Home, 2, true);
        var unpaidC = await Book(admin, PromotionPackage.Home, 4, true);
        await admin.RecordPayment(paidA.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        await admin.RecordPayment(paidB.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        await StartTrial();
        Assert.Equal(3, (await feed.ActiveV11(Ct, true, true)).HomeSponsors.Count);
        await admin.RecordPayment(unpaidC.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        var paid = (await feed.ActiveV11(Ct, true, true)).HomeSponsors;
        Assert.Equal(3, paid.Count);
        Assert.All(paid, x => { Assert.NotNull(x.BookingId); Assert.Null(x.TrialEndsAtUtc); });
        Assert.Equal("Suppressed", (await Status()).State);
        await admin.Cancel(unpaidC.Id, Ct, true);
        Assert.Equal("Active", (await Status()).State);
        Assert.IsType<OkObjectResult>((await drafts.Edit(draft.Id, request with { CampaignOffer = "Edited design" }, Ct)).Result);
        Assert.Equal("Withdrawn", (await Status()).State);
        Assert.Equal(2, (await feed.ActiveV11(Ct, true, true)).HomeSponsors.Count);
        Assert.Empty(await db.HomeSponsorDays.ToListAsync());

        // A successful conversion withdraws the public trial, preserves real payment gate.
        await StartTrial();
        var booked = Assert.IsType<PromotionDto>(Assert.IsType<ObjectResult>((await admin.Create(
            new(5, PromotionPackage.Home, Start, Start, 100, true, draft.Id), Ct)).Result).Value);
        Assert.Equal("Withdrawn", (await Status()).State);
        Assert.Equal(2, (await feed.ActiveV11(Ct, true, true)).HomeSponsors.Count);
        Assert.Equal(0m, booked.AmountReceived);
        Assert.Empty(await db.HomeSponsorDays.ToListAsync());
    }

    [Fact]
    public async Task Trial_admin_routes_require_authentication()
    {
        var builder = WebApplication.CreateBuilder();
        builder.WebHost.UseTestServer();
        builder.Services.AddControllers().AddApplicationPart(typeof(AdminPromotionTrialsController).Assembly);
        builder.Services.AddAuthentication("Bearer").AddJwtBearer();
        builder.Services.AddAuthorization();
        await using var app = builder.Build();
        app.UseAuthentication();
        app.UseAuthorization();
        app.MapControllers();
        await app.StartAsync();
        using var client = app.GetTestClient();
        var id = Guid.NewGuid();
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync("/api/admin/promotion-trials")).StatusCode);
        using var body = new StringContent("{\"minutes\":30}", System.Text.Encoding.UTF8, "application/json");
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PostAsync($"/api/admin/promotion-trials/{id}/start", body)).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PostAsync($"/api/admin/promotion-trials/{id}/stop", null)).StatusCode);
    }

    [Fact]
    public async Task Campaign_drafts_are_private_LocalDeals_is_independently_paid_and_scheduled()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = await CreateDatabase(connection);
        var clock = new TestClock();
        var drafts = new AdminPromotionDraftsController(db, clock);
        var admin = new AdminPromotionsController(db, clock);
        var feed = new PromotionsController(db, clock);
        var stage = Environment.GetEnvironmentVariable("NH_CAMPAIGN_STAGING_TEST") == "1";
        if (!stage)
        {
            Assert.IsType<NotFoundResult>((await admin.Create(
                new(5, PromotionPackage.Deal, Start, Start, 100), Ct)).Result);
            Assert.IsType<NotFoundResult>((await admin.GetDealCreative(1, Ct)).Result);
            Assert.Null((await feed.ActiveV11(Ct, true, true, true)).LocalDeals);
            return;
        }
        async Task<PreviewDraftDto> Draft(int contact, string? offer) =>
            Assert.IsType<PreviewDraftDto>(Assert.IsType<OkObjectResult>((await drafts.Create(
                new(contact, false, null, offer), Ct)).Result).Value);
        async Task<ActivePromotionsDto> Active() => await feed.ActiveV11(Ct, true, true, true);
        async Task<PromotionDto> Deal(PreviewDraftDto draft, DateOnly starts, DateOnly ends) =>
            Assert.IsType<PromotionDto>(Assert.IsType<ObjectResult>((await admin.Create(
                new(draft.ContactId, PromotionPackage.Deal, starts, ends, 50, false, draft.Id), Ct)).Result).Value);

        var noOffer = await Draft(5, null);
        Assert.IsType<BadRequestObjectResult>((await admin.Create(
            new(5, PromotionPackage.Deal, Start, Start, 50, false, noOffer.Id), Ct)).Result);
        Assert.IsType<BadRequestObjectResult>((await admin.Create(
            new(5, PromotionPackage.Deal, Start, Start, 50), Ct)).Result);
        var homeDraft = await Draft(5, "Home banner 20%");
        var homeBooking = Assert.IsType<PromotionDto>(Assert.IsType<ObjectResult>((await admin.Create(
            new(5, PromotionPackage.Home, Start, Start, 100, false, homeDraft.Id), Ct)).Result).Value);
        await admin.RecordPayment(homeBooking.Id, new(Guid.NewGuid(), Start, 100, "cash", null), Ct);
        var onlyHome = await Active();
        Assert.Equal("Home banner 20%", Assert.Single(onlyHome.HomeSponsors).CampaignOffer);
        Assert.Empty(onlyHome.LocalDeals!);

        // Independent Deal can overlap the same exclusive Home sponsor and does not consume the three Home lanes.
        var dealDraft = await Draft(5, "Deal only 10%");
        var deal = await Deal(dealDraft, Start, Start);
        Assert.Equal("Deal", deal.Package);
        Assert.Equal(50m, deal.AmountBilled);
        Assert.Equal(3, await db.PromotionSlots.CountAsync(x => x.Placement == "home"));
        Assert.Single(await db.PromotionSlots.Where(x => x.PromotionId == deal.Id).ToListAsync());
        Assert.Empty((await Active()).LocalDeals!);
        await admin.RecordPayment(deal.Id, new(Guid.NewGuid(), Start, 20, "cash", null), Ct);
        Assert.Empty((await Active()).LocalDeals!);
        await admin.RecordPayment(deal.Id, new(Guid.NewGuid(), Start, 30, "cash", null), Ct);
        var active = await Active();
        Assert.Equal(homeBooking.Id, Assert.Single(active.HomeSponsors).BookingId);
        var listed = Assert.Single(active.LocalDeals!);
        Assert.Equal("Deal only 10%", listed.CampaignOffer);
        Assert.Equal(Start, listed.OfferStartsOn);
        Assert.Equal(Start, listed.OfferEndsOn);
        Assert.Null(listed.BookingId); // no paid Home event reporting for deals
        Assert.Null(listed.TrialEndsAtUtc);
        Assert.Null((await feed.ActiveV11(Ct, true)).LocalDeals); // legacy stage client not opted in

        var duplicate = await Draft(5, "Duplicate");
        Assert.IsType<ConflictObjectResult>((await admin.Create(
            new(5, PromotionPackage.Deal, Start, Start, 50, false, duplicate.Id), Ct)).Result);
        var another = await Deal(await Draft(6, "Different business"), Start.AddDays(1), Start.AddDays(1));
        await admin.RecordPayment(another.Id, new(Guid.NewGuid(), Start, 50, "cash", null), Ct);
        Assert.Single((await Active()).LocalDeals!); // future paid deal not yet visible
        Assert.IsType<BadRequestObjectResult>(await admin.SetDealCreative(deal.Id, new(false, null, ""), Ct));
        Assert.IsType<NoContentResult>(await admin.SetDealCreative(deal.Id, new(false, null, "Updated Deal"), Ct));
        Assert.Equal("Updated Deal", Assert.Single((await Active()).LocalDeals!).CampaignOffer);
        Assert.IsType<NotFoundResult>((await new AdminHomeSponsorStatsController(db, clock)
            .Get(deal.Id, Start, Start, Ct)).Result);
        Assert.IsType<NotFoundResult>(await new HomeSponsorEventsController(db, clock)
            .Record(deal.Id, new("impression"), Ct));
        await admin.Pause(deal.Id, new(true), Ct);
        Assert.Empty((await Active()).LocalDeals!);
        Assert.Single((await Active()).HomeSponsors);
        await admin.Pause(deal.Id, new(false), Ct);
        Assert.Single((await Active()).LocalDeals!);
        await admin.Cancel(deal.Id, Ct, true);
        Assert.Empty((await Active()).LocalDeals!);
        Assert.Single((await Active()).HomeSponsors);
        Assert.Equal(50m, (await db.Promotions.SingleAsync(x => x.Id == deal.Id)).AmountReceived);
        clock.Now = clock.Now.AddDays(1);
        Assert.Empty((await Active()).HomeSponsors);
        Assert.Equal("Different business", Assert.Single((await Active()).LocalDeals!).CampaignOffer);
        clock.Now = clock.Now.AddDays(1);
        Assert.Empty((await Active()).LocalDeals!);
        Assert.Empty(await db.HomeSponsorDays.ToListAsync());
    }

    [Fact]
    public void Trial_migration_is_additive_and_singleton_is_idle()
    {
        using var db = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseSqlServer("Server=localhost;Database=ToolingOnly;Integrated Security=true").Options);
        Assert.False(db.Database.HasPendingModelChanges());
        var sql = db.GetService<IMigrator>().GenerateScript(
            "20261224160000_AddPromotionCampaignDrafts", "20261226030000_AddPromotionTrial");
        Assert.Contains("CREATE TABLE [PromotionTrials]", sql);
        Assert.Contains("INSERT INTO [PromotionTrials]", sql);
        Assert.DoesNotContain("DROP", sql);
    }

    [Fact]
    public void Campaign_draft_migration_is_additive()
    {
        using var db = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseSqlServer("Server=localhost;Database=ToolingOnly;Integrated Security=true").Options);
        Assert.False(db.Database.HasPendingModelChanges());
        var sql = db.GetService<IMigrator>().GenerateScript(
            "20261224132000_AddDailyUtilitySyncProvenance", "20261224160000_AddPromotionCampaignDrafts");
        Assert.Contains("CREATE TABLE [PromotionPreviewDrafts]", sql);
        Assert.Contains("ALTER TABLE [Promotions] ADD [CampaignOffer]", sql);
        Assert.DoesNotContain("DROP", sql);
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
