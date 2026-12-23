using Community.Api.DTOs.WaterSupply;
using Community.Api.Data;
using Community.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;

namespace Community.Api.Controllers.Admin;

[ApiController]
[Route("api/admin/water-supply")]
[Authorize(Roles = "Admin,Manager,WaterOperator")]
public sealed class AdminWaterSupplyController(
    WaterSupplyService service, ApplicationDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<ActionResult<WaterSupplyMonthDto>> GetMonth(
        [FromQuery] string societyId,
        [FromQuery] int year,
        [FromQuery] int month,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(societyId))
            return BadRequest(new { message = "societyId is required." });

        if (year is < 2020 or > 2100 || month is < 1 or > 12)
            return BadRequest(new { message = "Invalid year or month." });

        if (!OperatorAccess.CanManage(User, "WaterOperator", societyId)) return Forbid();
        var result = await service.GetMonthAsync(
            societyId, year, month, includeDraft: true, ct);

        if (result is null)
        {
            return NotFound(new {
                message = "Unknown society. Use oleander or lilly."
            });
        }

        // Always 200 for admin: missing calendars return an empty editable shell.
        return Ok(result);
    }

    [HttpPut]
    public async Task<IActionResult> SaveDraft(
        [FromQuery] string societyId,
        [FromQuery] int year,
        [FromQuery] int month,
        [FromBody] SaveWaterSupplyMonthRequest request,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(societyId))
            return BadRequest(new { message = "societyId is required." });

        if (!OperatorAccess.CanManage(User, "WaterOperator", societyId)) return Forbid();
        if (!string.Equals(societyId, request.SocietyId, StringComparison.OrdinalIgnoreCase) ||
            year != request.Year ||
            month != request.Month)
        {
            return BadRequest(new {
                message = "Query societyId/year/month must match the request body."
            });
        }

        try
        {
            await service.SaveDraftAsync(request, ct);
            db.OperatorAudits.Add(OperatorAccess.Audit(User, "water.draft", $"{societyId}:{year}-{month}"));
            await db.SaveChangesAsync(ct);
            return NoContent();
        }
        catch (InvalidOperationException ex)
        {
            return Conflict(new { message = ex.Message });
        }
    }

    [HttpPost("publish")]
    public async Task<IActionResult> Publish(
        [FromBody] PublishWaterSupplyMonthRequest request,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(request.SocietyId))
            return BadRequest(new { message = "SocietyId is required." });

        if (!OperatorAccess.CanManage(User, "WaterOperator", request.SocietyId)) return Forbid();
        try
        {
            var published = await service.PublishAsync(
                request.SocietyId, request.Year, request.Month, ct);

            if (published) { db.OperatorAudits.Add(OperatorAccess.Audit(User,"water.publish",$"{request.SocietyId}:{request.Year}-{request.Month}")); await db.SaveChangesAsync(ct); }
            return published
                ? NoContent()
                : NotFound(new { message = "Save a draft before publishing." });
        }
        catch (InvalidOperationException ex)
        {
            return Conflict(new { message = ex.Message });
        }
    }

    [HttpPost("unpublish")]
    public async Task<IActionResult> Unpublish(
        [FromBody] PublishWaterSupplyMonthRequest request,
        CancellationToken ct)
    {
        if (string.IsNullOrWhiteSpace(request.SocietyId))
            return BadRequest(new { message = "SocietyId is required." });

        if (!OperatorAccess.CanManage(User, "WaterOperator", request.SocietyId)) return Forbid();
        var changed = await service.UnpublishAsync(
            request.SocietyId, request.Year, request.Month, ct);

        if (changed) { db.OperatorAudits.Add(OperatorAccess.Audit(User,"water.unpublish",$"{request.SocietyId}:{request.Year}-{request.Month}")); await db.SaveChangesAsync(ct); }
        return changed
            ? NoContent()
            : NotFound(new { message = "Schedule not found." });
    }
}

