namespace Community.Api.Models;

// Singleton row: no booking, lane reservation, payment or paid stats.
public sealed class PromotionTrial
{
    public int Id { get; set; } = 1;
    public Guid? DraftId { get; set; }
    public string? DesignHash { get; set; }
    public DateTimeOffset? StartsAtUtc { get; set; }
    public DateTimeOffset? EndsAtUtc { get; set; }
    public DateTimeOffset? StoppedAtUtc { get; set; }
    public Guid Version { get; set; }
}
