using System.ComponentModel.DataAnnotations;
using Community.Api.Models;

namespace Community.Api.DTOs;

public sealed record ContactDto(
    int Id,
    string Category,
    string Name,
    string? Description,
    string? PhoneNumber,
    string? SecondaryNumber,
    int SortOrder,
    string? WhatsAppNumber = null)
{
    public static ContactDto From(Contact entity) =>
        new(
            entity.Id,
            entity.Category,
            entity.Name,
            entity.Description,
            entity.PhoneNumber,
            entity.SecondaryNumber,
            entity.SortOrder,
            entity.WhatsAppNumber);
}

public sealed class SaveContactRequest
{
    public const string PhonePattern = @"^[0-9+\-\s()]{3,30}$";

    [Required]
    [StringLength(50)]
    public string Category { get; init; } = "";

    [Required]
    [StringLength(100, MinimumLength = 1)]
    public string Name { get; init; } = "";

    [StringLength(200)]
    public string? Description { get; init; }

    [RegularExpression(PhonePattern, ErrorMessage = "Phone number may contain only digits, spaces, +, -, and brackets.")]
    public string? PhoneNumber { get; init; }

    [RegularExpression(PhonePattern, ErrorMessage = "Phone number may contain only digits, spaces, +, -, and brackets.")]
    public string? SecondaryNumber { get; init; }

    [RegularExpression(@"^\+[1-9][0-9]{7,14}$", ErrorMessage = "Enter WhatsApp in international format, for example +923001234567.")]
    public string? WhatsAppNumber
    {
        get => _whatsAppNumber;
        init { _whatsAppNumber = value; _whatsAppSpecified = true; }
    }

    private readonly string? _whatsAppNumber;
    private readonly bool _whatsAppSpecified;

    [Range(0, 1000)]
    public int SortOrder { get; init; }

    public void ApplyTo(Contact entity, string categoryCode)
    {
        entity.Category = categoryCode;
        entity.Name = Name.Trim();
        entity.Description = Normalize(Description);
        entity.PhoneNumber = Normalize(PhoneNumber);
        entity.SecondaryNumber = Normalize(SecondaryNumber);
        entity.SortOrder = SortOrder;
        if (_whatsAppSpecified) entity.WhatsAppNumber = Normalize(WhatsAppNumber);
    }

    private static string? Normalize(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();
}
