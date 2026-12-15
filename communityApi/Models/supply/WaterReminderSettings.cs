namespace Community.Api.Models.WaterSupply;

public sealed class WaterReminderSettings
{
    public const int SingletonId = 1;
    public const int MaxMessageLength = 180;
    public const int DefaultNoDefaultBlockMinutes = 600;
    public const string DefaultNoDefaultBlockMessage = "Water supply kab ani hay? Check in App…";
    public int NoDefaultBlockMinutes { get; set; } = DefaultNoDefaultBlockMinutes;
    public string NoDefaultBlockMessage { get; set; } = DefaultNoDefaultBlockMessage;
    public int Id { get; set; } = SingletonId;
    public int DayBeforeMinutes { get; set; } = 1200;
    public string DayBeforeMessage { get; set; } =
        "Pani kal supply hona hai ({block}). Motor chalani hai? Apne sector ka schedule check karein.";
    public int SupplyDayMinutes { get; set; } = 420;
    public string SupplyDayMessage { get; set; } =
        "Aaj aapke sector ({block}) mein pani ki supply hai. Check karein ke supply aa gayi hai ya nahi.";
}
