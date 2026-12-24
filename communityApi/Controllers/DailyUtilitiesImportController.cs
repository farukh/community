using System.Data;
using System.Security.Cryptography;
using System.Text;
using Community.Api.Data;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

[ApiController, Route("api/daily-utilities/staging-import")]
public sealed class DailyUtilitiesImportController(ApplicationDbContext db, IConfiguration configuration) : ControllerBase
{
    const string OgRa = "OGRA (official publication)";
    const string Pmd = "PMD (official station reading)";
    public sealed record Entry(string Key, DailyUtilitiesController.ReadingInput Reading);
    public sealed record Batch(Entry[] Entries, bool DryRun = true);

    public static bool ValidOfficialEntry(Entry entry, DateOnly today)
    {
        if (entry?.Reading is null) return false;
        var x = entry.Reading;
        if (!DailyUtilitiesController.ValidInput(entry.Key, x, today) || !x.Visible ||
            !Uri.TryCreate(x.SourceUrl, UriKind.Absolute, out var url) ||
            url.Scheme != "https" || !url.IsDefaultPort || !string.IsNullOrEmpty(url.UserInfo))
            return false;
        if (entry.Key == "pollen_islamabad")
            return x.SourceName == Pmd && url.Host == "rnd.pmd.gov.pk" &&
                url.AbsolutePath == "/new/index.php" && x.Station == "H-8, Islamabad" &&
                x.EffectiveOn == today && x.ValidThrough == today;
        if (x.SourceName != OgRa || url.Host is not ("price.ogra.org.pk" or "www.ogra.org.pk" or "ogra.org.pk"))
            return false;
        if (url.Host == "price.ogra.org.pk")
        {
            if (!url.AbsolutePath.EndsWith("/download", StringComparison.Ordinal)) return false;
        }
        else if (!url.AbsolutePath.StartsWith("/download/", StringComparison.Ordinal) &&
                 !url.AbsolutePath.StartsWith("/index.php/download/", StringComparison.Ordinal)) return false;

        if (entry.Key.EndsWith("_ex_depot")) return x.EffectiveOn == today && x.ValidThrough == today;
        return x.EffectiveOn == new DateOnly(today.Year, today.Month, 1) &&
            x.ValidThrough == new DateOnly(today.Year, today.Month, DateTime.DaysInMonth(today.Year, today.Month));
    }

    // Transaction prevents an automatic write racing past a manual override.
    public static async Task<Dictionary<string,string>> ApplyAsync(ApplicationDbContext database, Batch batch,
        DateTime utc, CancellationToken ct)
    {
        var today = DailyUtilitiesController.PakistanDate(utc);
        if (batch.Entries is null || batch.Entries.Length > 5 ||
            batch.Entries.Any(e => !ValidOfficialEntry(e, today)) ||
            batch.Entries.Select(e => e.Key).Distinct().Count() != batch.Entries.Length)
            throw new ArgumentException("Unverified, duplicate or stale reading.");
        await using var tx = await database.Database.BeginTransactionAsync(IsolationLevel.Serializable, ct);
        var result = new Dictionary<string,string>();
        foreach (var entry in batch.Entries.OrderBy(e=>e.Key))
        {
            var row = await database.DailyUtilityReadings.FindAsync([entry.Key], ct);
            var x = entry.Reading;
            // A hidden manual reading is also an override until its expiry.
            if (row != null && !row.AllowsAutomaticUpdates && row.ValidThrough >= today)
            { result[entry.Key] = "manual-override"; continue; }
            if (row != null && row.EffectiveOn > x.EffectiveOn)
            { result[entry.Key] = "older-than-stored"; continue; }
            if (row != null && row.AllowsAutomaticUpdates && row.Value == x.Value &&
                row.EffectiveOn == x.EffectiveOn && row.ValidThrough == x.ValidThrough &&
                row.SourceUrl == x.SourceUrl && row.Visible)
            { result[entry.Key] = "unchanged"; continue; }
            result[entry.Key] = batch.DryRun ? "would-update" : "updated";
            if (batch.DryRun) continue;
            if (row == null)
            {
                row = new DailyUtilityReading { Key = entry.Key };
                database.DailyUtilityReadings.Add(row);
            }
            row.Value = x.Value;
            row.EffectiveOn = x.EffectiveOn;
            row.ValidThrough = x.ValidThrough;
            row.SourceName = x.SourceName;
            row.SourceUrl = x.SourceUrl;
            row.Station = x.Station;
            row.Visible = true;
            row.VerifiedAtUtc = utc;
            row.AllowsAutomaticUpdates = true;
        }
        if (!batch.DryRun) await database.SaveChangesAsync(ct);
        await tx.CommitAsync(ct);
        return result;
    }

    [AllowAnonymous, HttpPost]
    public async Task<IActionResult> Import(Batch batch, CancellationToken ct)
    {
#if NEIGHBORHUB_STAGING
        var expected = configuration["DailyUtilityImport:Token"];
        var provided = Request.Headers["X-Daily-Utilities-Token"].ToString();
        if (string.IsNullOrWhiteSpace(expected) || expected.Length < 32) return NotFound();
        if (provided.Length > 512 || !CryptographicOperations.FixedTimeEquals(
            SHA256.HashData(Encoding.UTF8.GetBytes(expected)),
            SHA256.HashData(Encoding.UTF8.GetBytes(provided)))) return Unauthorized();
        try { return Ok(await ApplyAsync(db, batch, DateTime.UtcNow, ct)); }
        catch (ArgumentException) { return BadRequest(new { message = "Unverified, duplicate or stale reading." }); }
#else
        // Never expose the automation endpoint in production or an unguarded API artifact.
        return NotFound();
#endif
    }
}
