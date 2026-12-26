using Community.Api.Models;

namespace Community.Api.DTOs;

public sealed record CreatePromotionRequest(int ContactId, PromotionPackage Package,
    DateOnly StartsOn, DateOnly EndsOn, decimal AmountBilled, bool SharedHome = false,
    Guid? PreviewDraftId = null);
public sealed record PromotionCategoryDto(string Code, string Name, bool Allowed, bool CanEnable);
public sealed record SetPromotionCategoryRequest(bool Allowed);
public sealed record RecordPromotionPaymentRequest(Guid Id, DateOnly PaidOn,
    decimal Amount, string? Method, string? Reference);
public sealed record HomeCreativeDto(bool ShowVisitingCard, byte[]? HomeImage, string? CampaignOffer = null);
public sealed record SetPromotionPausedRequest(bool Paused);
public sealed record PromotionPaymentDto(Guid Id, DateOnly PaidOn, decimal Amount,
    string Method, string? Reference);
public sealed record PromotionDto(int Id, int ContactId, string BusinessName,
    string Package, DateOnly StartsOn, DateOnly EndsOn, decimal AmountBilled,
    decimal AmountReceived, decimal BalanceDue, string PaymentStatus, string Status,
    IReadOnlyList<PromotionPaymentDto> Payments, bool SharedHome = false);

public sealed record PublicPromotionDto(int ContactId, string Name, string? Description,
    string? PhoneNumber, string? SecondaryNumber, string? WhatsAppNumber = null,
    string? CategoryName = null, bool ShowVisitingCard = false, byte[]? HomeImage = null,
    int? BookingId = null, string? CampaignOffer = null,
    DateOnly? OfferStartsOn = null, DateOnly? OfferEndsOn = null,
    DateTimeOffset? TrialEndsAtUtc = null);
public sealed record RecordHomeSponsorEvent(string Kind);
public sealed record HomeSponsorStatsDto(long Impressions, long CallTaps, long WhatsAppTaps);
public sealed record PublicPromotionsDto(PublicPromotionDto? Home, int? FeaturedContactId);
public sealed record ActivePromotionsDto(IReadOnlyList<PublicPromotionDto> HomeSponsors, IReadOnlyList<int> FeaturedContactIds,
    DateTimeOffset? HomeSponsorsExpiresAtUtc = null, IReadOnlyList<PublicPromotionDto>? LocalDeals = null);
