using System.ComponentModel.DataAnnotations;
using System.Text.Json;
using System.Text.RegularExpressions;
using Community.Api.Data;
using Community.Api.Models;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Controllers;

[ApiController]
[Route("api/community-services")]
public sealed class CommunityServicesController(ApplicationDbContext db) : ControllerBase
{
    private static readonly (string Key, string Title)[] BuiltIn =
    [
        ("water_filtration", "Water Filtration"), ("water_supply", "Water Supply"),
        ("shuttle", "Shuttle Service"), ("gym", "Gym"), ("local_rides", "Local Ride Options"),
        ("official_updates", "Official Updates")
    ];

    [AllowAnonymous, HttpGet]
    public async Task<IActionResult> Public(CancellationToken ct)
        => Ok(await GetSections(false, ct));

    [Authorize(Roles = "Admin"), HttpGet("admin")]
    public async Task<IActionResult> Admin(CancellationToken ct)
        => Ok(new { sections = await GetSections(true, ct),
            promotionCategories = await EligibleCategories(ct),
            contacts = await db.CommunityServiceContacts.AsNoTracking()
                .OrderBy(x => x.Name).ThenBy(x => x.Id).ToListAsync(ct) });

    private async Task<ContactCategory[]> EligibleCategories(CancellationToken ct) =>
        (await db.ContactCategories.AsNoTracking().Where(x => x.AllowPromotions)
            .OrderBy(x => x.Name).ToListAsync(ct))
        .Where(x => PromotionRules.CanEnable(x.Code)).ToArray();

    private async Task<object[]> GetSections(bool admin, CancellationToken ct)
    {
        var eligible = (await EligibleCategories(ct)).Select(x => x.Code).ToHashSet();
        var rows = await db.CommunityServiceSections.AsNoTracking().ToDictionaryAsync(x => x.Key, ct);
        var contacts = await db.CommunityServiceContacts.AsNoTracking().ToDictionaryAsync(x => x.Id, ct);
        foreach (var (key, title) in BuiltIn)
            rows.TryAdd(key, new() { Key = key, Title = title, Status = key is "local_rides" or "official_updates" ? "hidden" : "open" });
        return rows.Values.Where(x => admin || x.Status != "hidden" || BuiltIn.Any(b => b.Key == x.Key && b.Key != "local_rides"))
            .OrderBy(x => x.SortOrder).ThenBy(x => x.Title).Select(x =>
            {
                var visible = admin || x.Status != "hidden";
                return (object)new { x.Key, Title = visible ? x.Title : "", x.Status,
                    Notice = visible ? x.Notice : null, Hours = visible ? x.Hours : null,
                    DirectionsUrl = visible ? x.DirectionsUrl : null, x.SortOrder,
                    FeaturedCategoryCode = visible && x.Key == "local_rides" &&
                        x.FeaturedCategoryCode is { } code && (admin || eligible.Contains(code)) ? code : null,
                    Contacts = visible ? (JsonSerializer.Deserialize<Guid[]>(x.ContactIds) ?? [])
                        .Where(contacts.ContainsKey).Select(id => contacts[id]).ToArray() : [] };
            }).ToArray();
    }

    [Authorize(Roles = "Admin"), HttpPut("admin/sections/{key}")]
    public async Task<IActionResult> SaveSection(string key, SectionInput input, CancellationToken ct)
    {
        if (key.Length > 64 || !Regex.IsMatch(key, @"\A[a-z][a-z0-9_]*\z") ||
            (input.Status is not ("open" or "temporarily_closed" or "hidden")) ||
            string.IsNullOrWhiteSpace(input.Title) || !ValidPublicLink(input.DirectionsUrl))
            return BadRequest(new { message = "Check the section name, status and public HTTPS directions link." });
        if ((key is "water_filtration" or "water_supply" or "shuttle") && input.Status != "open")
            return BadRequest(new { message = "Essential schedules must stay open." });
        var category = Clean(input.FeaturedCategoryCode);
        if (category is not null && (key != "local_rides" ||
            !(await EligibleCategories(ct)).Any(x => x.Code == category)))
            return BadRequest(new { message = "Choose an eligible Promotions category for Local Ride Options only." });
        var ids = input.ContactIds ?? [];
        if (ids.Length > 30 || ids.Distinct().Count() != ids.Length ||
            (ids.Length > 0 && await db.CommunityServiceContacts.CountAsync(x => ids.Contains(x.Id), ct) != ids.Length))
            return BadRequest(new { message = "Choose up to 30 different saved contacts." });
        var row = await db.CommunityServiceSections.FindAsync([key], ct);
        if (row is null)
        {
            row = new() { Key = key };
            db.CommunityServiceSections.Add(row);
        }
        row.Title = input.Title.Trim();
        row.Status = input.Status;
        row.Notice = Clean(input.Notice);
        row.Hours = Clean(input.Hours);
        row.DirectionsUrl = Clean(input.DirectionsUrl);
        row.FeaturedCategoryCode = category;
        row.SortOrder = input.SortOrder;
        row.ContactIds = JsonSerializer.Serialize(ids);
        await db.SaveChangesAsync(ct);
        return NoContent();
    }

