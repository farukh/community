namespace Community.Api.Models;

// A preview is never a booking and owns no placement or payment rows.
public sealed class PromotionPreviewDraft
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public int ContactId { get; set; }
    public bool ShowVisitingCard { get; set; }
    public byte[]? HomeImage { get; set; }
    public string? CampaignOffer { get; set; }
    public string? TokenHash { get; set; }
    public DateTimeOffset? ExpiresAtUtc { get; set; }
    public DateTimeOffset UpdatedAtUtc { get; set; }
    public bool Converted { get; set; }
    public Guid Version { get; set; } = Guid.NewGuid();
}
