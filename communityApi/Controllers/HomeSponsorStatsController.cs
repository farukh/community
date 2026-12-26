using Community.Api.Data;
using Community.Api.DTOs;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

[ApiController]
[AllowAnonymous]
[Route("api/promotions/{id:int}/home-events")]
public sealed class HomeSponsorEventsController(ApplicationDbContext db, TimeProvider clock) : ControllerBase
{
    [HttpPost]
    [RequestSizeLimit(256)]
    [EnableRateLimiting("home-sponsor-stats")]
    public async Task<IActionResult> Record(int id, RecordHomeSponsorEvent request, CancellationToken ct)
    {
        if (id <= 0 || request.Kind is not ("impression" or "call" or "whatsapp"))
            return BadRequest();

        var day = PromotionRules.Today(clock);
        var booking = await (
            from slot in db.PromotionSlots.AsNoTracking()
            join contact in db.Contacts.AsNoTracking() on slot.Promotion.ContactId equals contact.Id
            join category in db.ContactCategories.AsNoTracking() on contact.Category equals category.Code
            where slot.PromotionId == id && slot.Day == day && slot.Placement == PromotionRules.Home
                && !slot.Promotion.Paused && !slot.Promotion.Cancelled
                && slot.Promotion.AmountReceived >= slot.Promotion.AmountBilled && category.AllowPromotions
            select new { category.Code, contact.PhoneNumber, contact.SecondaryNumber, contact.WhatsAppNumber }
        ).FirstOrDefaultAsync(ct);

        if (booking is null || !PromotionRules.CanEnable(booking.Code))
            return NotFound();

        if ((request.Kind == "call" && string.IsNullOrWhiteSpace(booking.PhoneNumber ?? booking.SecondaryNumber)) ||
            (request.Kind == "whatsapp" && string.IsNullOrWhiteSpace(booking.WhatsAppNumber)))
            return BadRequest();

        var impressions = request.Kind == "impression" ? 1 : 0;
        var calls = request.Kind == "call" ? 1 : 0;
        var whatsApp = request.Kind == "whatsapp" ? 1 : 0;
        var existing = db.HomeSponsorDays.Where(x => x.PromotionId == id && x.Day == day);

        Task<int> Increment() => existing.ExecuteUpdateAsync(updates => updates
            .SetProperty(x => x.Impressions, x => x.Impressions + impressions)
            .SetProperty(x => x.CallTaps, x => x.CallTaps + calls)
            .SetProperty(x => x.WhatsAppTaps, x => x.WhatsAppTaps + whatsApp), ct);

        // SQL increments existing counters atomically; if two requests race to
        // create the first daily row, the unique key arbitrates and we increment.
        if (await Increment() == 0)
        {
            var row = new HomeSponsorDay
            {
                PromotionId = id, Day = day, Impressions = impressions,
                CallTaps = calls, WhatsAppTaps = whatsApp,
            };
            db.HomeSponsorDays.Add(row);
            try { await db.SaveChangesAsync(ct); }
            catch (DbUpdateException e) when (e.InnerException is SqlException { Number: 2601 or 2627 })
            {
                db.Entry(row).State = EntityState.Detached;
                await Increment();
            }
        }
        return NoContent();
    }
}

[ApiController]
[Authorize(Roles = "Admin")]
[Route("api/admin/promotions/{id:int}/home-stats")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class AdminHomeSponsorStatsController(ApplicationDbContext db, TimeProvider clock) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<HomeSponsorStatsDto>> Get(
        int id, [FromQuery] DateOnly? from, [FromQuery] DateOnly? through, CancellationToken ct)
    {
        var today = PromotionRules.Today(clock);
        if (from is not { } start || through is not { } end ||
            end < start || end > today || end.DayNumber - start.DayNumber > 365)
            return BadRequest(new { message = "Choose a date range of up to 366 days ending today or earlier (PKT)." });

        if (!await db.Promotions.AnyAsync(x => x.Id == id && (x.Package == PromotionPackage.Home || x.Package == PromotionPackage.Both), ct))
            return NotFound();

        var totals = await db.HomeSponsorDays.AsNoTracking()
            .Where(x => x.PromotionId == id && x.Day >= start && x.Day <= end)
            .GroupBy(x => x.PromotionId)
            .Select(rows => new HomeSponsorStatsDto(
                rows.Sum(x => (long)x.Impressions), rows.Sum(x => (long)x.CallTaps),
                rows.Sum(x => (long)x.WhatsAppTaps)))
            .SingleOrDefaultAsync(ct);
        return totals ?? new HomeSponsorStatsDto(0, 0, 0);
    }
}