    [Authorize(Roles = "Admin"), HttpPut("admin/contacts/{id:guid}")]
    public async Task<IActionResult> SaveContact(Guid id, ContactInput input, CancellationToken ct)
    {
        var phone = Clean(input.Phone);
        var secondPhone = Clean(input.SecondPhone);
        var whatsApp = Clean(input.WhatsAppPhone);
        var url = Clean(input.BookingUrl);
        if (id == Guid.Empty || string.IsNullOrWhiteSpace(input.Name) || !ValidPhone(phone) ||
            !ValidPhone(secondPhone) || (secondPhone is not null && Clean(input.SecondLabel) is null) ||
            (whatsApp is not null && !Regex.IsMatch(whatsApp, @"\A\+[1-9][0-9]{7,14}\z")) ||
            !ValidPublicLink(url) || (phone is null && secondPhone is null && whatsApp is null && url is null) ||
            input.LastVerifiedOn > DateOnly.FromDateTime(DateTime.UtcNow.AddHours(5)))
            return BadRequest(new { message = "Enter a name and valid phone or public HTTPS booking link. Include +country code for WhatsApp and a label for a second number." });
        var row = await db.CommunityServiceContacts.FindAsync([id], ct);
        if (row is null)
        {
            row = new() { Id = id };
            db.CommunityServiceContacts.Add(row);
        }
        row.Name = input.Name.Trim();
        row.Label = Clean(input.Label);
        row.Phone = phone;
        row.SecondLabel = secondPhone is null ? null : Clean(input.SecondLabel);
        row.SecondPhone = secondPhone;
        row.WhatsAppPhone = whatsApp;
        row.BookingUrl = url;
        row.LastVerifiedOn = input.LastVerifiedOn;
        await db.SaveChangesAsync(ct);
        return Ok(row);
    }

    [Authorize(Roles = "Admin"), HttpPost("admin/contacts")]
    public Task<IActionResult> CreateContact(ContactInput input, CancellationToken ct)
        => SaveContact(Guid.NewGuid(), input, ct);

    private static string? Clean(string? value) => string.IsNullOrWhiteSpace(value) ? null : value.Trim();
    private static bool ValidPhone(string? value) => value is null ||
        (Regex.IsMatch(value, @"\A\+?[0-9() -]+\z") && value.Count(char.IsAsciiDigit) is >= 3 and <= 15);

    public static bool ValidPublicLink(string? value) => Clean(value) is not { } url ||
        (Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttps &&
         uri.HostNameType == UriHostNameType.Dns && uri.Host.Contains('.') && uri.IsDefaultPort &&
         !uri.Host.EndsWith(".localhost", StringComparison.OrdinalIgnoreCase) &&
         !uri.Host.EndsWith(".local", StringComparison.OrdinalIgnoreCase) &&
         string.IsNullOrEmpty(uri.UserInfo));

    // MVC validates positional records using constructor parameter metadata.
    public sealed record SectionInput(
        [Required, MaxLength(100)] string Title,
        [Required, MaxLength(24)] string Status,
        [MaxLength(500)] string? Notice,
        [MaxLength(250)] string? Hours,
        [MaxLength(1000)] string? DirectionsUrl,
        [Range(-1000, 1000)] int SortOrder, Guid[]? ContactIds,
        [MaxLength(50)] string? FeaturedCategoryCode = null);
    public sealed record ContactInput(
        [Required, MaxLength(100)] string Name,
        [MaxLength(50)] string? Label,
        [MaxLength(32)] string? Phone,
        [MaxLength(50)] string? SecondLabel,
        [MaxLength(32)] string? SecondPhone,
        [MaxLength(32)] string? WhatsAppPhone,
        [MaxLength(1000)] string? BookingUrl, DateOnly? LastVerifiedOn);
}
