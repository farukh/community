using System.Reflection;
using Community.Api.Controllers;
using Community.Api.Data;
using Community.Api.Models.WaterSupply;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Community.Api.Tests;

public sealed class WaterReminderSettingsTests
{
    [Fact]
    public async Task Saves_and_reads_both_reminders()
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

        await controller.Put(new(1175, " Tomorrow: {block} ", 495, "Today: {block}"), default);
        db.ChangeTracker.Clear();
        var updated = Assert.IsType<WaterReminderSettingsDto>(
            Assert.IsType<OkObjectResult>((await controller.Get(default)).Result).Value);
        Assert.Equal(new WaterReminderSettingsDto(1175, "Tomorrow: {block}", 495, "Today: {block}"), updated);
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
    public void Updating_settings_requires_admin()
    {
        var method = typeof(WaterReminderSettingsController).GetMethod(nameof(WaterReminderSettingsController.Put))!;
        Assert.Equal("Admin", method.GetCustomAttribute<AuthorizeAttribute>()?.Roles);
    }
}
