using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using Community.Api.Data;
using Community.Api.DTOs;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.AspNetCore.WebUtilities;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

internal static class CampaignFeatures
{
#if NEIGHBORHUB_STAGING
    internal const bool Enabled = true;
#else
    internal const bool Enabled = false;
#endif
    internal static string? NormalizeOffer(string? offer) =>
        string.IsNullOrWhiteSpace(offer) ? null : offer.Trim();
    internal static bool ValidOffer(string? offer) =>
        (offer is null || (offer.Length <= 80 && !offer.Any(char.IsControl))) &&
        (Enabled || string.IsNullOrWhiteSpace(offer));
    internal static bool ValidToken(string? token) => token != null &&
        Regex.IsMatch(token, @"\A[A-Za-z0-9_-]{43}\z", RegexOptions.CultureInvariant);
    internal static string Hash(string token) =>
        Convert.ToHexString(SHA256.HashData(Encoding.ASCII.GetBytes(token)));
    internal static string NewToken() => WebEncoders.Base64UrlEncode(RandomNumberGenerator.GetBytes(32));
    internal static bool ValidDesign(HomeCreativeDto design) =>
        (!design.ShowVisitingCard || design.HomeImage != null) &&
        (design.HomeImage == null || AdminPromotionsController.ValidHomeImage(design.HomeImage)) &&
        ValidOffer(design.CampaignOffer);

    internal static async Task<PublicPromotionDto?> Listing(
        ApplicationDbContext db, PromotionPreviewDraft draft, CancellationToken ct)
    {
        var listing = await (
            from contact in db.Contacts.AsNoTracking()
            join category in db.ContactCategories.AsNoTracking() on contact.Category equals category.Code
            where contact.Id == draft.ContactId && category.AllowPromotions
            select new { contact, category }).SingleOrDefaultAsync(ct);
        if (listing is null || !PromotionRules.CanEnable(listing.category.Code)) return null;
        return new(draft.ContactId, listing.contact.Name, listing.contact.Description,
            listing.contact.PhoneNumber, listing.contact.SecondaryNumber, listing.contact.WhatsAppNumber,
            listing.category.Name, draft.ShowVisitingCard, draft.HomeImage,
            BookingId: null, CampaignOffer: draft.CampaignOffer);
    }
}

public sealed record PreviewDraftRequest(int ContactId, bool ShowVisitingCard,
    byte[]? HomeImage, string? CampaignOffer = null);
public sealed record PreviewDraftDto(Guid Id, int ContactId, string BusinessName,
    bool ShowVisitingCard, byte[]? HomeImage, string? CampaignOffer, DateTimeOffset? ExpiresAtUtc);
public sealed record PreviewLinkDto(string Token, DateTimeOffset ExpiresAtUtc);
public sealed record ReadPreviewRequest(string Token);
public sealed record PrivatePreviewDto(PublicPromotionDto Business, DateTimeOffset ExpiresAtUtc);

