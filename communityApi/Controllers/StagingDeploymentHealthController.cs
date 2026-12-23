#if NEIGHBORHUB_STAGING
using System.Security.Cryptography;
using System.Text;
using Community.Api.Data;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

/// <summary>Staging-only deployment health. Exposes no configuration or resident data.</summary>
[ApiController]
public sealed class StagingDeploymentHealthController(ApplicationDbContext db) : ControllerBase
{
    [HttpGet("api/staging/deployment-health")]
    [ResponseCache(NoStore = true, Location = ResponseCacheLocation.None)]
    public async Task<IActionResult> Get(CancellationToken ct)
    {
        var applied = (await db.Database.GetAppliedMigrationsAsync(ct)).Order(StringComparer.Ordinal).ToArray();
        var expected = db.Database.GetMigrations().Order(StringComparer.Ordinal).ToArray();
        var digest = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(string.Join("\n", applied)))).ToLowerInvariant();
        var ready = expected.SequenceEqual(applied);
        return StatusCode(ready ? 200 : 503, new { ready, migrationFingerprint = digest });
    }
}
#endif
