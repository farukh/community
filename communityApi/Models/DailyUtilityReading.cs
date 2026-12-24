using System.ComponentModel.DataAnnotations;
using System.ComponentModel.DataAnnotations.Schema;

namespace Community.Api.Models;

[Table("DailyUtilityReadings")]
public sealed class DailyUtilityReading
{
    [Key, MaxLength(32), DatabaseGenerated(DatabaseGeneratedOption.None)]
    public string Key { get; set; } = "";
    [Column(TypeName = "decimal(12,2)")]
    public decimal Value { get; set; }
    public DateOnly EffectiveOn { get; set; }
    public DateOnly ValidThrough { get; set; }
    [MaxLength(200)]
    public string SourceName { get; set; } = "";
    [MaxLength(1000)]
    public string SourceUrl { get; set; } = "";
    [MaxLength(120)]
    public string? Station { get; set; }
    public DateTime VerifiedAtUtc { get; set; }
    public bool Visible { get; set; }
    public bool AllowsAutomaticUpdates { get; set; }
}
