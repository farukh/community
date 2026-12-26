using Community.Api.Data;
using Community.Api.Models;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Xunit;

namespace Community.Api.Tests;

public sealed class StagingBatchMigrationTests
{
    [Fact]
    public async Task SqlServer_upgrade_preserves_existing_admin_notices_and_adds_only_expected_schema()
    {
        var password = Environment.GetEnvironmentVariable("NH_SQL_RETENTION_TEST_PASSWORD");
        // The disposable SQL Server workflow supplies this variable. Never use a hosting connection.
        if (string.IsNullOrEmpty(password)) return;
        var sql = new SqlConnectionStringBuilder
        {
            DataSource = "127.0.0.1,14330", InitialCatalog = "NeighborHubStagingTest_" + Guid.NewGuid().ToString("N"),
            UserID = "sa", Password = password, Encrypt = true, TrustServerCertificate = true, ConnectTimeout = 10
        };
        await using var db = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlServer(sql.ConnectionString).Options);
        const string previous = "20261219140000_AddHomeSponsorReporting";
        await db.GetService<IMigrator>().MigrateAsync(previous);
        var noticeId = Guid.NewGuid();
        await db.Database.ExecuteSqlInterpolatedAsync($"INSERT INTO Admins(Email,PasswordHash,IsActive,CreatedAtUtc) VALUES ({"owner@example.test"},{"synthetic-hash"},{true},{DateTime.UtcNow})");
        await db.Database.ExecuteSqlInterpolatedAsync($"INSERT INTO OfficialNotices(Id,Title,Category,Source,Body) VALUES ({noticeId},{"Existing test notice"},{"General"},{"Test office"},{"Original text"})");
        var pending = (await db.Database.GetPendingMigrationsAsync()).ToArray();
        Assert.Equal(new[] { "20261223091000_AddScopedOperatorsAndFiltration", "20261223092000_AddDailyUtilities", "20261224132000_AddDailyUtilitySyncProvenance", "20261224160000_AddPromotionCampaignDrafts", "20261226030000_AddPromotionTrial" }, pending);
        Assert.False(db.Database.HasPendingModelChanges());
        await db.GetService<IMigrator>().MigrateAsync("20261223092000_AddDailyUtilities");
        await db.Database.ExecuteSqlInterpolatedAsync($"INSERT INTO DailyUtilityReadings([Key],Value,EffectiveOn,ValidThrough,SourceName,SourceUrl,VerifiedAtUtc,Visible) VALUES ({"manual"},{100m},{new DateOnly(2026,12,24)},{new DateOnly(2026,12,24)},{"Manual"},{"https://example.test"}, {DateTime.UtcNow},{true})");
        await db.Database.MigrateAsync();
        Assert.False((await db.DailyUtilityReadings.SingleAsync(x=>x.Key=="manual")).AllowsAutomaticUpdates);
        await db.DailyUtilityReadings.Where(x=>x.Key=="manual").ExecuteDeleteAsync();
        Assert.Empty(await db.Database.GetPendingMigrationsAsync());
        var trial = await db.PromotionTrials.SingleAsync();
        Assert.Equal(1, trial.Id); Assert.Null(trial.DraftId); Assert.Null(trial.EndsAtUtc);
        var owner = await db.Admins.SingleAsync(a => a.Email == "owner@example.test");
        Assert.Equal("Admin",owner.Role); Assert.Equal("",owner.Scope); Assert.Equal(0,owner.SessionVersion); Assert.True(owner.IsActive);
        Assert.Equal("synthetic-hash",owner.PasswordHash);
        Assert.Equal("Original text",(await db.OfficialNotices.SingleAsync(x=>x.Id==noticeId)).Body);
        Assert.Empty(await db.FiltrationReadings.ToListAsync()); Assert.Empty(await db.OperatorAudits.ToListAsync()); Assert.Empty(await db.DailyUtilityReadings.ToListAsync());
        db.FiltrationReadings.Add(new FiltrationReading { Site = "lilly-a",Kind = "handheld",SampleTimeUtc=DateTime.UtcNow,TdsPpm=123,Source="Synthetic meter",RecordedBy=owner.Id });
        db.DailyUtilityReadings.Add(new DailyUtilityReading { Key="petrol", Value=100, EffectiveOn=new DateOnly(2026,12,23),ValidThrough=new DateOnly(2026,12,23),SourceName="Synthetic fixture",SourceUrl="https://example.test/",VerifiedAtUtc=DateTime.UtcNow,Visible=true });
        await db.SaveChangesAsync();
        Assert.Equal(123m,(await db.FiltrationReadings.SingleAsync()).TdsPpm);
        Assert.Equal(100m,(await db.DailyUtilityReadings.SingleAsync()).Value);
    }
}
