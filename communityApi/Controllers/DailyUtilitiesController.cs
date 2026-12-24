using System.ComponentModel.DataAnnotations;
using Community.Api.Data;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

[ApiController, Route("api/daily-utilities")]
public sealed class DailyUtilitiesController(ApplicationDbContext db) : ControllerBase
{
    // These keys fix the meaning and units; producer prices cannot be entered as LPG consumer prices.
    public static readonly string[] Keys = ["petrol_ex_depot", "hsd_ex_depot", "lpg_consumer_kg", "lpg_consumer_cylinder", "pollen_islamabad", "petrol_pso_listed", "hsd_pso_listed"];
    public const string PsoSourceName = "PSO (published rates excluding freight)";
    public const string PsoSourceUrl = "https://psopk.com/en/fuels/fuel-prices";
    public static string? EquivalentGovernmentKey(string key) => key switch
    {
        "petrol_pso_listed" => "petrol_ex_depot",
        "hsd_pso_listed" => "hsd_ex_depot",
        _ => null
    };
    public static bool HasCurrentGovernmentReading(string key, IEnumerable<DailyUtilityReading> rows, DateOnly today)
    {
        var equivalent = EquivalentGovernmentKey(key);
        return equivalent != null && rows.Any(x => x.Key == equivalent && x.EffectiveOn <= today && x.ValidThrough >= today);
    }
    public static DateOnly PakistanDate(DateTime utc) => DateOnly.FromDateTime(utc.AddHours(5));
    public static bool IsCurrent(DailyUtilityReading row, DateOnly today) =>
        row.Visible && row.EffectiveOn <= today && row.ValidThrough >= today;
    public static bool ValidInput(string key, ReadingInput input, DateOnly today) =>
        Keys.Contains(key) && input.Value >= (key == "pollen_islamabad" ? 0 : 0.01m) &&
        input.Value <= 1000000m && decimal.Round(input.Value, 2) == input.Value &&
        input.EffectiveOn <= today && input.ValidThrough >= input.EffectiveOn &&
        input.ValidThrough.DayNumber - input.EffectiveOn.DayNumber <= 31 &&
        (key != "pollen_islamabad" || (input.ValidThrough == input.EffectiveOn &&
        !string.IsNullOrWhiteSpace(input.Station) && decimal.Truncate(input.Value) == input.Value)) &&
        (key == "pollen_islamabad" || string.IsNullOrWhiteSpace(input.Station)) &&
        !string.IsNullOrWhiteSpace(input.SourceName) &&
        !string.IsNullOrWhiteSpace(input.SourceUrl) && CommunityServicesController.ValidPublicLink(input.SourceUrl) &&
        (EquivalentGovernmentKey(key) == null || (input.SourceName == PsoSourceName && input.SourceUrl == PsoSourceUrl && input.EffectiveOn == input.ValidThrough));

    [AllowAnonymous, HttpGet]
    public async Task<IActionResult> Public(CancellationToken ct)
    {
        var today = PakistanDate(DateTime.UtcNow);
        var rows = await db.DailyUtilityReadings.AsNoTracking()
            .Where(x => x.EffectiveOn <= today && x.ValidThrough >= today)
            .OrderBy(x => x.Key).ToListAsync(ct);
        // Supplier fallback has a separate meaning/key; never override or expose
        // a second rate next to a current (possibly deliberately hidden) government record.
        return Ok(rows.Where(x => x.Visible && !HasCurrentGovernmentReading(x.Key, rows, today)).ToList());
    }

    [Authorize(Roles = "Admin"), HttpGet("admin")]
    public async Task<IActionResult> Admin(CancellationToken ct) =>
        Ok(await db.DailyUtilityReadings.AsNoTracking().OrderBy(x => x.Key).ToListAsync(ct));

    [Authorize(Roles = "Admin"), HttpPut("admin/{key}")]
    public async Task<IActionResult> Save(string key, ReadingInput input, CancellationToken ct)
    {
        var utc = DateTime.UtcNow;
        if (!ValidInput(key, input, PakistanDate(utc)))
            return BadRequest(new { message = "Use a verified source HTTPS link, effective and expiry dates, valid value and (for pollen) an Islamabad station. Future dates are not allowed." });
        var row = await db.DailyUtilityReadings.FindAsync([key], ct);
        if (row is null)
        {
            row = new() { Key = key };
            db.DailyUtilityReadings.Add(row);
        }
        row.Value = input.Value;
        row.EffectiveOn = input.EffectiveOn;
        row.ValidThrough = input.ValidThrough;
        row.SourceName = input.SourceName.Trim();
        row.SourceUrl = input.SourceUrl.Trim();
        row.Station = string.IsNullOrWhiteSpace(input.Station) ? null : input.Station.Trim();
        row.Visible = input.Visible;
        row.AllowsAutomaticUpdates = false; // An explicit Admin save always takes precedence.
        row.VerifiedAtUtc = utc;
        await db.SaveChangesAsync(ct);
        return Ok(row);
    }

    [Authorize(Roles = "Admin"), HttpPost("admin/{key}/allow-automatic")]
    public async Task<IActionResult> AllowAutomatic(string key, CancellationToken ct)
    {
#if NEIGHBORHUB_STAGING && !NEIGHBORHUB_PRODUCTION
        if (!Keys.Contains(key)) return NotFound();
        var row = await db.DailyUtilityReadings.FindAsync([key], ct);
        if (row is null) return NotFound();
        // Keep the actual existing measurement and provenance unchanged until a verified sync arrives.
        row.AllowsAutomaticUpdates = true;
        await db.SaveChangesAsync(ct);
        return Ok(row);
#else
        return NotFound();
#endif
    }

    public sealed record ReadingInput(decimal Value, DateOnly EffectiveOn, DateOnly ValidThrough,
        [Required, MaxLength(200)] string SourceName, [Required, MaxLength(1000)] string SourceUrl,
        [MaxLength(120)] string? Station, bool Visible);
}
