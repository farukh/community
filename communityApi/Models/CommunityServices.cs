using System.ComponentModel.DataAnnotations;

namespace Community.Api.Models;

public sealed class CommunityServiceSection
{
    [Key, MaxLength(64)] public string Key { get; set; } = "";
    [MaxLength(100)] public string Title { get; set; } = "";
    [MaxLength(24)] public string Status { get; set; } = "open";
    [MaxLength(500)] public string? Notice { get; set; }
    [MaxLength(250)] public string? Hours { get; set; }
    [MaxLength(1000)] public string? DirectionsUrl { get; set; }
    [MaxLength(50)] public string? FeaturedCategoryCode { get; set; }
    public int SortOrder { get; set; }
    // Ordered IDs; catalog entries are reusable and are not hard-deleted.
    [MaxLength(1200)] public string ContactIds { get; set; } = "[]";
}

public sealed class CommunityServiceContact
{
    public Guid Id { get; set; }
    [MaxLength(100)] public string Name { get; set; } = "";
    [MaxLength(50)] public string? Label { get; set; }
    [MaxLength(32)] public string? Phone { get; set; }
    [MaxLength(50)] public string? SecondLabel { get; set; }
    [MaxLength(32)] public string? SecondPhone { get; set; }
    [MaxLength(32)] public string? WhatsAppPhone { get; set; }
    [MaxLength(1000)] public string? BookingUrl { get; set; }
    public DateOnly? LastVerifiedOn { get; set; }
}