[ApiController]
[Route("api/admin/promotion-drafts")]
[Authorize(Roles = "Admin")]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class AdminPromotionDraftsController(ApplicationDbContext db, TimeProvider clock) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<List<PreviewDraftDto>>> List(CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        // Do not include images or token hashes in the list response.
        var rows = await (
            from draft in db.PromotionPreviewDrafts.AsNoTracking()
            join contact in db.Contacts.AsNoTracking() on draft.ContactId equals contact.Id
            where !draft.Converted
            select new { draft.Id, draft.ContactId, contact.Name, draft.ShowVisitingCard,
                draft.CampaignOffer, draft.ExpiresAtUtc, draft.UpdatedAtUtc }).ToListAsync(ct);
        return Ok(rows.OrderByDescending(x => x.UpdatedAtUtc).Select(x =>
            new PreviewDraftDto(x.Id, x.ContactId, x.Name, x.ShowVisitingCard, null,
                x.CampaignOffer, x.ExpiresAtUtc)).ToList());
    }

    [HttpGet("{id:guid}")]
    public async Task<ActionResult<PreviewDraftDto>> Detail(Guid id, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        var draft = await db.PromotionPreviewDrafts.AsNoTracking()
            .SingleOrDefaultAsync(x => x.Id == id && !x.Converted, ct);
        if (draft == null) return NotFound();
        var listing = await CampaignFeatures.Listing(db, draft, ct);
        if (listing == null) return NotFound();
        return new PreviewDraftDto(draft.Id, draft.ContactId, listing.Name, draft.ShowVisitingCard,
            draft.HomeImage, draft.CampaignOffer, draft.ExpiresAtUtc);
    }

    [HttpPost]
    [RequestSizeLimit(750_000)]
    public Task<ActionResult<PreviewDraftDto>> Create(PreviewDraftRequest request, CancellationToken ct) =>
        Save(null, request, ct);

    [HttpPut("{id:guid}")]
    [RequestSizeLimit(750_000)]
    public Task<ActionResult<PreviewDraftDto>> Edit(Guid id, PreviewDraftRequest request, CancellationToken ct) =>
        Save(id, request, ct);

    private async Task<ActionResult<PreviewDraftDto>> Save(Guid? id, PreviewDraftRequest request, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        if (!CampaignFeatures.ValidDesign(new(request.ShowVisitingCard, request.HomeImage, request.CampaignOffer)))
            return BadRequest(new { message = "Choose a valid PNG up to 900 × 900 and 512 KB; offer up to 80 characters." });
        var draft = id.HasValue ? await db.PromotionPreviewDrafts
            .SingleOrDefaultAsync(x => x.Id == id.Value && !x.Converted, ct) : new PromotionPreviewDraft();
        if (draft == null) return NotFound();
        // Validate eligibility before changing tracked state.
        var proposal = new PromotionPreviewDraft { ContactId = request.ContactId };
        var listing = await CampaignFeatures.Listing(db, proposal, ct);
        if (listing == null) return BadRequest(new { message = "Choose a listing in a category that allows promotions." });
        draft.ContactId = request.ContactId;
        draft.ShowVisitingCard = request.ShowVisitingCard;
        draft.HomeImage = request.HomeImage;
        draft.CampaignOffer = CampaignFeatures.NormalizeOffer(request.CampaignOffer);
        // Any design edit invalidates links to the old approved version.
        draft.TokenHash = null;
        draft.ExpiresAtUtc = null;
        draft.UpdatedAtUtc = clock.GetUtcNow();
        draft.Version = Guid.NewGuid();
        if (!id.HasValue) db.PromotionPreviewDrafts.Add(draft);
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Conflict(); }
        return Ok(new PreviewDraftDto(draft.Id, draft.ContactId, listing.Name,
            draft.ShowVisitingCard, null, draft.CampaignOffer, null));
    }

    [HttpPost("{id:guid}/share")]
    public async Task<ActionResult<PreviewLinkDto>> Share(Guid id, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        var draft = await db.PromotionPreviewDrafts.SingleOrDefaultAsync(x => x.Id == id && !x.Converted, ct);
        if (draft == null || await CampaignFeatures.Listing(db, draft, ct) == null) return NotFound();
        var token = CampaignFeatures.NewToken();
        var expires = clock.GetUtcNow().AddHours(24);
        draft.TokenHash = CampaignFeatures.Hash(token);
        draft.ExpiresAtUtc = expires;
        draft.Version = Guid.NewGuid();
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Conflict(); }
        return Ok(new PreviewLinkDto(token, expires));
    }

    [HttpPost("{id:guid}/revoke")]
    public async Task<IActionResult> Revoke(Guid id, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        var draft = await db.PromotionPreviewDrafts.SingleOrDefaultAsync(x => x.Id == id && !x.Converted, ct);
        if (draft == null) return NotFound();
        draft.TokenHash = null;
        draft.ExpiresAtUtc = null;
        draft.Version = Guid.NewGuid();
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Conflict(); }
        return NoContent();
    }

    [HttpDelete("{id:guid}")]
    public async Task<IActionResult> Delete(Guid id, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled) return NotFound();
        var draft = await db.PromotionPreviewDrafts.SingleOrDefaultAsync(x => x.Id == id && !x.Converted, ct);
        if (draft == null) return NotFound();
        db.PromotionPreviewDrafts.Remove(draft);
        try { await db.SaveChangesAsync(ct); }
        catch (DbUpdateConcurrencyException) { return Conflict(); }
        return NoContent();
    }
}

[ApiController]
[Route("api/promotions/private-preview")]
[AllowAnonymous]
[ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
public sealed class PromotionPreviewController(ApplicationDbContext db, TimeProvider clock) : ControllerBase
{
    // Bearer-style capability via POST body, not a query/path value. No cache or booking id.
    [HttpPost]
    [RequestSizeLimit(512)]
#if NEIGHBORHUB_STAGING
    [EnableRateLimiting("private-sponsor-preview")]
#endif
    public async Task<ActionResult<PrivatePreviewDto>> Read(ReadPreviewRequest request, CancellationToken ct)
    {
        if (!CampaignFeatures.Enabled || !CampaignFeatures.ValidToken(request.Token)) return NotFound();
        var hash = CampaignFeatures.Hash(request.Token);
        var draft = await db.PromotionPreviewDrafts.AsNoTracking()
            .SingleOrDefaultAsync(x => !x.Converted && x.TokenHash == hash, ct);
        if (draft == null || draft.ExpiresAtUtc is not DateTimeOffset expiry ||
            expiry <= clock.GetUtcNow()) return NotFound();
        var business = await CampaignFeatures.Listing(db, draft, ct);
        if (business == null) return NotFound();
        return Ok(new PrivatePreviewDto(business, expiry));
    }
}
