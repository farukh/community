using System.ComponentModel.DataAnnotations;
using Community.Api.Data;
using Community.Api.Models;
using Community.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using System.Security.Claims;

namespace Community.Api.Controllers;
[ApiController]
[Route("api/filtration-readings")]
public sealed class FiltrationController(ApplicationDbContext db) : ControllerBase
{
    [HttpGet]
    public async Task<IActionResult> History(CancellationToken ct)
    {
        // Keep the latest entry of both types even when many newer handheld tests exist.
        var rows = db.FiltrationReadings.AsNoTracking().Where(x => x.Site == "lilly-a");
        var handheld = await rows.Where(x => x.Kind == "handheld").OrderByDescending(x => x.SampleTimeUtc).Take(50).ToListAsync(ct);
        var lab = await rows.Where(x => x.Kind == "lab").OrderByDescending(x => x.SampleTimeUtc).Take(50).ToListAsync(ct);
        return Ok(handheld.Concat(lab).OrderByDescending(x => x.SampleTimeUtc).Select(x => new {
            x.Id,x.Site,x.Kind,x.SampleTimeUtc,x.TdsPpm,x.Source,x.Notes,x.RecordedAtUtc }));
    }

    [HttpPost, Authorize(Roles = "Admin,Manager,FiltrationOperator")]
    public async Task<IActionResult> Record(ReadingInput input, CancellationToken ct)
    {
        if (!OperatorAccess.CanManage(User,"FiltrationOperator","lilly-a")) return Forbid();
        if (input.Kind == "lab" && !(User.IsInRole("Admin") || User.IsInRole("Manager"))) return Forbid();
        if (input.Kind is not ("handheld" or "lab") ||
            input.SampleTimeUtc > DateTime.UtcNow.AddMinutes(1) ||
            input.SampleTimeUtc < new DateTime(2000,1,1,0,0,0,DateTimeKind.Utc) ||
            input.SampleTimeUtc.Kind != DateTimeKind.Utc || string.IsNullOrWhiteSpace(input.Source) ||
            (input.Kind == "handheld" && input.TdsPpm is null) ||
            (input.Kind == "lab" && string.IsNullOrWhiteSpace(input.Notes)))
            return BadRequest(new { message = "Enter an actual dated reading and source; lab entries require report details." });
        var row = new FiltrationReading { Site = "lilly-a", Kind = input.Kind, SampleTimeUtc = input.SampleTimeUtc,
            TdsPpm = input.TdsPpm, Source = input.Source.Trim(), Notes = input.Notes?.Trim() ?? "", RecordedBy = OperatorAccess.Actor(User) };
        db.FiltrationReadings.Add(row); db.OperatorAudits.Add(OperatorAccess.Audit(User, "filtration.record", input.Kind + ":lilly-a"));
        await db.SaveChangesAsync(ct); return Ok(new { row.Id });
    }
    [HttpDelete("{id:int}"), Authorize(Roles = "Admin,Manager")]
    public async Task<IActionResult> Delete(int id, CancellationToken ct)
    {
        var item=await db.FiltrationReadings.SingleOrDefaultAsync(x=>x.Id==id && x.Site=="lilly-a",ct);
        if(item is null)return NotFound();
        db.FiltrationReadings.Remove(item); db.OperatorAudits.Add(OperatorAccess.Audit(User,"filtration.withdraw",id.ToString()));
        await db.SaveChangesAsync(ct); return NoContent();
    }
}
public sealed record ReadingInput([Required] string Kind, DateTime SampleTimeUtc,
    [Range(typeof(decimal),"0","100000")] decimal? TdsPpm,
    [Required, MaxLength(150)] string Source, [MaxLength(500)] string? Notes);
