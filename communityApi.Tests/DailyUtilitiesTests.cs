using Community.Api.Controllers;
using Community.Api.Data;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Community.Api.Tests;

public class DailyUtilitiesTests
{
    [Fact]
    public void Pakistan_midnight_and_validation()
    {
        var today = new DateOnly(2026, 12, 23);
        Assert.Equal(today, DailyUtilitiesController.PakistanDate(new DateTime(2026, 12, 22, 19, 0, 0, DateTimeKind.Utc)));
        var fuel = new DailyUtilitiesController.ReadingInput(302, today, today, "OGRA", "https://www.ogra.org.pk", null, true);
        Assert.True(DailyUtilitiesController.ValidInput("petrol_ex_depot", fuel, today));
        Assert.False(DailyUtilitiesController.ValidInput("lpg_producer", fuel, today));
        Assert.False(DailyUtilitiesController.ValidInput("lpg_consumer_kg", fuel with { SourceUrl = "http://example.com" }, today));
        Assert.False(DailyUtilitiesController.ValidInput("pollen_islamabad", fuel, today));
        Assert.False(DailyUtilitiesController.ValidInput("pollen_islamabad", fuel with { Station = "H-8", ValidThrough = today.AddDays(1) }, today));
        Assert.True(DailyUtilitiesController.ValidInput("pollen_islamabad", fuel with { Station = "H-8", Value = 0 }, today));
        Assert.False(DailyUtilitiesController.ValidInput("hsd_ex_depot", fuel with { EffectiveOn = today.AddDays(1) }, today));
    }

    [Fact]
    public async Task Save_and_public_read_exclude_hidden_or_expired()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        var controller = new DailyUtilitiesController(db);
        var today = DailyUtilitiesController.PakistanDate(DateTime.UtcNow);
        var input = new DailyUtilitiesController.ReadingInput(302, today, today, "OGRA", "https://www.ogra.org.pk", null, true);
        Assert.IsType<OkObjectResult>(await controller.Save("petrol_ex_depot", input, default));
        Assert.IsType<OkObjectResult>(await controller.Save("hsd_ex_depot", input with { Visible = false }, default));
        Assert.IsType<OkObjectResult>(await controller.Save("lpg_consumer_kg", input with { EffectiveOn = today.AddDays(-1), ValidThrough = today.AddDays(-1) }, default));
        var rows = Assert.IsType<List<DailyUtilityReading>>(Assert.IsType<OkObjectResult>(await controller.Public(default)).Value);
        Assert.Equal("petrol_ex_depot", Assert.Single(rows).Key);
        foreach (var action in new[] { "Save", "Admin" })
            Assert.Equal("Admin", Assert.Single(typeof(DailyUtilitiesController).GetMethod(action)!.GetCustomAttributes(typeof(AuthorizeAttribute), false).Cast<AuthorizeAttribute>()).Roles);
    }
}
