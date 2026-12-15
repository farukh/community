using System.ComponentModel.DataAnnotations;
using Community.Api.Data;
using Community.Api.Models.WaterSupply;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

public sealed record WaterReminderSettingsDto(
    int DayBeforeMinutes, string DayBeforeMessage, int SupplyDayMinutes, string SupplyDayMessage)
{
    public static WaterReminderSettingsDto From(WaterReminderSettings row) =>
        new(row.DayBeforeMinutes, row.DayBeforeMessage, row.SupplyDayMinutes, row.SupplyDayMessage);
}

public sealed record UpdateWaterReminderSettingsRequest(
    [Required, Range(0, 1439)] int? DayBeforeMinutes,
    [Required, StringLength(WaterReminderSettings.MaxMessageLength)] string DayBeforeMessage,
    [Required, Range(0, 1439)] int? SupplyDayMinutes,
    [Required, StringLength(WaterReminderSettings.MaxMessageLength)] string SupplyDayMessage);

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
        await db.SaveChangesAsync(ct);
        return Ok(WaterReminderSettingsDto.From(row));
    }
}
