using System.Buffers.Binary;
using Community.Api.Data;
using Community.Api.DTOs;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

internal static class PromotionRules
{
    internal const string Category = "BusinessContacts";
    internal const string Home = "home";
    internal const int Capacity = 3;
    private static readonly HashSet<string> Protected = new(
        ["Emergency", "Security", "Maintenance", "Water", "Shuttle"], StringComparer.OrdinalIgnoreCase);
    internal static bool CanEnable(string code) => !Protected.Contains(code);
    internal static string FeaturedFor(string category) => "featured:" + category;
    // Local Deals are independent per-business/day inventory, not shared Home or Featured lanes.
    internal static string DealFor(int contactId) => "deal:" + contactId.ToString(System.Globalization.CultureInfo.InvariantCulture);
    private static readonly TimeSpan PakistanOffset = TimeSpan.FromHours(5);
    private static readonly TimeSpan HomeFreshness = TimeSpan.FromMinutes(15);
    internal static DateOnly Today(TimeProvider clock) => PakistanDate(clock.GetUtcNow());
    internal static DateOnly PakistanDate(DateTimeOffset now) =>
        DateOnly.FromDateTime(now.ToOffset(PakistanOffset).DateTime);
    internal static DateTimeOffset HomeExpiry(DateTimeOffset now, DateOnly today)
    {
        var nextMidnight = new DateTimeOffset(today.AddDays(1).ToDateTime(TimeOnly.MinValue), PakistanOffset);
        var freshnessLimit = now.Add(HomeFreshness);
        return (freshnessLimit < nextMidnight ? freshnessLimit : nextMidnight).ToUniversalTime();
    }
    internal static bool ValidMoney(decimal amount) =>
        amount > 0 && amount <= 9_999_999_999.99m && decimal.Round(amount, 2) == amount;
}

[ApiController]
[Route("api/promotions")]
[AllowAnonymous]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class PromotionsController(ApplicationDbContext db, TimeProvider clock) : ControllerBase
{
    [HttpGet("active")]
    public async Task<PublicPromotionsDto> Active(CancellationToken ct)
    {
        var placements = await ActiveV11(ct);
        return new(placements.HomeSponsors.FirstOrDefault(),
            placements.FeaturedContactIds.Count > 0 ? placements.FeaturedContactIds[0] : null);
    }

    [HttpGet("active-v11")]
    public async Task<ActivePromotionsDto> ActiveV11(CancellationToken ct, [FromQuery] bool includeCreative = false,
        [FromQuery] bool includeTrial = false, [FromQuery] bool includeDeals = false)
    {
        var now = clock.GetUtcNow();
        var today = PromotionRules.PakistanDate(now);
        var visible = await (
            from slot in db.PromotionSlots.AsNoTracking()
            join contact in db.Contacts.AsNoTracking()
                on slot.Promotion.ContactId equals contact.Id
            join category in db.ContactCategories.AsNoTracking()
                on contact.Category equals category.Code
            where slot.Day == today && !slot.Promotion.Paused && !slot.Promotion.Cancelled
                && slot.Promotion.AmountReceived >= slot.Promotion.AmountBilled && category.AllowPromotions
                && (slot.Promotion.Package != PromotionPackage.Deal ||
                    (CampaignFeatures.Enabled && includeCreative && includeDeals))
            orderby slot.PromotionId
            select new { slot.Placement, Category = category.Code, Business = new PublicPromotionDto(
                contact.Id, contact.Name, contact.Description, contact.PhoneNumber, contact.SecondaryNumber,
                contact.WhatsAppNumber, category.Name,
                includeCreative && (slot.Placement == PromotionRules.Home || slot.Promotion.Package == PromotionPackage.Deal) && slot.Promotion.ShowVisitingCard,
                includeCreative && (slot.Placement == PromotionRules.Home || slot.Promotion.Package == PromotionPackage.Deal) ? slot.Promotion.HomeImage : null,
                includeCreative && slot.Placement == PromotionRules.Home ? slot.PromotionId : null,
                CampaignFeatures.Enabled && includeCreative && (slot.Placement == PromotionRules.Home || slot.Promotion.Package == PromotionPackage.Deal) ? slot.Promotion.CampaignOffer : null,
                CampaignFeatures.Enabled && includeCreative && (slot.Placement == PromotionRules.Home || slot.Promotion.Package == PromotionPackage.Deal) && slot.Promotion.CampaignOffer != null ? slot.Promotion.StartsOn : null,
                CampaignFeatures.Enabled && includeCreative && (slot.Placement == PromotionRules.Home || slot.Promotion.Package == PromotionPackage.Deal) && slot.Promotion.CampaignOffer != null ? slot.Promotion.EndsOn : null) }
        ).ToListAsync(ct);
        var eligible = visible.Where(x => PromotionRules.CanEnable(x.Category)).ToList();
        var paidHome = eligible.Where(x => x.Placement == PromotionRules.Home).ToList();
        var sponsors = paidHome.Select(x => x.Business).DistinctBy(x => x.ContactId).ToList();
        // Old clients never receive a trial; only the updated, expiry-aware staging renderer opts in.
        if (CampaignFeatures.Enabled && includeCreative && includeTrial)
        {
            var trial = await PromotionTrialRules.GetVisible(db, now, paidHome.Count,
                sponsors.Select(x => x.ContactId).ToHashSet(), ct);
            if (trial is not null) sponsors.Add(trial);
        }
        return new(sponsors,
            eligible.Where(x => x.Placement == PromotionRules.FeaturedFor(x.Category))
                .Select(x => x.Business.ContactId).Distinct().ToList(),
            PromotionRules.HomeExpiry(now, today),
            CampaignFeatures.Enabled && includeCreative && includeDeals
                ? eligible.Where(x => x.Placement == PromotionRules.DealFor(x.Business.ContactId) &&
                    !string.IsNullOrWhiteSpace(x.Business.CampaignOffer))
                    .Select(x => x.Business).DistinctBy(x => x.ContactId).ToList()
                : null);
    }
}

