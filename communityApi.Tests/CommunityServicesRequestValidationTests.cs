using System.Text.Json;
using Community.Api.Controllers;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Abstractions;
using Microsoft.AspNetCore.Mvc.ModelBinding;
using Microsoft.AspNetCore.Mvc.ModelBinding.Validation;
using Microsoft.AspNetCore.Routing;
using Microsoft.Extensions.DependencyInjection;
using Xunit;

namespace Community.Api.Tests;

public sealed class CommunityServicesRequestValidationTests
{
    [Fact]
    public void Mvc_accepts_a_closed_gym_without_any_contacts()
    {
        var state = Validate<CommunityServicesController.SectionInput>(
            """{"title":"Gym","notice":"Closed until further notice","sortOrder":0,"status":"temporarily_closed","contactIds":[]}""");
        Assert.True(state.IsValid);
    }

    [Fact]
    public void Mvc_accepts_a_shared_contact_and_rejects_an_overlong_phone_label()
    {
        var state = Validate<CommunityServicesController.ContactInput>(
            """{"name":"Maintenance","label":"Official Number","phone":"0510000000","whatsAppPhone":"+92510000000","lastVerifiedOn":"2026-12-15"}""");
        Assert.True(state.IsValid);

        state = Validate<CommunityServicesController.ContactInput>(
            JsonSerializer.Serialize(new { name = "Maintenance", label = new string('x', 51), phone = "0510000000" }));
        Assert.False(state.IsValid);
    }

    [Theory]
    [InlineData("""{"dayBeforeMinutes":1200,"dayBeforeMessage":"Tomorrow {block}","supplyDayMinutes":420,"supplyDayMessage":"Today {block}"}""", true)]
    [InlineData("""{"dayBeforeMessage":"Tomorrow","supplyDayMinutes":420,"supplyDayMessage":"Today"}""", false)]
    [InlineData("""{"dayBeforeMinutes":1440,"dayBeforeMessage":"Tomorrow","supplyDayMinutes":420,"supplyDayMessage":"Today"}""", false)]
    [InlineData("""{"dayBeforeMinutes":0,"dayBeforeMessage":" ","supplyDayMinutes":1439,"supplyDayMessage":"Today"}""", false)]
    [InlineData("""{"dayBeforeMinutes":1200,"dayBeforeMessage":"Tomorrow","supplyDayMinutes":420,"supplyDayMessage":"Today","noDefaultBlockMinutes":575,"noDefaultBlockMessage":"Open the schedule"}""", true)]
    [InlineData("""{"dayBeforeMinutes":1200,"dayBeforeMessage":"Tomorrow","supplyDayMinutes":420,"supplyDayMessage":"Today","noDefaultBlockMinutes":575}""", false)]
    [InlineData("""{"dayBeforeMinutes":1200,"dayBeforeMessage":"Tomorrow","supplyDayMinutes":420,"supplyDayMessage":"Today","noDefaultBlockMessage":"Open the schedule"}""", false)]
    [InlineData("""{"dayBeforeMinutes":1200,"dayBeforeMessage":"Tomorrow","supplyDayMinutes":420,"supplyDayMessage":"Today","noDefaultBlockMinutes":575,"noDefaultBlockMessage":" "}""", false)]
    [InlineData("""{"dayBeforeMinutes":1200,"dayBeforeMessage":"Tomorrow","supplyDayMinutes":420,"supplyDayMessage":"Today","noDefaultBlockMinutes":1440,"noDefaultBlockMessage":"Open the schedule"}""", false)]
    [InlineData("""{"dayBeforeMinutes":1200,"dayBeforeMessage":"Tomorrow","supplyDayMinutes":420,"supplyDayMessage":"Today","noDefaultBlockMinutes":575,"noDefaultBlockMessage":"Check {BLOCK}"}""", false)]
    public void Mvc_validates_water_reminder_settings(string json, bool expected)
    {
        Assert.Equal(expected, Validate<UpdateWaterReminderSettingsRequest>(json).IsValid);
    }

    private static ModelStateDictionary Validate<T>(string json)
    {
        var services = new ServiceCollection();
        services.AddLogging();
        services.AddMvcCore().AddDataAnnotations();
        using var provider = services.BuildServiceProvider();
        using var scope = provider.CreateScope();
        var context = new ActionContext(
            new DefaultHttpContext { RequestServices = scope.ServiceProvider },
            new RouteData(), new ActionDescriptor(), new ModelStateDictionary());
        var input = JsonSerializer.Deserialize<T>(json, new JsonSerializerOptions(JsonSerializerDefaults.Web));
        scope.ServiceProvider.GetRequiredService<IObjectModelValidator>().Validate(context, null, "", input);
        return context.ModelState;
    }
}
