using System.ComponentModel.DataAnnotations;

namespace Community.Api.Models;

public class Contact
{
    public int Id { get; set; }

    // Stable code from the contact category catalog; legacy codes are retained.
    public required string Category { get; set; }

    public required string Name { get; set; }

    public string? Description { get; set; }

    // Null while a number is still being arranged.
    public string? PhoneNumber { get; set; }

    public string? SecondaryNumber { get; set; }
    public string? WhatsAppNumber { get; set; }

    [MaxLength(40)]
    public string? SecondaryNumberLabel { get; set; }

    public int SortOrder { get; set; }
}
