namespace Community.Api.Models;
public sealed class OperatorAudit
{
    public int Id { get; set; }
    public int ActorId { get; set; }
    public string Action { get; set; } = "";
    public string Target { get; set; } = "";
    public DateTime CreatedAtUtc { get; set; } = DateTime.UtcNow;
}
public sealed class FiltrationReading
{
    public int Id { get; set; }
    public string Site { get; set; } = "lilly-a";
    public string Kind { get; set; } = "";
    public DateTime SampleTimeUtc { get; set; }
    public decimal? TdsPpm { get; set; }
    public string Source { get; set; } = "";
    public string Notes { get; set; } = "";
    public int RecordedBy { get; set; }
    public DateTime RecordedAtUtc { get; set; } = DateTime.UtcNow;
}
