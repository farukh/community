using System.Text.Json;
using Community.Api.Controllers;
using Community.Api.Data;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Community.Api.Tests;

public class CommunityServicesTests
{
    [Fact]
    public async Task Shared_contact_updates_both_sections_and_hidden_content_is_not_public()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = new ApplicationDbContext(
            new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        var ct = CancellationToken.None;
        var controller = new CommunityServicesController(db);
        var id = Guid.NewGuid();
        var input = new CommunityServicesController.ContactInput(
            "Maintenance", "Call office", "051 000 0000", null, null, null, null, null);
        Assert.IsType<OkObjectResult>(await controller.SaveContact(id, input, ct));
        foreach (var key in new[] { "water_supply", "shuttle" })
            Assert.IsType<NoContentResult>(await controller.SaveSection(key,
                new(key, "open", null, null, null, 0, [id]), ct));
        Assert.IsType<OkObjectResult>(await controller.SaveContact(id, input with { Name = "Updated office" }, ct));
        Assert.IsType<NoContentResult>(await controller.SaveSection("gym",
            new("Gym", "hidden", "Private notice", null, null, 0, [id]), ct));

        using var json = JsonDocument.Parse(JsonSerializer.Serialize(
            Assert.IsType<OkObjectResult>(await controller.Public(ct)).Value,
            new JsonSerializerOptions(JsonSerializerDefaults.Web)));
        var sections = json.RootElement.EnumerateArray().ToDictionary(s => s.GetProperty("key").GetString()!);
        foreach (var key in new[] { "water_supply", "shuttle" })
            Assert.Equal("Updated office", Assert.Single(sections[key].GetProperty("contacts").EnumerateArray())
                .GetProperty("name").GetString());
        Assert.Equal("hidden", sections["gym"].GetProperty("status").GetString());
        Assert.Equal(JsonValueKind.Null, sections["gym"].GetProperty("notice").ValueKind);
        Assert.Empty(sections["gym"].GetProperty("contacts").EnumerateArray());
        Assert.False(sections.ContainsKey("local_rides"));
        Assert.IsType<BadRequestObjectResult>(await controller.SaveSection("water_supply",
            new("Water", "hidden", null, null, null, 0, []), ct));
        Assert.IsType<BadRequestObjectResult>(await controller.SaveSection("local_rides",
            new("Rides", "open", null, null, null, 0, [Guid.NewGuid()]), ct));

        foreach (var action in new[] { "SaveContact", "CreateContact", "SaveSection", "Admin" })
            Assert.Equal("Admin", Assert.Single(typeof(CommunityServicesController).GetMethod(action)!
                .GetCustomAttributes(typeof(AuthorizeAttribute), false).Cast<AuthorizeAttribute>()).Roles);
    }

    [Fact]
    public async Task Only_local_rides_can_use_an_eligible_sponsorship_category()
    {
        await using var connection = new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db = new ApplicationDbContext(
            new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        db.ContactCategories.Add(new ContactCategory { Code = "rides", Name = "Ride Operators",
            NormalizedName = "RIDE OPERATORS", AllowPromotions = true });
        await db.SaveChangesAsync();
        var controller = new CommunityServicesController(db);
        var ct = CancellationToken.None;
        var input = new CommunityServicesController.SectionInput(
            "Rides", "open", null, null, null, 0, [], "rides");
        Assert.IsType<BadRequestObjectResult>(await controller.SaveSection("gym", input, ct));
        Assert.IsType<NoContentResult>(await controller.SaveSection("local_rides", input, ct));

        async Task<string?> PublicCategory()
        {
            using var json = JsonDocument.Parse(JsonSerializer.Serialize(
                Assert.IsType<OkObjectResult>(await controller.Public(ct)).Value,
                new JsonSerializerOptions(JsonSerializerDefaults.Web)));
            return json.RootElement.EnumerateArray().Single(x =>
                x.GetProperty("key").GetString() == "local_rides").GetProperty("featuredCategoryCode").GetString();
        }

        Assert.Equal("rides", await PublicCategory());
        (await db.ContactCategories.SingleAsync()).AllowPromotions = false;
        await db.SaveChangesAsync();
        Assert.Null(await PublicCategory());
    }

    [Theory]
    [InlineData("https://maps.google.com/route", true)]
    [InlineData("http://maps.google.com/route", false)]
    [InlineData("https://127.0.0.1/route", false)]
    [InlineData("https://example.localhost/route", false)]
    [InlineData("https://person@example.com/route", false)]
    [InlineData("javascript:alert(1)", false)]
    public void Restricts_public_links(string url, bool expected)
        => Assert.Equal(expected, CommunityServicesController.ValidPublicLink(url));
}
