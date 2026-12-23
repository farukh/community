using System.ComponentModel.DataAnnotations;

namespace Community.Api.Models;

public sealed class OfficialNotice
{
    public Guid Id { get; set; }
    [MaxLength(120)] public string Title { get; set; } = "";
    [MaxLength(32)] public string Category { get; set; } = "";
    [MaxLength(100)] public string Source { get; set; } = "";
    [MaxLength(3000)] public string Body { get; set; } = "";
    public DateTime? PublishedAt { get; set; }
    public DateTime? ExpiresAt { get; set; }
}
