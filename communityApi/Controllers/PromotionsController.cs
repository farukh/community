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
    internal const string Featured = "featured-business";
    internal static DateOnly Today(TimeProvider clock) =>
        DateOnly.FromDateTime(clock.GetUtcNow().ToOffset(TimeSpan.FromHours(5)).DateTime);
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
        var today = PromotionRules.Today(clock);
        var visible = await (
            from slot in db.PromotionSlots.AsNoTracking()
            join contact in db.Contacts.AsNoTracking()
                on slot.Promotion.ContactId equals contact.Id
            where slot.Day == today && !slot.Promotion.Paused && !slot.Promotion.Cancelled
                && slot.Promotion.AmountReceived >= slot.Promotion.AmountBilled
                && contact.Category == PromotionRules.Category
            select new { slot.Placement, Business = new PublicPromotionDto(
                contact.Id, contact.Name, contact.Description, contact.PhoneNumber, contact.SecondaryNumber) }
        ).ToListAsync(ct);
        return new(
            visible.SingleOrDefault(x => x.Placement == PromotionRules.Home)?.Business,
            visible.SingleOrDefault(x => x.Placement == PromotionRules.Featured)?.Business.ContactId);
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

    [HttpPost]
    public async Task<ActionResult<PromotionDto>> Create(CreatePromotionRequest request, CancellationToken ct)
    {
        if (!Enum.IsDefined(request.Package))
            return BadRequest(new { message = "Choose one of the three packages." });
        if (request.StartsOn < Today || request.EndsOn.DayNumber - request.StartsOn.DayNumber is < 0 or > 30)
            return BadRequest(new { message = "Choose 1 to 31 days starting today or later (Pakistan time)." });
        if (!PromotionRules.ValidMoney(request.AmountBilled))
            return BadRequest(new { message = "Enter a positive PKR price with up to two decimal places." });

        var contact = await db.Contacts.AsNoTracking().SingleOrDefaultAsync(
            x => x.Id == request.ContactId && x.Category == PromotionRules.Category, ct);
        if (contact is null)
            return BadRequest(new { message = "Choose an existing Business Contacts listing." });

        string[] placements = request.Package switch
        {
            PromotionPackage.Home => [PromotionRules.Home],
            PromotionPackage.Featured => [PromotionRules.Featured],
            _ => [PromotionRules.Home, PromotionRules.Featured]
        };
        if (await db.PromotionSlots.AnyAsync(x => placements.Contains(x.Placement)
            && x.Day >= request.StartsOn && x.Day <= request.EndsOn, ct))
            return SlotConflict();

        var booking = new Promotion
        {
            ContactId = contact.Id, BusinessName = contact.Name, Package = request.Package,
            StartsOn = request.StartsOn, EndsOn = request.EndsOn, AmountBilled = request.AmountBilled
        };
        for (var day = request.StartsOn.DayNumber; day <= request.EndsOn.DayNumber; day++)
            foreach (var placement in placements)
                booking.Slots.Add(new PromotionSlot { Placement = placement, Day = DateOnly.FromDayNumber(day) });
        db.Promotions.Add(booking);
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateException ex) when (IsSqlConflict(ex)) { return SlotConflict(); }
        return StatusCode(StatusCodes.Status201Created, Describe(booking));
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
    public async Task<ActionResult<PromotionDto>> Cancel(int id, CancellationToken ct)
    {
        var booking = await db.Promotions.Include(x => x.Slots).Include(x => x.Payments)
            .SingleOrDefaultAsync(x => x.Id == id, ct);
        if (booking is null) return NotFound();
        if (booking.Cancelled) return Ok(Describe(booking));
        if (booking.AmountReceived != 0)
            return Conflict(new { message = "Paid bookings cannot be cancelled in V1. Pause the placement instead." });
        booking.Cancelled = true;
        booking.Version = Guid.NewGuid();
        db.PromotionSlots.RemoveRange(booking.Slots);
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Changed(); }
        return Ok(Describe(booking));
    }

    private static bool IsSqlConflict(DbUpdateException error) =>
        error.InnerException is SqlException { Number: 2601 or 2627 or 1205 };
    private ConflictObjectResult SlotConflict() =>
        Conflict(new { message = "One of these placements is already booked for those dates. No placement was reserved." });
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
            x.Cancelled ? "Void" : paid ? "Paid" : x.AmountReceived == 0 ? "Unpaid" : "Part-paid", status,
            x.Payments.OrderBy(p => p.PaidOn).ThenBy(p => p.Id)
                .Select(p => new PromotionPaymentDto(p.Id, p.PaidOn, p.Amount, p.Method, p.Reference)).ToList());
    }
}