[ApiController]
[Route("api/admin/promotions")]
[Authorize(Roles = "Admin")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class AdminPromotionsController(ApplicationDbContext db, TimeProvider clock) : ControllerBase
{
    private DateOnly Today => PromotionRules.Today(clock);

    [HttpGet]
    public async Task<ActionResult<List<PromotionDto>>> List(CancellationToken ct)
    {
        var bookings = await db.Promotions.AsNoTracking().Include(x => x.Payments)
            .OrderByDescending(x => x.StartsOn).ThenByDescending(x => x.Id).ToListAsync(ct);
        return Ok(bookings.Select(Describe).ToList());
    }

    [HttpGet("categories")]
    public async Task<List<PromotionCategoryDto>> Categories(CancellationToken ct)
    {
        var categories = await db.ContactCategories.AsNoTracking()
            .OrderBy(x => x.SortOrder).ThenBy(x => x.Name).ToListAsync(ct);
        return categories.Select(category => new PromotionCategoryDto(category.Code,
            category.Name, category.AllowPromotions && PromotionRules.CanEnable(category.Code),
            PromotionRules.CanEnable(category.Code))).ToList();
    }

    [HttpPut("categories/{code}")]
    public async Task<IActionResult> SetCategory(string code, SetPromotionCategoryRequest request, CancellationToken ct)
    {
        var category = await db.ContactCategories.FindAsync([code], ct);
        if (category is null) return NotFound();
        if (request.Allowed && !PromotionRules.CanEnable(category.Code))
            return BadRequest(new { message = "Essential service categories cannot be promoted." });
        category.AllowPromotions = request.Allowed;
        await db.SaveChangesAsync(ct);
        return NoContent();
    }

    [HttpGet("{id:int}/home-creative")]
    public async Task<ActionResult<HomeCreativeDto>> GetHomeCreative(int id, CancellationToken ct)
    {
        var creative = await db.Promotions.AsNoTracking()
            .Where(x => x.Id == id && (x.Package == PromotionPackage.Home || x.Package == PromotionPackage.Both))
            .Select(x => new HomeCreativeDto(x.ShowVisitingCard, x.HomeImage, CampaignFeatures.Enabled ? x.CampaignOffer : null)).SingleOrDefaultAsync(ct);
        if (creative is null) return NotFound();
        return creative;
    }

    [HttpPut("{id:int}/home-creative")]
    [RequestSizeLimit(750_000)]
    public async Task<IActionResult> SetHomeCreative(int id, HomeCreativeDto request, CancellationToken ct)
    {
        var booking = await db.Promotions.SingleOrDefaultAsync(x => x.Id == id, ct);
        if (booking is null) return NotFound();
        if (booking.Cancelled || booking.EndsOn < Today ||
            booking.Package is not (PromotionPackage.Home or PromotionPackage.Both))
            return BadRequest(new { message = "This booking cannot show a Home sponsor image." });
        if ((request.ShowVisitingCard && request.HomeImage is null) ||
            (request.HomeImage is not null && !ValidHomeImage(request.HomeImage)))
            return BadRequest(new { message = "Choose a valid PNG no larger than 900 × 900 and 512 KB." });
        if (!CampaignFeatures.ValidOffer(request.CampaignOffer))
            return BadRequest(new { message = "Enter an offer of up to 80 characters, or leave it blank." });
        booking.ShowVisitingCard = request.ShowVisitingCard;
        booking.HomeImage = request.HomeImage;
        if (CampaignFeatures.Enabled) booking.CampaignOffer = CampaignFeatures.NormalizeOffer(request.CampaignOffer);
        booking.Version = Guid.NewGuid();
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Changed(); }
        return NoContent();
    }

    [HttpGet("{id:int}/deal-creative")]
    public async Task<ActionResult<HomeCreativeDto>> GetDealCreative(int id, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        var creative = await db.Promotions.AsNoTracking()
            .Where(x => x.Id == id && x.Package == PromotionPackage.Deal)
            .Select(x => new HomeCreativeDto(x.ShowVisitingCard, x.HomeImage, x.CampaignOffer)).SingleOrDefaultAsync(ct);
        return creative is null ? NotFound() : creative;
    }

    [HttpPut("{id:int}/deal-creative")]
    [RequestSizeLimit(750_000)]
    public async Task<IActionResult> SetDealCreative(int id, HomeCreativeDto request, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        var booking = await db.Promotions.SingleOrDefaultAsync(x => x.Id == id && x.Package == PromotionPackage.Deal, ct);
        if (booking is null) return NotFound();
        if (booking.Cancelled || booking.EndsOn < Today)
            return BadRequest(new { message = "This booking cannot show a Local Deal." });
        if (!CampaignFeatures.ValidDesign(request) || CampaignFeatures.NormalizeOffer(request.CampaignOffer) is null)
            return BadRequest(new { message = "Choose a valid design and enter a Local Deal offer of up to 80 characters." });
        booking.ShowVisitingCard = request.ShowVisitingCard;
        booking.HomeImage = request.HomeImage;
        booking.CampaignOffer = CampaignFeatures.NormalizeOffer(request.CampaignOffer);
        booking.Version = Guid.NewGuid();
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Changed(); }
        return NoContent();
    }

    // Only bounded raster PNGs are accepted, never SVG, HTML, or remote URLs.
    internal static bool ValidHomeImage(byte[] png)
    {
        ReadOnlySpan<byte> signature = [137, 80, 78, 71, 13, 10, 26, 10];
        if (png.Length is < 45 or > 524_288 || !png.AsSpan(0, 8).SequenceEqual(signature) ||
            BinaryPrimitives.ReadInt32BigEndian(png.AsSpan(8, 4)) != 13 ||
            !png.AsSpan(12, 4).SequenceEqual("IHDR"u8)) return false;
        var width = BinaryPrimitives.ReadInt32BigEndian(png.AsSpan(16, 4));
        var height = BinaryPrimitives.ReadInt32BigEndian(png.AsSpan(20, 4));
        if (width is < 1 or > 900 || height is < 1 or > 900) return false;
        var offset = 8;
        var hasData = false;
        while (offset <= png.Length - 12)
        {
            var length = BinaryPrimitives.ReadInt32BigEndian(png.AsSpan(offset, 4));
            if (length < 0 || length > png.Length - offset - 12) return false;
            var type = png.AsSpan(offset + 4, 4);
            if (type.SequenceEqual("IDAT"u8) && length > 0) hasData = true;
            if (type.SequenceEqual("acTL"u8)) return false;
            offset += length + 12;
            if (type.SequenceEqual("IEND"u8))
                return hasData && length == 0 && offset == png.Length;
        }
        return false;
    }

    [HttpPost]
    public Task<ActionResult<PromotionDto>> Create(CreatePromotionRequest request, CancellationToken ct) =>
        SaveBooking(request, null, ct);

    [HttpPut("{id:int}")]
    public async Task<ActionResult<PromotionDto>> Edit(int id, CreatePromotionRequest request, CancellationToken ct)
    {
        var booking = await db.Promotions.Include(x => x.Slots).Include(x => x.Payments)
            .SingleOrDefaultAsync(x => x.Id == id, ct);
        if (booking is null) return NotFound();
        if (booking.Cancelled || booking.EndsOn < Today)
            return Conflict(new { message = "Only current or upcoming bookings can be edited." });
        if (booking.AmountReceived != 0 || booking.Payments.Count != 0)
            return Conflict(new { message = "This booking has a payment. Cancel it if you need to free the dates; payment history will be kept." });
        return await SaveBooking(request, booking, ct);
    }

    private async Task<ActionResult<PromotionDto>> SaveBooking(
        CreatePromotionRequest request, Promotion? existing, CancellationToken ct)
    {
        if (!Enum.IsDefined(request.Package))
            return BadRequest(new { message = "Choose a valid placement package." });
        var deal = request.Package == PromotionPackage.Deal;
        if ((deal || existing?.Package == PromotionPackage.Deal) && !CampaignFeatures.Enabled)
            return NotFound();
        // Never let an old client accidentally change a deal booking into a different product.
        if (existing?.Package == PromotionPackage.Deal && (!deal || existing.ContactId != request.ContactId))
            return Conflict(new { message = "Cancel this Local Deal and create a new draft to change its business or placement." });
        if (request.StartsOn < Today || request.EndsOn.DayNumber - request.StartsOn.DayNumber is < 0 or > 30)
            return BadRequest(new { message = "Choose 1 to 31 days starting today or later (Pakistan time)." });
        if (!PromotionRules.ValidMoney(request.AmountBilled))
            return BadRequest(new { message = "Enter a positive PKR price with up to two decimal places." });

        var listing = await (
            from contact in db.Contacts.AsNoTracking()
            join category in db.ContactCategories.AsNoTracking() on contact.Category equals category.Code
            where contact.Id == request.ContactId && category.AllowPromotions
            select new { Contact = contact, Category = category.Code }
        ).SingleOrDefaultAsync(ct);
        if (listing is null || !PromotionRules.CanEnable(listing.Category))
            return BadRequest(new { message = "Choose a listing in a category that allows promotions." });

        PromotionPreviewDraft? draft = null;
        if (request.PreviewDraftId is Guid draftId)
        {
            if (!CampaignFeatures.Enabled) return NotFound();
            if (existing != null || request.Package == PromotionPackage.Featured)
                return BadRequest(new { message = "A preview can become a new Home, Both or Local Deal booking only." });
            draft = await db.PromotionPreviewDrafts.SingleOrDefaultAsync(x => x.Id == draftId, ct);
            if (draft == null || draft.Converted || draft.ContactId != request.ContactId)
                return Conflict(new { message = "This preview was changed or already booked. Refresh your drafts." });
        }

        if (deal && (draft is null
                ? existing?.Package != PromotionPackage.Deal || string.IsNullOrWhiteSpace(existing.CampaignOffer)
                : string.IsNullOrWhiteSpace(draft.CampaignOffer)))
            return BadRequest(new { message = "Save a campaign draft with an offer before booking a Local Deal." });

        var home = request.Package is PromotionPackage.Home or PromotionPackage.Both;
        var featured = request.Package is PromotionPackage.Featured or PromotionPackage.Both;
        if (request.SharedHome && !home)
            return BadRequest(new { message = "Shared Home needs a Home Sponsor or Both package." });

        var featureKey = PromotionRules.FeaturedFor(listing.Category);
        var placements = new List<(string Key, int Count)>();
        if (home) placements.Add((PromotionRules.Home, request.SharedHome ? 1 : PromotionRules.Capacity));
        if (featured) placements.Add((featureKey, 1));
        if (deal) placements.Add((PromotionRules.DealFor(request.ContactId), 1));
        var keys = placements.Select(x => x.Key).ToArray();
        var existingId = existing?.Id ?? 0;
        var booked = await db.PromotionSlots.AsNoTracking().Where(x => keys.Contains(x.Placement)
                && x.PromotionId != existingId && x.Day >= request.StartsOn && x.Day <= request.EndsOn)
            .Select(x => new { x.Placement, x.Day, x.Lane, x.Promotion.ContactId }).ToListAsync(ct);
        if (booked.Any(x => x.ContactId == request.ContactId))
            return Conflict(new { message = "This listing already has one of these placements on the selected dates." });

        var requested = new HashSet<(string Placement, DateOnly Day, int Lane)>();
        for (var day = request.StartsOn.DayNumber; day <= request.EndsOn.DayNumber; day++)
        {
            var date = DateOnly.FromDayNumber(day);
            foreach (var (placement, count) in placements)
            {
                var lanes = Enumerable.Range(1, PromotionRules.Capacity)
                    .Where(lane => !booked.Any(x => x.Placement == placement && x.Day == date && x.Lane == lane))
                    .Take(count).ToList();
                if (lanes.Count != count) return SlotConflict();
                foreach (var lane in lanes)
                    requested.Add((placement, date, lane));
            }
        }
        // Resolve the whole request before touching the tracked booking. EF saves
        // the booking, the removed slots, and the new slots in one transaction.
        var booking = existing ?? new Promotion { BusinessName = listing.Contact.Name };
        if (booking.ContactId != listing.Contact.Id || request.Package == PromotionPackage.Featured)
        {
            booking.ShowVisitingCard = false;
            booking.HomeImage = null;
            booking.CampaignOffer = null;
        }
        if (draft != null)
        {
            booking.ShowVisitingCard = draft.ShowVisitingCard;
            booking.HomeImage = draft.HomeImage;
            booking.CampaignOffer = draft.CampaignOffer;
            // Same EF save/transaction as the proposed booking and its slot rows.
            // The draft concurrency token prevents converting it more than once.
            draft.Converted = true;
            draft.TokenHash = null;
            draft.ExpiresAtUtc = null;
            draft.Version = Guid.NewGuid();
        }
        booking.ContactId = listing.Contact.Id;
        booking.BusinessName = listing.Contact.Name;
        booking.Package = request.Package;
        booking.StartsOn = request.StartsOn;
        booking.EndsOn = request.EndsOn;
        booking.AmountBilled = request.AmountBilled;
        booking.SharedHome = request.SharedHome;
        booking.Version = Guid.NewGuid();
        foreach (var slot in booking.Slots.ToList())
            if (!requested.Remove((slot.Placement, slot.Day, slot.Lane)))
                db.PromotionSlots.Remove(slot);
        foreach (var slot in requested)
            booking.Slots.Add(new PromotionSlot { Placement = slot.Placement, Day = slot.Day, Lane = slot.Lane });
        if (existing is null) db.Promotions.Add(booking);
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Changed(); }
        catch (DbUpdateException ex) when (IsSqlConflict(ex)) { return SlotConflict(); }
        return existing is null ? StatusCode(StatusCodes.Status201Created, Describe(booking)) : Ok(Describe(booking));
    }

    [HttpPost("{id:int}/payments")]
    public async Task<ActionResult<PromotionDto>> RecordPayment(int id, RecordPromotionPaymentRequest request, CancellationToken ct)
    {
        var method = request.Method?.Trim().ToLowerInvariant();
        var reference = request.Reference?.Trim();
        if (request.Id == Guid.Empty || request.PaidOn == default || request.PaidOn > Today
            || !PromotionRules.ValidMoney(request.Amount) || method is not ("cash" or "transfer")
            || reference?.Length > 120 || (method == "transfer" && string.IsNullOrWhiteSpace(reference)))
            return BadRequest(new { message = "Enter the amount, payment date and method. Transfers need a reference." });

        var booking = await db.Promotions.Include(x => x.Payments).SingleOrDefaultAsync(x => x.Id == id, ct);
        if (booking is null) return NotFound();
        var existing = booking.Payments.SingleOrDefault(x => x.Id == request.Id);
        if (existing is not null)
            return existing.Amount == request.Amount && existing.PaidOn == request.PaidOn
                && existing.Method == method && existing.Reference == reference
                ? Ok(Describe(booking))
                : Conflict(new { message = "That payment reference ID was already recorded with different details." });
        if (booking.Cancelled)
            return Conflict(new { message = "Payments cannot be added to a cancelled booking." });
        if (method == "transfer" && booking.Payments.Any(x => x.Method == "transfer"
            && string.Equals(x.Reference, reference, StringComparison.OrdinalIgnoreCase)))
            return Conflict(new { message = "That bank transfer reference is already recorded for this booking." });
        if (request.Amount > booking.AmountBilled - booking.AmountReceived)
            return BadRequest(new { message = "Payment cannot exceed the outstanding balance." });

        booking.Payments.Add(new PromotionPayment
        {
            Id = request.Id, PaidOn = request.PaidOn, Method = method, Reference = reference, Amount = request.Amount
        });
        booking.AmountReceived += request.Amount;
        booking.Version = Guid.NewGuid();
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Changed(); }
        catch (DbUpdateException ex) when (IsSqlConflict(ex)) { return Changed(); }
        return Ok(Describe(booking));
    }

    [HttpPut("{id:int}/pause")]
    public async Task<ActionResult<PromotionDto>> Pause(int id, SetPromotionPausedRequest request, CancellationToken ct)
    {
        var booking = await db.Promotions.Include(x => x.Payments).SingleOrDefaultAsync(x => x.Id == id, ct);
        if (booking is null) return NotFound();
        if (booking.Cancelled || booking.EndsOn < Today)
            return Conflict(new { message = "Only current or upcoming bookings can be paused or resumed." });
        booking.Paused = request.Paused;
        booking.Version = Guid.NewGuid();
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Changed(); }
        return Ok(Describe(booking));
    }

    [HttpPost("{id:int}/cancel")]
    public async Task<ActionResult<PromotionDto>> Cancel(int id, CancellationToken ct, [FromQuery] bool paymentAcknowledged = false)
    {
        var booking = await db.Promotions.Include(x => x.Slots).Include(x => x.Payments)
            .SingleOrDefaultAsync(x => x.Id == id, ct);
        if (booking is null) return NotFound();
        if (booking.Cancelled) return Ok(Describe(booking));
        if (booking.AmountReceived > 0 && !paymentAcknowledged)
            return Conflict(new { message = "A payment is recorded. Refresh and confirm that cancelling does not issue a refund." });
        booking.Cancelled = true;
        booking.Version = Guid.NewGuid();
        db.PromotionSlots.RemoveRange(booking.Slots);
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Changed(); }
        catch (DbUpdateException ex) when (IsSqlConflict(ex)) { return Changed(); }
        return Ok(Describe(booking));
    }

    private static bool IsSqlConflict(DbUpdateException error) =>
        error.InnerException is SqlException { Number: 2601 or 2627 or 1205 };
    private ConflictObjectResult SlotConflict() =>
        Conflict(new { message = "One of these placements is full for the selected dates. No placement was reserved." });
    private ConflictObjectResult Changed() =>
        Conflict(new { message = "The booking changed. Refresh it before trying again." });

    private PromotionDto Describe(Promotion x)
    {
        var today = Today;
        var paid = x.AmountReceived >= x.AmountBilled;
        var status = x.Cancelled ? "Cancelled" : today > x.EndsOn ? "Expired" :
            x.Paused ? "Paused" : !paid ? "Awaiting payment" : today < x.StartsOn ? "Scheduled" : "Active";
        return new(x.Id, x.ContactId, x.BusinessName, x.Package.ToString(),
            x.StartsOn, x.EndsOn, x.AmountBilled, x.AmountReceived,
            x.Cancelled ? 0 : x.AmountBilled - x.AmountReceived,
            x.Cancelled ? (x.AmountReceived > 0 ? "Payment recorded" : "Void")
                : paid ? "Paid" : x.AmountReceived == 0 ? "Unpaid" : "Part-paid", status,
            x.Payments.OrderBy(p => p.PaidOn).ThenBy(p => p.Id)
                .Select(p => new PromotionPaymentDto(p.Id, p.PaidOn, p.Amount, p.Method, p.Reference)).ToList(), x.SharedHome);
    }
}
