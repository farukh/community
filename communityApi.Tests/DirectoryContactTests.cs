using System.ComponentModel.DataAnnotations;
using Community.Api.DTOs;
using Community.Api.Models;
using Xunit;

namespace Community.Api.Tests;

public sealed class DirectoryContactTests
{
    [Fact]
    public void Hospital_emergency_phone_requires_verification()
    {
        var request = new SaveHospitalRequest { Name = "Hospital", Address = "Example", EmergencyNumber = "051-1234567" };
        var errors = new List<ValidationResult>();
        Assert.False(Validator.TryValidateObject(request, new ValidationContext(request), errors, true));
        Assert.Contains(errors, x => x.MemberNames.Contains(nameof(request.EmergencyVerifiedOn)));
        var dto = HospitalDto.From(new Hospital { Name = "Hospital", Address = "Example", EmergencyNumber = request.EmergencyNumber });
        Assert.Null(dto.EmergencyNumber);
    }

    [Fact]
    public void Verified_emergency_and_optional_channels_round_trip()
    {
        var date = new DateOnly(2025, 1, 1);
        var request = new SaveHospitalRequest
        {
            Name = "Hospital", Address = "Example", ReceptionNumber = "051-1234567",
            EmergencyNumber = "051-7654321", EmergencyVerifiedOn = date,
            SecondaryNumber = "051-1111111", SecondaryNumberLabel = "Appointments",
            WhatsAppNumber = "+923001234567",
        };
        Assert.True(Validator.TryValidateObject(request, new ValidationContext(request), new List<ValidationResult>(), true));
        var entity = new Hospital { Name = "", Address = "" };
        request.ApplyTo(entity);
        var dto = HospitalDto.From(entity);
        Assert.Equal(request.ReceptionNumber, dto.ReceptionNumber);
        Assert.Equal(request.EmergencyNumber, dto.EmergencyNumber);
        Assert.Equal(date, dto.EmergencyVerifiedOn);
        Assert.Equal("Appointments", dto.SecondaryNumberLabel);
        Assert.Equal(request.WhatsAppNumber, dto.WhatsAppNumber);
    }

    [Fact]
    public void Legacy_hospital_update_preserves_verified_contact_numbers()
    {
        var date = new DateOnly(2025, 1, 1);
        var entity = new Hospital
        {
            Name = "Hospital", Address = "Previous", ReceptionNumber = "051-1111111",
            EmergencyNumber = "051-2222222", EmergencyVerifiedOn = date
        };
        new SaveHospitalRequest { Name = "Hospital", Address = "Corrected" }.ApplyTo(entity);
        Assert.Equal("Corrected", entity.Address);
        Assert.Equal("051-1111111", HospitalDto.From(entity).ReceptionNumber);
        Assert.Equal("051-2222222", HospitalDto.From(entity).EmergencyNumber);
        new SaveHospitalRequest { Name = "Hospital", Address = "Corrected", EmergencyNumber = null }
            .ApplyTo(entity);
        Assert.Null(HospitalDto.From(entity).EmergencyNumber);
        Assert.Null(entity.EmergencyVerifiedOn);
    }

    [Fact]
    public void Legacy_contact_update_preserves_the_existing_alternate_label()
    {
        var entity = new Contact
        {
            Category = "Security", Name = "Desk", SecondaryNumber = "051-1111111",
            SecondaryNumberLabel = "After hours"
        };
        var legacyRequest = new SaveContactRequest
        {
            Name = "Security desk", SecondaryNumber = "051-1111111"
        };
        legacyRequest.ApplyTo(entity, "Security");
        Assert.Equal("After hours", ContactDto.From(entity).SecondaryNumberLabel);
        new SaveContactRequest { Name = "Security desk" }.ApplyTo(entity, "Security");
        Assert.Null(ContactDto.From(entity).SecondaryNumberLabel);
    }
}
