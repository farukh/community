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

    static DailyUtilitiesImportController.Entry Pso(decimal value=303m) => new("petrol_pso_listed",
        new(value,Today,Today,DailyUtilitiesController.PsoSourceName,DailyUtilitiesController.PsoSourceUrl,null,true));
    [Fact]
    public void Supplier_price_and_new_pollen_source_do_not_masquerade_as_government_data()
    {
        var e = Pso();
        Assert.True(DailyUtilitiesImportController.ValidOfficialEntry(e,Today));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(e with { Key="petrol_ex_depot" },Today));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(e with { Reading=e.Reading with { SourceUrl="https://psopk.com.evil/en/fuels/fuel-prices" } },Today));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(e,Today.AddDays(1)));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(e with { Reading=e.Reading with { ValidThrough=Today.AddDays(1) } },Today));
        var pollen = new DailyUtilitiesImportController.Entry("pollen_islamabad",new(48,Today,Today,"PMD (official station reading)","https://weather.gov.pk/rnd/pollen-data","H-8, Islamabad",true));
        Assert.True(DailyUtilitiesImportController.ValidOfficialEntry(pollen,Today));
        Assert.False(DailyUtilitiesImportController.ValidOfficialEntry(pollen with { Reading=pollen.Reading with { Station="DHA Valley" } },Today));
    }
    
    [Fact]
    public async Task Pso_fallback_preserves_current_hidden_and_manual_government_readings()
    {
        await using var connection=new SqliteConnection("Data Source=:memory:");
        await connection.OpenAsync();
        await using var db=new ApplicationDbContext(new DbContextOptionsBuilder<ApplicationDbContext>().UseSqlite(connection).Options);
        await db.Database.EnsureCreatedAsync();
        var e=Fuel();
        await DailyUtilitiesImportController.ApplyAsync(db,new([e],false),Now,default);
        var legacy=await db.DailyUtilityReadings.SingleAsync();
        legacy.AllowsAutomaticUpdates=false;
        legacy.Visible=false;
        await db.SaveChangesAsync();
        Assert.Equal("government-reading-preferred",(await DailyUtilitiesImportController.ApplyAsync(db,new([Pso()],false),Now,default))["petrol_pso_listed"]);
        Assert.Single(await db.DailyUtilityReadings.ToListAsync());
        legacy.EffectiveOn=Today.AddDays(-1); legacy.ValidThrough=Today.AddDays(-1);
        await db.SaveChangesAsync();
        Assert.Equal("updated",(await DailyUtilitiesImportController.ApplyAsync(db,new([Pso()],false),Now,default))["petrol_pso_listed"]);
        Assert.Equal(2,await db.DailyUtilityReadings.CountAsync());
        var rows=await db.DailyUtilityReadings.ToListAsync();
        Assert.False(DailyUtilitiesController.HasCurrentGovernmentReading("petrol_pso_listed",rows,Today));
        legacy.EffectiveOn=Today; legacy.ValidThrough=Today;
        Assert.True(DailyUtilitiesController.HasCurrentGovernmentReading("petrol_pso_listed",rows,Today));
    }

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
