using System.ComponentModel.DataAnnotations;
using Community.Api.Data;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

[ApiController]
[Route("api/official-updates")]
public sealed class OfficialUpdatesController(ApplicationDbContext db, TimeProvider clock) : ControllerBase
{
    public static bool ValidCategory(string category) =>
        category is "Maintenance" or "Safety" or "Utilities" or "Community Events" or "General";

    [AllowAnonymous, HttpGet, ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Public(CancellationToken ct)
    {
        var status = await db.CommunityServiceSections.AsNoTracking()
            .Where(x => x.Key == "official_updates")
            .Select(x => x.Status).SingleOrDefaultAsync(ct);
        if (status != "open") return Ok(Array.Empty<OfficialNotice>());

        var now = clock.GetUtcNow().UtcDateTime;
        return Ok((await db.OfficialNotices.AsNoTracking()
            .Where(x => x.PublishedAt != null && x.PublishedAt <= now &&
                (x.ExpiresAt == null || x.ExpiresAt > now))
            .OrderByDescending(x => x.PublishedAt).ThenBy(x => x.Id).Take(100).ToListAsync(ct)).Select(ToDto));
    }

    [Authorize(Roles = "Admin"), HttpGet("admin")]
    public async Task<IActionResult> Admin(CancellationToken ct) =>
        Ok((await db.OfficialNotices.AsNoTracking()
            .OrderByDescending(x => x.PublishedAt).ThenBy(x => x.Title).ToListAsync(ct)).Select(ToDto));

    [Authorize(Roles = "Admin"), HttpPost("admin")]
    public Task<IActionResult> Create(NoticeInput input, CancellationToken ct)
        => Save(Guid.NewGuid(), input, ct);

    [Authorize(Roles = "Admin"), HttpPut("admin/{id:guid}")]
    public async Task<IActionResult> Save(Guid id, NoticeInput input, CancellationToken ct)
    {
        var title = input.Title.Trim();
        var source = input.Source.Trim();
        var body = input.Body.Trim();
        var now = clock.GetUtcNow().UtcDateTime;
        if (title.Length == 0 || source.Length == 0 || body.Length == 0 ||
            !ValidCategory(input.Category) || (input.Published && input.ExpiresAt?.UtcDateTime <= now))
            return BadRequest(new { message = "Enter a title, category, source and message. Published notices must expire in the future." });

        var row = await db.OfficialNotices.FindAsync([id], ct);
        if (row is null)
        {
            row = new OfficialNotice { Id = id };
            db.OfficialNotices.Add(row);
        }

        row.Title = title;
        row.Category = input.Category;
        row.Source = source;
        row.Body = body;
        row.PublishedAt = input.Published ? row.PublishedAt ?? now : null;
        row.ExpiresAt = input.ExpiresAt?.UtcDateTime;
        await db.SaveChangesAsync(ct);
        return Ok(ToDto(row));
    }

    private static object ToDto(OfficialNotice x) => new
    {
        x.Id, x.Title, x.Category, x.Source, x.Body,
        PublishedAt = AsUtc(x.PublishedAt), ExpiresAt = AsUtc(x.ExpiresAt)
    };

    private static DateTime? AsUtc(DateTime? value) => value is { } date
        ? DateTime.SpecifyKind(date, DateTimeKind.Utc)
        : null;

    public sealed record NoticeInput(
        [Required, MaxLength(120)] string Title,
        [Required, MaxLength(32)] string Category,
        [Required, MaxLength(100)] string Source,
        [Required, MaxLength(3000)] string Body,
        bool Published,
        DateTimeOffset? ExpiresAt);
}
