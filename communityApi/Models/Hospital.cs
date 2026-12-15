using System.ComponentModel.DataAnnotations;

namespace Community.Api.Models;

public class Hospital
{
    public int Id { get; set; }

    public required string Name { get; set; }

    public required string Address { get; set; }

    public double Latitude { get; set; }

    public double Longitude { get; set; }

    [MaxLength(30)]
    public string? ReceptionNumber { get; set; }

    [MaxLength(30)]
    public string? EmergencyNumber { get; set; }

    [MaxLength(30)]
    public string? SecondaryNumber { get; set; }

    [MaxLength(40)]
    public string? SecondaryNumberLabel { get; set; }

    [MaxLength(16)]
    public string? WhatsAppNumber { get; set; }

    public DateOnly? EmergencyVerifiedOn { get; set; }

    public int SortOrder { get; set; }
}
