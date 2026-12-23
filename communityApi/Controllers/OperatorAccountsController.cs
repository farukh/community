using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Community.Api.Data;
using AdminAccount = Community.Api.Models.Admin;
using Community.Api.Services;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;
[ApiController]
[Authorize]
[Route("api/admin/operator-accounts")]
public sealed class OperatorAccountsController(ApplicationDbContext db, IPasswordHasher<AdminAccount> hasher) : ControllerBase
{
    [HttpGet("me")]
    public IActionResult Me() => Ok(new { role = User.FindFirstValue(ClaimTypes.Role), scope = User.FindFirstValue("nh_scope") ?? "" });

    [HttpGet, Authorize(Roles = "Admin")]
    public async Task<IActionResult> List(CancellationToken ct) => Ok(await db.Admins.AsNoTracking().Where(x => x.Role != "Admin")
        .Select(x => new { x.Id, x.Email, x.Role, x.Scope, x.IsActive }).ToListAsync(ct));

    [HttpGet("audit"), Authorize(Roles = "Admin")]
    public async Task<IActionResult> Audit(CancellationToken ct) =>
        Ok(await db.OperatorAudits.AsNoTracking().OrderByDescending(x => x.Id).Take(100).ToListAsync(ct));

    [HttpPost, Authorize(Roles = "Admin")]
    public async Task<IActionResult> Create(CreateOperator input, CancellationToken ct)
    {
        if (!OperatorAccess.ValidAssignment(input.Role, input.Scope))
            return BadRequest(new { message = "Invalid role or assignment." });
        var email = AdminAccount.NormalizeEmail(input.Email);
        if (await db.Admins.AnyAsync(x => x.Email == email, ct)) return Conflict(new { message = "Account already exists." });
        var account = new AdminAccount { Email = email, PasswordHash = "", Role = input.Role, Scope = input.Scope };
        account.PasswordHash = hasher.HashPassword(account, input.Password);
        db.Admins.Add(account);
        db.OperatorAudits.Add(OperatorAccess.Audit(User, "operator.create", email[..Math.Min(100,email.Length)]));
        try { await db.SaveChangesAsync(ct); } catch(DbUpdateException) { return Conflict(new { message = "Account could not be created." }); }
        return Ok(new { account.Id, account.Email, account.Role, account.Scope, account.IsActive });
    }

    [HttpPut("{id:int}"), Authorize(Roles = "Admin")]
    public async Task<IActionResult> Update(int id, UpdateOperator input, CancellationToken ct)
    {
        var account = await db.Admins.SingleOrDefaultAsync(x => x.Id == id && x.Role != "Admin", ct);
        if (account is null) return NotFound();
        if (!OperatorAccess.ValidAssignment(input.Role, input.Scope))
            return BadRequest(new { message = "Invalid role or assignment." });
        account.Role = input.Role; account.Scope = input.Scope; account.IsActive = input.IsActive;
        account.SessionVersion++;
        if (!string.IsNullOrEmpty(input.Password)) account.PasswordHash = hasher.HashPassword(account, input.Password);
        db.OperatorAudits.Add(OperatorAccess.Audit(User, "operator.update", id.ToString()));
        try { await db.SaveChangesAsync(ct); } catch (DbUpdateConcurrencyException) { return Conflict(new { message = "Account changed. Refresh and retry." }); }
        return NoContent();
    }
}
public sealed record CreateOperator([Required, EmailAddress, MaxLength(256)] string Email,
    [Required, StringLength(128, MinimumLength=12)] string Password,
    [Required, MaxLength(32)] string Role, [MaxLength(32)] string Scope = "");
public sealed record UpdateOperator([Required, MaxLength(32)] string Role, bool IsActive,
    [MaxLength(32)] string Scope = "", [StringLength(128, MinimumLength=12)] string? Password = null);
