using System.Security.Claims;
using Community.Api.Data;
using Community.Api.Models;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Services;
public static class OperatorAccess
{
    public static bool ValidAssignment(string role, string scope) => role switch
    {
        "Manager" => scope == "",
        "NamazOperator" => scope == "lilly-masjid",
        "WaterOperator" => scope is "lilly" or "oleander",
        "FiltrationOperator" => scope == "lilly-a",
        "ShuttleOperator" => scope == "shuttle-1",
        _ => false
    };

    public static bool CanManage(ClaimsPrincipal user, string role, string scope) =>
        user.IsInRole("Admin") || user.IsInRole("Manager") ||
        (user.IsInRole(role) && ValidAssignment(role, scope) &&
         string.Equals(user.FindFirstValue("nh_scope"), scope, StringComparison.Ordinal));

    public static int Actor(ClaimsPrincipal user) =>
        int.Parse(user.FindFirstValue(ClaimTypes.NameIdentifier)!);

    public static OperatorAudit Audit(ClaimsPrincipal user, string action, string target) =>
        new() { ActorId = Actor(user), Action = action, Target = target };

    public static bool MatchesSession(Admin account, ClaimsPrincipal user)
    {
        if (!account.IsActive || !user.IsInRole(account.Role)) return false;
        var version = user.FindFirstValue("nh_version");
        if (version is null) return account.Role == "Admin" && account.SessionVersion == 0;
        return int.TryParse(version, out var n) && n == account.SessionVersion &&
            string.Equals(user.FindFirstValue("nh_scope"), account.Scope, StringComparison.Ordinal);
    }

    public static async Task ValidateSessionAsync(TokenValidatedContext context)
    {
        var principal = context.Principal!;
        if (!int.TryParse(principal.FindFirstValue(ClaimTypes.NameIdentifier), out var id))
        { context.Fail("Invalid session."); return; }
        var db = context.HttpContext.RequestServices.GetRequiredService<ApplicationDbContext>();
        var account = await db.Admins.AsNoTracking().SingleOrDefaultAsync(x => x.Id == id,
            context.HttpContext.RequestAborted);
        if (account is null || !MatchesSession(account, principal)) context.Fail("Invalid session.");
    }
}
