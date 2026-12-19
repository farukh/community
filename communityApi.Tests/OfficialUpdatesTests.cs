using Community.Api.Controllers;
using Community.Api.Data;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Xunit;

namespace Community.Api.Tests;

public class OfficialUpdatesTests
{
    [Fact]
    public async Task Public_feed_hides_drafts_expired_and_disabled_notices()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = new ApplicationDbContext(
            new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        var ct = CancellationToken.None;
        var controller = new OfficialUpdatesController(db, TimeProvider.System);
        var sample = new OfficialUpdatesController.NoticeInput(
            "Staging test notice", "Maintenance", "Test office", "Test content", false, null);
        var id = Guid.NewGuid();
        Assert.IsType<OkObjectResult>(await controller.Save(id, sample, ct));
        Assert.Empty(Public(await controller.Public(ct)));

        var sections = new CommunityServicesController(db);
        await sections.SaveSection("official_updates", new("Official Updates", "open", null, null, null, 0, []), ct);
        Assert.Empty(Public(await controller.Public(ct)));
        Assert.IsType<OkObjectResult>(await controller.Save(id, sample with { Published = true }, ct));
        Assert.Single(Public(await controller.Public(ct)));

        db.OfficialNotices.Add(new OfficialNotice
        {
            Id = Guid.NewGuid(), Title = "Expired", Category = "Utilities",
            Source = "Test office", Body = "Old content",
            PublishedAt = DateTime.UtcNow.AddDays(-2), ExpiresAt = DateTime.UtcNow.AddDays(-1)
        });
        await db.SaveChangesAsync(ct);
        Assert.Single(Public(await controller.Public(ct)));
        await sections.SaveSection("official_updates", new("Official Updates", "hidden", null, null, null, 0, []), ct);
        Assert.Empty(Public(await controller.Public(ct)));
    }

    [Fact]
    public void SqlServer_snapshot_matches_and_the_migration_only_adds_the_notice_table()
    {
        using var db = new ApplicationDbContext(
            new DbContextOptionsBuilder<ApplicationDbContext>()
                .UseSqlServer("Server=localhost;Database=NeighborHubModelOnly;Integrated Security=true")
                .Options);
        Assert.False(db.Database.HasPendingModelChanges());
        var migrations = db.Database.GetMigrations().ToArray();
        var noticeMigration = Array.IndexOf(migrations, "20261219040000_OfficialUpdates");
        Assert.True(noticeMigration > 0);
        Assert.Equal("20261219050000_AddHomeSponsorCreative", migrations[noticeMigration + 1]);
        Assert.Equal("20261219140000_AddHomeSponsorReporting", migrations[noticeMigration + 2]);
        var migrator = db.GetService<IMigrator>();
        var sql = migrator.GenerateScript(migrations[noticeMigration - 1], migrations[noticeMigration]);
        var stagingDelta = migrator.GenerateScript(
            "20261219050000_AddHomeSponsorCreative", "20261219140000_AddHomeSponsorReporting");
        Assert.Contains("CREATE TABLE [HomeSponsorDays]", stagingDelta);
        Assert.DoesNotContain("OfficialNotices", stagingDelta);
        Assert.DoesNotContain("ALTER TABLE", stagingDelta);
        Assert.DoesNotContain("DROP", stagingDelta);
        Assert.Contains("CREATE TABLE [OfficialNotices]", sql);
        Assert.False(sql.Contains("DROP TABLE", StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public void All_management_actions_require_admin()
    {
        foreach (var action in new[] { "Admin", "Create", "Save" })
            Assert.Equal("Admin", Assert.Single(typeof(OfficialUpdatesController).GetMethod(action)!
                .GetCustomAttributes(typeof(AuthorizeAttribute), false).Cast<AuthorizeAttribute>()).Roles);
    }

    private static IEnumerable<object> Public(IActionResult result) =>
        Assert.IsAssignableFrom<IEnumerable<object>>(Assert.IsType<OkObjectResult>(result).Value);
}
