using System.Security.Cryptography;
using System.Text.Json;
using Community.Api.Data;
using Community.Api.DTOs;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

public sealed record StartPromotionTrialRequest(int Minutes = 30);
public sealed record PromotionTrialDto(Guid? DraftId, string State,
    DateTimeOffset? StartsAtUtc, DateTimeOffset? EndsAtUtc, DateTimeOffset? StoppedAtUtc);

internal static class PromotionTrialRules
{
    // A share/revoke does not change the design hash; editing or converting invalidates the trial.
    internal static string HashDesign(PromotionPreviewDraft draft) =>
        Convert.ToHexString(SHA256.HashData(JsonSerializer.SerializeToUtf8Bytes(
            new { draft.ContactId, draft.ShowVisitingCard, draft.HomeImage, draft.CampaignOffer })));

    internal static bool IsUnexpired(PromotionTrial trial, DateTimeOffset now) =>
        trial.DraftId.HasValue && trial.StoppedAtUtc is null &&
        trial.EndsAtUtc is DateTimeOffset end && end > now;

    internal static async Task<PublicPromotionDto?> ValidDesign(ApplicationDbContext db,
        PromotionTrial trial, CancellationToken ct)
    {
        if (trial.DraftId is not Guid id) return null;
        var draft = await db.PromotionPreviewDrafts.AsNoTracking()
            .SingleOrDefaultAsync(x => x.Id == id && !x.Converted, ct);
        if (draft is null || HashDesign(draft) != trial.DesignHash) return null;
        return await CampaignFeatures.Listing(db, draft, ct);
    }

    internal static async Task<List<int>> PaidHomeLanes(ApplicationDbContext db,
        DateTimeOffset now, CancellationToken ct)
    {
        var day = PromotionRules.PakistanDate(now);
        var visible = await (
            from slot in db.PromotionSlots.AsNoTracking()
            join contact in db.Contacts.AsNoTracking() on slot.Promotion.ContactId equals contact.Id
            join category in db.ContactCategories.AsNoTracking() on contact.Category equals category.Code
            where slot.Day == day && slot.Placement == PromotionRules.Home
                && !slot.Promotion.Paused && !slot.Promotion.Cancelled
                && slot.Promotion.AmountReceived >= slot.Promotion.AmountBilled && category.AllowPromotions
            select new { contact.Id, category.Code }).ToListAsync(ct);
        return visible.Where(x => PromotionRules.CanEnable(x.Code)).Select(x => x.Id).ToList();
    }

    internal static bool HasRoom(int paidLanes, IEnumerable<int> contacts, int contactId) =>
        paidLanes < PromotionRules.Capacity && !contacts.Contains(contactId);

    internal static async Task<PublicPromotionDto?> GetVisible(ApplicationDbContext db,
        DateTimeOffset now, int paidLanes, IReadOnlySet<int> paidContacts, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled || paidLanes >= PromotionRules.Capacity) return null;
        var trial = await db.PromotionTrials.AsNoTracking().SingleAsync(x => x.Id == 1, ct);
        if (!IsUnexpired(trial, now)) return null;
        var design = await ValidDesign(db, trial, ct);
        if (design is null || !HasRoom(paidLanes, paidContacts, design.ContactId)) return null;
        // Explicitly not a booking. No calls, paid reports or Local Deals.
        return design with { BookingId = null, TrialEndsAtUtc = trial.EndsAtUtc };
    }

    internal static async Task<PromotionTrialDto> Describe(ApplicationDbContext db,
        PromotionTrial trial, DateTimeOffset now, CancellationToken ct)
    {
        string state;
        if (trial.DraftId is null) state = "Idle";
        else if (trial.StoppedAtUtc is not null) state = "Stopped";
        else if (!IsUnexpired(trial, now)) state = "Expired";
        else
        {
            var design = await ValidDesign(db, trial, ct);
            if (design is null) state = "Withdrawn";
            else
            {
                var paid = await PaidHomeLanes(db, now, ct);
                state = HasRoom(paid.Count, paid, design.ContactId) ? "Active" : "Suppressed";
            }
        }
        return new(trial.DraftId, state, trial.StartsAtUtc, trial.EndsAtUtc, trial.StoppedAtUtc);
    }
}

[ApiController]
[Route("api/admin/promotion-trials")]
[Authorize(Roles = "Admin")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class AdminPromotionTrialsController(ApplicationDbContext db, TimeProvider clock) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<PromotionTrialDto>> Status(CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        var trial = await db.PromotionTrials.AsNoTracking().SingleAsync(x => x.Id == 1, ct);
        return Ok(await PromotionTrialRules.Describe(db, trial, clock.GetUtcNow(), ct));
    }

    [HttpPost("{id:guid}/start")]
    public async Task<ActionResult<PromotionTrialDto>> Start(Guid id, StartPromotionTrialRequest request,
        CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        if (request.Minutes is < 1 or > 60)
            return BadRequest(new { message = "Choose 1 to 60 minutes." });
        var now = clock.GetUtcNow();
        var trial = await db.PromotionTrials.SingleAsync(x => x.Id == 1, ct);
        if (PromotionTrialRules.IsUnexpired(trial, now) &&
            await PromotionTrialRules.ValidDesign(db, trial, ct) is not null)
            return Conflict(new { message = "Another trial is running. Stop it before starting a new one." });

        var draft = await db.PromotionPreviewDrafts.AsNoTracking()
            .SingleOrDefaultAsync(x => x.Id == id && !x.Converted, ct);
        if (draft is null) return NotFound();
        var design = await CampaignFeatures.Listing(db, draft, ct);
        if (design is null) return BadRequest(new { message = "This draft is no longer eligible." });
        var paid = await PromotionTrialRules.PaidHomeLanes(db, now, ct);
        if (!PromotionTrialRules.HasRoom(paid.Count, paid, design.ContactId))
            return Conflict(new { message = "No free shared Home capacity for this business. Paid placements take priority." });

        trial.DraftId = id;
        trial.DesignHash = PromotionTrialRules.HashDesign(draft);
        trial.StartsAtUtc = now;
        trial.EndsAtUtc = now.AddMinutes(request.Minutes);
        trial.StoppedAtUtc = null;
        trial.Version = Guid.NewGuid();
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException)
        { return Conflict(new { message = "Trial state changed. Refresh and try again." }); }
        return Ok(await PromotionTrialRules.Describe(db, trial, clock.GetUtcNow(), ct));
    }

    [HttpPost("{id:guid}/stop")]
    public async Task<ActionResult<PromotionTrialDto>> Stop(Guid id, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        var trial = await db.PromotionTrials.SingleAsync(x => x.Id == 1, ct);
        if (trial.DraftId != id) return NotFound();
        if (!PromotionTrialRules.IsUnexpired(trial, clock.GetUtcNow()))
            return Ok(await PromotionTrialRules.Describe(db, trial, clock.GetUtcNow(), ct));
        trial.StoppedAtUtc = clock.GetUtcNow();
        trial.Version = Guid.NewGuid();
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException)
        { return Conflict(new { message = "Trial state changed. Refresh and try again." }); }
        return Ok(await PromotionTrialRules.Describe(db, trial, clock.GetUtcNow(), ct));
    }
}
