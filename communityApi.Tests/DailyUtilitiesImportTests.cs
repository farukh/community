using Microsoft.Extensions.Configuration;
using Microsoft.AspNetCore.Mvc;
using Community.Api.Controllers;
using Community.Api.Data;
using Microsoft.Data.Sqlite;
using Microsoft.EntityFrameworkCore;
using Xunit;

namespace Community.Api.Tests;

public class DailyUtilitiesImportTests
{
    static readonly DateTime Now = new(2026,12,24,10,0,0,DateTimeKind.Utc);
    static readonly DateOnly Today = new(2026,12,24);
    static DailyUtilitiesImportController.Entry Fuel(decimal value=303m) => new("petrol_ex_depot",
        new(value,Today,Today,"OGRA (official publication)","https://price.ogra.org.pk/publication/1/download",null,true));

    [Fact]
    public void Reject_wrong_source_stale_and_monthly_expiry()
    {
        var e = Fuel();
        Assert.True(DailyUtilitiesImportController.ValidOfficialEntry(e,Today));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(e with { Reading=e.Reading with { SourceUrl="https://price.ogra.org.pk.evil/publication/1/download" } },Today));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(e,Today.AddDays(1)));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(e with { Key="lpg_consumer_kg" },Today));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(e with { Key="pollen_islamabad" },Today));
    }

    [Fact]
    public async Task Unguarded_or_production_import_is_not_found_even_with_configured_token()
    {
        var config = new ConfigurationBuilder().AddInMemoryCollection(new Dictionary<string,string?> {
            ["DailyUtilityImport:Token"] = new string('x', 64) }).Build();
        var controller = new DailyUtilitiesImportController(null!, config);
        Assert.IsType<NotFoundResult>(await controller.Import(new([Fuel()],false), default));
        Assert.IsType<NotFoundResult>(await new DailyUtilitiesController(null!).AllowAutomatic("petrol_ex_depot", default));
    }

    [Fact]
    public async Task Dryrun_and_manual_override_preserve_data()
    {
        await using var connection=new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db=new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        var e=Fuel();
        Assert.Equal("would-update",(await DailyUtilitiesImportController.ApplyAsync(db,new([e],true),Now,default))[e.Key]);
        Assert.Empty(await db.DailyUtilityReadings.ToListAsync());
        Assert.Equal("updated",(await DailyUtilitiesImportController.ApplyAsync(db,new([e],false),Now,default))[e.Key]);
        var row=await db.DailyUtilityReadings.SingleAsync();
        Assert.True(row.AllowsAutomaticUpdates);
        Assert.Equal("unchanged",(await DailyUtilitiesImportController.ApplyAsync(db,new([e],false),Now,default))[e.Key]);
        row.AllowsAutomaticUpdates=false; row.Visible=false; row.Value=42m; await db.SaveChangesAsync();
        Assert.Equal("manual-override",(await DailyUtilitiesImportController.ApplyAsync(db,new([Fuel(999m)],false),Now,default))[e.Key]);
        Assert.Equal(42m,row.Value);
        Assert.False(row.Visible);
        row.EffectiveOn=Today.AddDays(-1);row.ValidThrough=Today.AddDays(-1);await db.SaveChangesAsync();
        Assert.Equal("updated",(await DailyUtilitiesImportController.ApplyAsync(db,new([e],false),Now,default))[e.Key]);
        Assert.Equal(303m,row.Value);
    }
}
