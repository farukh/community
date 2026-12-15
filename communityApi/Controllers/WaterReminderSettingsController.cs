using System.ComponentModel.DataAnnotations;
using Community.Api.Data;
using Community.Api.Models.WaterSupply;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

public sealed record WaterReminderSettingsDto(
    int DayBeforeMinutes, string DayBeforeMessage, int SupplyDayMinutes, string SupplyDayMessage,
    int NoDefaultBlockMinutes, string NoDefaultBlockMessage)
{
    public static WaterReminderSettingsDto From(WaterReminderSettings row) =>
        new(row.DayBeforeMinutes, row.DayBeforeMessage, row.SupplyDayMinutes, row.SupplyDayMessage,
            row.NoDefaultBlockMinutes, row.NoDefaultBlockMessage);
}

public sealed record UpdateWaterReminderSettingsRequest(
    [Required, Range(0, 1439)] int? DayBeforeMinutes,
    [Required, StringLength(WaterReminderSettings.MaxMessageLength)] string DayBeforeMessage,
    [Required, Range(0, 1439)] int? SupplyDayMinutes,
    [Required, StringLength(WaterReminderSettings.MaxMessageLength)] string SupplyDayMessage,
    [Range(0, 1439)] int? NoDefaultBlockMinutes = null,
    [StringLength(WaterReminderSettings.MaxMessageLength)] string? NoDefaultBlockMessage = null)
    : IValidatableObject
{
    public IEnumerable<ValidationResult> Validate(ValidationContext validationContext)
    {
        // Older web clients omit both values. Preserve the saved pair.
        if (NoDefaultBlockMinutes is null && NoDefaultBlockMessage is null)
            yield break;

        if (NoDefaultBlockMinutes is null || string.IsNullOrWhiteSpace(NoDefaultBlockMessage))
            yield return new ValidationResult(
                "Provide both a time and message for the no-default-block reminder.",
                [nameof(NoDefaultBlockMinutes), nameof(NoDefaultBlockMessage)]);
        else if (NoDefaultBlockMessage.Contains("{block}", StringComparison.OrdinalIgnoreCase))
            yield return new ValidationResult(
                "The no-default-block reminder cannot include {block}.",
                [nameof(NoDefaultBlockMessage)]);
    }
}

[ApiController]
public sealed class WaterReminderSettingsController(ApplicationDbContext db) : ControllerBase
{
    [HttpGet("api/water-supply/reminder-settings")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<ActionResult<WaterReminderSettingsDto>> Get(CancellationToken ct)
    {
        var row = await db.WaterReminderSettings.AsNoTracking()
            .SingleOrDefaultAsync(x => x.Id == WaterReminderSettings.SingletonId, ct);
        return Ok(WaterReminderSettingsDto.From(row ?? new WaterReminderSettings()));
    }

    [Authorize(Roles = "Admin")]
    [HttpPut("api/admin/water-supply/reminder-settings")]
    public async Task<ActionResult<WaterReminderSettingsDto>> Put(
        UpdateWaterReminderSettingsRequest request, CancellationToken ct)
    {
        var row = await db.WaterReminderSettings
            .SingleAsync(x => x.Id == WaterReminderSettings.SingletonId, ct);
        row.DayBeforeMinutes = request.DayBeforeMinutes!.Value;
        row.DayBeforeMessage = request.DayBeforeMessage.Trim();
        row.SupplyDayMinutes = request.SupplyDayMinutes!.Value;
        row.SupplyDayMessage = request.SupplyDayMessage.Trim();
        if (request.NoDefaultBlockMinutes is { } minutes && request.NoDefaultBlockMessage is { } message)
        {
            row.NoDefaultBlockMinutes = minutes;
            row.NoDefaultBlockMessage = message.Trim();
        }
        await db.SaveChangesAsync(ct);
        return Ok(WaterReminderSettingsDto.From(row));
    }
}
