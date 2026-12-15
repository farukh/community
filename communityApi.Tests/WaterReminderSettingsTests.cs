using System.Reflection;
using Community.Api.Controllers;
using Community.Api.Data;
using Community.Api.Models.WaterSupply;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;
using Xunit;

namespace Community.Api.Tests;

public sealed class WaterReminderSettingsTests
{
    [Fact]
    public async Task Saves_all_three_and_legacy_put_preserves_the_generic_reminder()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        var options = new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseSqlite(connection).Options;
        await using var db = new ApplicationDbContext(options);
        await db.Database.EnsureCreatedAsync();
        db.WaterReminderSettings.Add(new WaterReminderSettings());
        await db.SaveChangesAsync();
        var controller = new WaterReminderSettingsController(db);

        var defaults = Assert.IsType<WaterReminderSettingsDto>(
            Assert.IsType<OkObjectResult>((await controller.Get(default)).Result).Value);
        Assert.Equal(1200, defaults.DayBeforeMinutes);
        Assert.Equal(420, defaults.SupplyDayMinutes);

        Assert.Equal(600, defaults.NoDefaultBlockMinutes);
        Assert.Equal("Water supply kab ani hay? Check in App…", defaults.NoDefaultBlockMessage);

        await controller.Put(new(1175, " Tomorrow: {block} ", 495, "Today: {block}",
            675, " Check your water calendar "), default);
        db.ChangeTracker.Clear();
        await controller.Put(new(1176, " Tomorrow: {block} ", 496, "Today: {block}"), default);
        db.ChangeTracker.Clear();
        var updated = Assert.IsType<WaterReminderSettingsDto>(
            Assert.IsType<OkObjectResult>((await controller.Get(default)).Result).Value);
        Assert.Equal(new WaterReminderSettingsDto(1176, "Tomorrow: {block}", 496, "Today: {block}",
            675, "Check your water calendar"), updated);
    }

    [Fact]
    public void Sql_server_model_matches_the_migration_snapshot()
    {
        var options = new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseSqlServer("Server=127.0.0.1;Database=ModelOnly;Integrated Security=true")
            .Options;
        using var db = new ApplicationDbContext(options);
        Assert.False(db.Database.HasPendingModelChanges());
    }

    [Fact]
    public void Sql_server_upgrade_adds_generic_defaults_without_recreating_the_table()
    {
        var options = new DbContextOptionsBuilder<ApplicationDbContext>()
            .UseSqlServer("Server=127.0.0.1;Database=ModelOnly;Integrated Security=true")
            .Options;
        using var db = new ApplicationDbContext(options);
        var sql = db.GetService<IMigrator>().GenerateScript(
            "20261215120200_AddWaterReminderSettings",
            "20261215213000_AddNoDefaultBlockWaterReminder");
        Assert.Contains("ALTER TABLE [WaterReminderSettings] ADD [NoDefaultBlockMinutes] int NOT NULL DEFAULT 600", sql);
        Assert.Contains("ADD [NoDefaultBlockMessage] nvarchar(180) NOT NULL DEFAULT", sql);
        Assert.Contains("Water supply kab ani hay? Check in App…", sql);
        Assert.DoesNotContain("DROP TABLE", sql);
    }

    [Fact]
    public void Updating_settings_requires_admin()
    {
        var method = typeof(WaterReminderSettingsController).GetMethod(nameof(WaterReminderSettingsController.Put))!;
        Assert.Equal("Admin", method.GetCustomAttribute<AuthorizeAttribute>()?.Roles);
    }
}
