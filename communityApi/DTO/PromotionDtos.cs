using Community.Api.Models;

namespace Community.Api.DTOs;

public sealed record CreatePromotionRequest(int ContactId, PromotionPackage Package,
    DateOnly StartsOn, DateOnly EndsOn, decimal AmountBilled);
public sealed record RecordPromotionPaymentRequest(Guid Id, DateOnly PaidOn,
    decimal Amount, string? Method, string? Reference);
public sealed record SetPromotionPausedRequest(bool Paused);
public sealed record PromotionPaymentDto(Guid Id, DateOnly PaidOn, decimal Amount,
    string Method, string? Reference);
public sealed record PromotionDto(int Id, int ContactId, string BusinessName,
    string Package, DateOnly StartsOn, DateOnly EndsOn, decimal AmountBilled,
    decimal AmountReceived, decimal BalanceDue, string PaymentStatus, string Status,
    IReadOnlyList<PromotionPaymentDto> Payments);

public sealed record PublicPromotionDto(int ContactId, string Name, string? Description,
    string? PhoneNumber, string? SecondaryNumber);
public sealed record PublicPromotionsDto(PublicPromotionDto? Home, int? FeaturedContactId);
