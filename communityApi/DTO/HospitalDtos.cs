using System.ComponentModel.DataAnnotations;
using Community.Api.Models;

namespace Community.Api.DTOs;

public sealed record HospitalDto(
    int Id,
    string Name,
    string Address,
    double Latitude,
    double Longitude,
    int SortOrder,
    string? ReceptionNumber,
    string? EmergencyNumber,
    DateOnly? EmergencyVerifiedOn,
    string? SecondaryNumber,
    string? SecondaryNumberLabel,
    string? WhatsAppNumber)
{
    public static HospitalDto From(Hospital entity) =>
        new(
            entity.Id,
            entity.Name,
            entity.Address,
            entity.Latitude,
            entity.Longitude,
            entity.SortOrder,
            entity.ReceptionNumber,
            entity.EmergencyVerifiedOn is null ? null : entity.EmergencyNumber,
            entity.EmergencyVerifiedOn,
            entity.SecondaryNumber,
            entity.SecondaryNumberLabel,
            entity.WhatsAppNumber);
}

public sealed class SaveHospitalRequest : IValidatableObject
{
    [Required]
    [StringLength(150, MinimumLength = 1)]
    public string Name { get; init; } = "";

    [Required]
    [StringLength(250, MinimumLength = 1)]
    public string Address { get; init; } = "";

    [Range(-90, 90)]
    public double Latitude { get; init; }

    [Range(-180, 180)]
    public double Longitude { get; init; }

    [Range(0, 1000)]
    public int SortOrder { get; init; }

    private const string PhonePattern = @"^\+?(?=(?:[ ()-]*[0-9]){3,15}[ ()-]*$)[0-9 ()-]{3,30}$";

    [RegularExpression(PhonePattern)]
    [StringLength(30)]
    public string? ReceptionNumber
    {
        get => _reception;
        init { _reception = value; _receptionSpecified = true; }
    }

    private readonly string? _reception;
    private readonly bool _receptionSpecified;

    [RegularExpression(PhonePattern)]
    [StringLength(30)]
    public string? EmergencyNumber
    {
        get => _emergency;
        init { _emergency = value; _emergencySpecified = true; }
    }

    private readonly string? _emergency;
    private readonly bool _emergencySpecified;

    public DateOnly? EmergencyVerifiedOn
    {
        get => _verified;
        init { _verified = value; _verifiedSpecified = true; }
    }

    private readonly DateOnly? _verified;
    private readonly bool _verifiedSpecified;

    [RegularExpression(PhonePattern)]
    [StringLength(30)]
    public string? SecondaryNumber
    {
        get => _alternate;
        init { _alternate = value; _alternateSpecified = true; }
    }

    private readonly string? _alternate;
    private readonly bool _alternateSpecified;

    [StringLength(40)]
    public string? SecondaryNumberLabel
    {
        get => _alternateLabel;
        init { _alternateLabel = value; _alternateLabelSpecified = true; }
    }

    private readonly string? _alternateLabel;
    private readonly bool _alternateLabelSpecified;

    [RegularExpression(@"^\+[1-9][0-9]{7,14}$")]
    [StringLength(16)]
    public string? WhatsAppNumber
    {
        get => _whatsApp;
        init { _whatsApp = value; _whatsAppSpecified = true; }
    }

    private readonly string? _whatsApp;
    private readonly bool _whatsAppSpecified;

    public IEnumerable<ValidationResult> Validate(ValidationContext context)
    {
        if (Normalize(EmergencyNumber) is not null && EmergencyVerifiedOn is null)
            yield return new ValidationResult("Verify the emergency number and provide the verification date.", [nameof(EmergencyVerifiedOn)]);
        if (EmergencyVerifiedOn > DateOnly.FromDateTime(DateTime.UtcNow.AddHours(5)))
            yield return new ValidationResult("Verification date cannot be in the future.", [nameof(EmergencyVerifiedOn)]);
    }

    private static string? Normalize(string? value) =>
        string.IsNullOrWhiteSpace(value) ? null : value.Trim();

    public void ApplyTo(Hospital entity)
    {
        entity.Name = Name.Trim();
        entity.Address = Address.Trim();
        entity.Latitude = Latitude;
        entity.Longitude = Longitude;
        entity.SortOrder = SortOrder;
        // An older Android client can still edit address or timings without
        // clearing contact fields it does not know about.
        if (_receptionSpecified) entity.ReceptionNumber = Normalize(ReceptionNumber);
        if (_emergencySpecified) entity.EmergencyNumber = Normalize(EmergencyNumber);
        if (entity.EmergencyNumber is null) entity.EmergencyVerifiedOn = null;
        else if (_verifiedSpecified) entity.EmergencyVerifiedOn = EmergencyVerifiedOn;
        if (_alternateSpecified) entity.SecondaryNumber = Normalize(SecondaryNumber);
        if (entity.SecondaryNumber is null) entity.SecondaryNumberLabel = null;
        else if (_alternateLabelSpecified) entity.SecondaryNumberLabel = Normalize(SecondaryNumberLabel);
        if (_whatsAppSpecified) entity.WhatsAppNumber = Normalize(WhatsAppNumber);
    }
}
