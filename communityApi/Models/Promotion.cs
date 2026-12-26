namespace Community.Api.Models;

public enum PromotionPackage { Featured = 1, Home = 2, Both = 3, Deal = 4 }

public sealed class Promotion
{
    public int Id { get; set; }
    public int ContactId { get; set; }
    // Keep billing history even if the directory listing is renamed or removed.
    public required string BusinessName { get; set; }
    public PromotionPackage Package { get; set; }
    public bool SharedHome { get; set; }
    public bool ShowVisitingCard { get; set; }
    public byte[]? HomeImage { get; set; }
    public string? CampaignOffer { get; set; }
    public DateOnly StartsOn { get; set; }
    public DateOnly EndsOn { get; set; }
    public decimal AmountBilled { get; set; }
    public decimal AmountReceived { get; set; }
    public bool Paused { get; set; }
    public bool Cancelled { get; set; }
    public Guid Version { get; set; } = Guid.NewGuid();
    public List<PromotionSlot> Slots { get; } = [];
    public List<PromotionPayment> Payments { get; } = [];
}

public sealed class HomeSponsorDay
{
    public int PromotionId { get; set; }
    public DateOnly Day { get; set; }
    public int Impressions { get; set; }
    public int CallTaps { get; set; }
    public int WhatsAppTaps { get; set; }
}

public sealed class PromotionSlot
{
    public required string Placement { get; set; }
    public int Lane { get; set; }
    public DateOnly Day { get; set; }
    public int PromotionId { get; set; }
    public Promotion Promotion { get; set; } = null!;
}

public sealed class PromotionPayment
{
    public Guid Id { get; set; }
    public int PromotionId { get; set; }
    public DateOnly PaidOn { get; set; }
    public decimal Amount { get; set; }
    public required string Method { get; set; }
    public string? Reference { get; set; }
}
