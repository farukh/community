using Community.Api.Models;
using Community.Api.Models.Notifications;
using Community.Api.Models.WaterSupply;
using Microsoft.EntityFrameworkCore;

namespace Community.Api.Data;

public class ApplicationDbContext : DbContext
{
    public ApplicationDbContext(
        DbContextOptions<ApplicationDbContext> options)
        : base(options)
    {
    }

    public DbSet<Admin> Admins => Set<Admin>();
    public DbSet<OperatorAudit> OperatorAudits => Set<OperatorAudit>();
    public DbSet<FiltrationReading> FiltrationReadings => Set<FiltrationReading>();

    public DbSet<WaterSchedule> WaterSchedules => Set<WaterSchedule>();

    public DbSet<WaterSupplySociety> WaterSupplySocieties => Set<WaterSupplySociety>();

    public DbSet<WaterSupplyBlock> WaterSupplyBlocks => Set<WaterSupplyBlock>();

    public DbSet<WaterSupplySchedule> WaterSupplySchedules => Set<WaterSupplySchedule>();

    public DbSet<WaterSupplyDay> WaterSupplyDays => Set<WaterSupplyDay>();

    public DbSet<WaterSupplyDayBlock> WaterSupplyDayBlocks => Set<WaterSupplyDayBlock>();

    public DbSet<WaterReminderSettings> WaterReminderSettings => Set<WaterReminderSettings>();

    public DbSet<PrayerTime> PrayerTimes => Set<PrayerTime>();

    public DbSet<ShuttleRoute> ShuttleRoutes => Set<ShuttleRoute>();

    public DbSet<ShuttleDeparture> ShuttleDepartures => Set<ShuttleDeparture>();

    public DbSet<OfficialNotice> OfficialNotices => Set<OfficialNotice>();
    public DbSet<GymSession> GymSessions => Set<GymSession>();

    public DbSet<Contact> Contacts => Set<Contact>();
    public DbSet<ContactCategory> ContactCategories => Set<ContactCategory>();
    public DbSet<Promotion> Promotions => Set<Promotion>();
    public DbSet<PromotionPreviewDraft> PromotionPreviewDrafts => Set<PromotionPreviewDraft>();
    public DbSet<PromotionTrial> PromotionTrials => Set<PromotionTrial>();
    public DbSet<HomeSponsorDay> HomeSponsorDays => Set<HomeSponsorDay>();
    public DbSet<PromotionSlot> PromotionSlots => Set<PromotionSlot>();
    public DbSet<PromotionPayment> PromotionPayments => Set<PromotionPayment>();

    public DbSet<Hospital> Hospitals => Set<Hospital>();
    public DbSet<CommunityServiceSection> CommunityServiceSections => Set<CommunityServiceSection>();
    public DbSet<CommunityServiceContact> CommunityServiceContacts => Set<CommunityServiceContact>();

    public DbSet<NotificationTemplate> NotificationTemplates => Set<NotificationTemplate>();

    public DbSet<NotificationCampaign> NotificationCampaigns => Set<NotificationCampaign>();

    public DbSet<NotificationScheduleExecution> NotificationScheduleExecutions =>
        Set<NotificationScheduleExecution>();

    public DbSet<DevicePushToken> DevicePushTokens => Set<DevicePushToken>();

    public DbSet<DeviceNotification> DeviceNotifications => Set<DeviceNotification>();

    public DbSet<NotificationDelivery> NotificationDeliveries => Set<NotificationDelivery>();

    public DbSet<DailyUtilityReading> DailyUtilityReadings => Set<DailyUtilityReading>();

    protected override void OnModelCreating(ModelBuilder modelBuilder)
    {
        base.OnModelCreating(modelBuilder);
        modelBuilder.Entity<WaterReminderSettings>(entity =>
        {
            entity.Property(x => x.Id).ValueGeneratedNever();
            entity.Property(x => x.DayBeforeMessage).HasMaxLength(Community.Api.Models.WaterSupply.WaterReminderSettings.MaxMessageLength);
            entity.Property(x => x.NoDefaultBlockMessage).HasMaxLength(Community.Api.Models.WaterSupply.WaterReminderSettings.MaxMessageLength);
            entity.Property(x => x.SupplyDayMessage).HasMaxLength(Community.Api.Models.WaterSupply.WaterReminderSettings.MaxMessageLength);
        });


        modelBuilder.Entity<Promotion>(entity =>
        {
            entity.Property(x => x.BusinessName).HasMaxLength(150);
            entity.Property(x => x.CampaignOffer).HasMaxLength(80);
            entity.Property(x => x.AmountBilled).HasPrecision(12, 2);
            entity.Property(x => x.AmountReceived).HasPrecision(12, 2);
            entity.Property(x => x.Version).IsConcurrencyToken();
        });

        modelBuilder.Entity<PromotionPreviewDraft>(entity =>
        {
            entity.Property(x => x.Id).ValueGeneratedNever();
            entity.Property(x => x.CampaignOffer).HasMaxLength(80);
            entity.Property(x => x.TokenHash).HasMaxLength(64);
            entity.Property(x => x.Version).IsConcurrencyToken();
            entity.HasIndex(x => x.TokenHash);
        });

        modelBuilder.Entity<PromotionTrial>(entity =>
        {
            entity.Property(x => x.Id).ValueGeneratedNever();
            entity.Property(x => x.DesignHash).HasMaxLength(64);
            entity.Property(x => x.Version).IsConcurrencyToken();
            entity.HasData(new PromotionTrial { Id = 1, Version = Guid.Empty });
        });

        modelBuilder.Entity<HomeSponsorDay>(entity =>
        {
            entity.HasKey(x => new { x.PromotionId, x.Day });
            entity.HasOne<Promotion>().WithMany().HasForeignKey(x => x.PromotionId);
        });

        modelBuilder.Entity<PromotionSlot>(entity =>
        {
            // The database arbitrates overlapping bookings, including concurrent requests.
            entity.HasKey(x => new { x.Placement, x.Day, x.Lane });
            entity.Property(x => x.Placement).HasMaxLength(64);
            entity.HasOne(x => x.Promotion).WithMany(x => x.Slots)
                .HasForeignKey(x => x.PromotionId);
        });

        modelBuilder.Entity<PromotionPayment>(entity =>
        {
            entity.Property(x => x.Id).ValueGeneratedNever();
            entity.Property(x => x.Amount).HasPrecision(12, 2);
            entity.Property(x => x.Method).HasMaxLength(16);
            entity.Property(x => x.Reference).HasMaxLength(120);
            entity.HasOne<Promotion>().WithMany(x => x.Payments)
                .HasForeignKey(x => x.PromotionId);
        });

        modelBuilder.Entity<Admin>(entity =>
        {
            entity.HasKey(a => a.Id);

            entity.Property(a => a.Email)
                .HasMaxLength(256)
                .IsRequired();

            entity.HasIndex(a => a.Email)
                .IsUnique();

            entity.Property(a => a.Role).HasMaxLength(32).HasDefaultValue("Admin");
            entity.Property(a => a.Scope).HasMaxLength(32).HasDefaultValue("");
            entity.Property(a => a.SessionVersion).HasDefaultValue(0).IsConcurrencyToken();
            entity.Property(a => a.PasswordHash)
                .IsRequired();
        });

        modelBuilder.Entity<OperatorAudit>(entity => {
            entity.Property(x => x.Action).HasMaxLength(80);
            entity.Property(x => x.Target).HasMaxLength(100);
        });
        modelBuilder.Entity<FiltrationReading>(entity => {
            entity.Property(x => x.Site).HasMaxLength(32);
            entity.Property(x => x.Kind).HasMaxLength(16);
            entity.Property(x => x.Source).HasMaxLength(150);
            entity.Property(x => x.Notes).HasMaxLength(500);
            entity.Property(x => x.TdsPpm).HasPrecision(10, 2);
            entity.HasIndex(x => new { x.Site, x.SampleTimeUtc });
        });

        modelBuilder.Entity<WaterSchedule>(entity =>
        {
            entity.ToTable("WaterSchedules");
            entity.HasKey(x => x.Id);

            // Weekday IDs are fixed, not generated by SQL Server.
            entity.Property(x => x.Id).ValueGeneratedNever();
            entity.Property(x => x.Day).HasMaxLength(20).IsRequired();
            entity.Property(x => x.Time).HasMaxLength(150).IsRequired();
            entity.Property(x => x.Status).HasMaxLength(10).IsRequired();
        });

        modelBuilder.Entity<WaterSupplySociety>(entity =>
        {
            entity.ToTable("WaterSupplySocieties");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Id).HasMaxLength(20);
            entity.Property(x => x.Name).HasMaxLength(100).IsRequired();
        });

        modelBuilder.Entity<WaterSupplyBlock>(entity =>
        {
            entity.ToTable("WaterSupplyBlocks");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Id).HasMaxLength(10);
            entity.Property(x => x.SocietyId).HasMaxLength(20).IsRequired();
            entity.Property(x => x.Letter).HasMaxLength(1).IsRequired();
            entity.Property(x => x.Name).HasMaxLength(100).IsRequired();
            entity.HasIndex(x => new { x.SocietyId, x.Letter }).IsUnique();

            entity.HasOne(x => x.Society)
                .WithMany(x => x.Blocks)
                .HasForeignKey(x => x.SocietyId)
                .OnDelete(DeleteBehavior.Restrict);
        });

        modelBuilder.Entity<WaterSupplySchedule>(entity =>
        {
            entity.ToTable("WaterSupplySchedules");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.SocietyId).HasMaxLength(20).IsRequired();
            entity.HasIndex(x => new { x.SocietyId, x.Year, x.Month }).IsUnique();

            entity.HasOne(x => x.Society)
                .WithMany(x => x.Schedules)
                .HasForeignKey(x => x.SocietyId)
                .OnDelete(DeleteBehavior.Restrict);
        });

        modelBuilder.Entity<WaterSupplyDay>(entity =>
        {
            entity.ToTable("WaterSupplyDays");
            entity.HasKey(x => x.Id);
            entity.HasIndex(x => new { x.ScheduleId, x.Date }).IsUnique();
            entity.Property(x => x.Date).HasColumnType("date");

            entity.HasOne(x => x.Schedule)
                .WithMany(x => x.Days)
                .HasForeignKey(x => x.ScheduleId)
                .OnDelete(DeleteBehavior.Cascade);
        });

        modelBuilder.Entity<WaterSupplyDayBlock>(entity =>
        {
            entity.ToTable("WaterSupplyDayBlocks");
            entity.HasKey(x => new { x.WaterSupplyDayId, x.BlockId });

            entity.HasOne(x => x.Day)
                .WithMany(x => x.BlockAssignments)
                .HasForeignKey(x => x.WaterSupplyDayId)
                .OnDelete(DeleteBehavior.Cascade);

            entity.HasOne(x => x.Block)
                .WithMany(x => x.DayAssignments)
                .HasForeignKey(x => x.BlockId)
                .OnDelete(DeleteBehavior.Restrict);
        });

        modelBuilder.Entity<PrayerTime>(entity =>
        {
            entity.ToTable("PrayerTimes");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Id).ValueGeneratedNever();
            entity.Property(x => x.Name).HasMaxLength(20).IsRequired();
            entity.HasIndex(x => x.Name).IsUnique();
            entity.Property(x => x.Time).HasMaxLength(5).IsRequired();
        });

        modelBuilder.Entity<ShuttleRoute>(entity =>
        {
            entity.ToTable("ShuttleRoutes");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Id).HasMaxLength(30);
            entity.Property(x => x.Origin).HasMaxLength(100).IsRequired();
            entity.Property(x => x.Destination).HasMaxLength(100).IsRequired();
        });

        modelBuilder.Entity<ShuttleDeparture>(entity =>
        {
            entity.ToTable("ShuttleDepartures");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Time).HasMaxLength(5).IsRequired();

            entity.HasOne(x => x.Route)
                .WithMany(x => x.Departures)
                .HasForeignKey(x => x.RouteId)
                .OnDelete(DeleteBehavior.Cascade);
        });

        modelBuilder.Entity<GymSession>(entity =>
        {
            entity.ToTable("GymSessions");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Title).HasMaxLength(100).IsRequired();
            entity.Property(x => x.Audience).HasMaxLength(10).IsRequired();
            entity.Property(x => x.StartTime).HasMaxLength(5).IsRequired();
            entity.Property(x => x.EndTime).HasMaxLength(5).IsRequired();
        });

        modelBuilder.Entity<ContactCategory>(entity =>
        {
            entity.ToTable("ContactCategories");
            entity.HasKey(x => x.Code);
            entity.Property(x => x.Code).HasMaxLength(50);
            entity.Property(x => x.Name).HasMaxLength(50).IsRequired();
            entity.Property(x => x.NormalizedName).HasMaxLength(100).IsRequired();
            entity.HasIndex(x => x.NormalizedName).IsUnique();
        });

        modelBuilder.Entity<Contact>(entity =>
        {
            entity.ToTable("Contacts");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Category).HasMaxLength(50).IsRequired();
            entity.Property(x => x.Name).HasMaxLength(100).IsRequired();
            entity.Property(x => x.Description).HasMaxLength(200);
            entity.Property(x => x.PhoneNumber).HasMaxLength(30);
            entity.Property(x => x.SecondaryNumber).HasMaxLength(30);
            entity.Property(x => x.WhatsAppNumber).HasMaxLength(16);
        });

        modelBuilder.Entity<Hospital>(entity =>
        {
            entity.ToTable("Hospitals");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Name).HasMaxLength(150).IsRequired();
            entity.Property(x => x.Address).HasMaxLength(250).IsRequired();
        });

        modelBuilder.Entity<NotificationTemplate>(entity =>
        {
            entity.ToTable("NotificationTemplates");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.TemplateKey).HasMaxLength(64).IsRequired();
            entity.HasIndex(x => x.TemplateKey).IsUnique();
            entity.Property(x => x.TemplateName).HasMaxLength(120).IsRequired();
            entity.Property(x => x.Category).HasMaxLength(80).IsRequired();
            entity.Property(x => x.DefaultTitle).HasMaxLength(120).IsRequired();
            entity.Property(x => x.DefaultMessage).HasMaxLength(500).IsRequired();
            entity.Property(x => x.DefaultFullDescription).HasMaxLength(4000);
            entity.Property(x => x.DefaultActionLabel).HasMaxLength(60);
            entity.Property(x => x.DefaultDeepLink).HasMaxLength(200);
        });

        modelBuilder.Entity<NotificationCampaign>(entity =>
        {
            entity.ToTable("NotificationCampaigns");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.Title).HasMaxLength(120).IsRequired();
            entity.Property(x => x.Message).HasMaxLength(500).IsRequired();
            entity.Property(x => x.FullDescription).HasMaxLength(8000);
            entity.Property(x => x.Category).HasMaxLength(80).IsRequired();
            entity.Property(x => x.ImageUrl).HasMaxLength(1000);
            entity.Property(x => x.ThumbnailUrl).HasMaxLength(1000);
            entity.Property(x => x.ActionLabel).HasMaxLength(60);
            entity.Property(x => x.DeepLink).HasMaxLength(200);
            entity.Property(x => x.RelatedEntityType).HasMaxLength(60);
            entity.Property(x => x.RelatedEntityId).HasMaxLength(80);
            entity.Property(x => x.Status).HasMaxLength(30).IsRequired();
            entity.Property(x => x.ScheduleType).HasMaxLength(40).IsRequired();
            entity.Property(x => x.Timezone).HasMaxLength(64).IsRequired();
            entity.Property(x => x.RecurrenceConfigurationJson).HasMaxLength(4000);
            entity.Property(x => x.TargetAudienceConfigurationJson).HasMaxLength(4000);
            entity.Property(x => x.LastError).HasMaxLength(2000);
            entity.HasIndex(x => x.Status);
            entity.HasIndex(x => x.CreatedAtUtc);

            entity.HasOne(x => x.Template)
                .WithMany()
                .HasForeignKey(x => x.TemplateId)
                .OnDelete(DeleteBehavior.SetNull);
        });

        modelBuilder.Entity<NotificationScheduleExecution>(entity =>
        {
            entity.ToTable("NotificationScheduleExecutions");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.OccurrenceKey).HasMaxLength(120).IsRequired();
            entity.Property(x => x.Status).HasMaxLength(30).IsRequired();
            entity.Property(x => x.FailureReason).HasMaxLength(2000);
            entity.HasIndex(x => new { x.CampaignId, x.OccurrenceKey }).IsUnique();
            entity.HasIndex(x => new { x.Status, x.ScheduledForUtc });

            entity.HasOne(x => x.Campaign)
                .WithMany(x => x.Executions)
                .HasForeignKey(x => x.CampaignId)
                .OnDelete(DeleteBehavior.Cascade);
        });

        modelBuilder.Entity<DevicePushToken>(entity =>
        {
            entity.ToTable("DevicePushTokens");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.DeviceId).HasMaxLength(80).IsRequired();
            entity.HasIndex(x => x.DeviceId).IsUnique();
            entity.Property(x => x.FcmToken).HasMaxLength(512);
            entity.Property(x => x.Platform).HasMaxLength(20).IsRequired();
            entity.Property(x => x.PreferredBlockId).HasMaxLength(10);
            entity.HasIndex(x => x.PreferredBlockId);
            entity.HasIndex(x => x.IsActive);
        });

        modelBuilder.Entity<DeviceNotification>(entity =>
        {
            entity.ToTable("DeviceNotifications");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.DeviceId).HasMaxLength(80).IsRequired();
            entity.Property(x => x.Title).HasMaxLength(120).IsRequired();
            entity.Property(x => x.Message).HasMaxLength(500).IsRequired();
            entity.Property(x => x.FullDescription).HasMaxLength(8000);
            entity.Property(x => x.Category).HasMaxLength(80).IsRequired();
            entity.Property(x => x.ImageUrl).HasMaxLength(1000);
            entity.Property(x => x.DeepLink).HasMaxLength(200);
            entity.Property(x => x.ActionLabel).HasMaxLength(60);
            entity.HasIndex(x => new { x.DeviceId, x.IsRead, x.CreatedAtUtc });
            entity.HasIndex(x => new { x.DeviceId, x.CampaignId, x.ScheduleExecutionId })
                .IsUnique()
                .HasFilter("[ScheduleExecutionId] IS NOT NULL");

            entity.HasOne(x => x.Campaign)
                .WithMany(x => x.DeviceNotifications)
                .HasForeignKey(x => x.CampaignId)
                .OnDelete(DeleteBehavior.Cascade);
        });

        modelBuilder.Entity<NotificationDelivery>(entity =>
        {
            entity.ToTable("NotificationDeliveries");
            entity.HasKey(x => x.Id);
            entity.Property(x => x.DeviceId).HasMaxLength(80).IsRequired();
            entity.Property(x => x.Provider).HasMaxLength(40).IsRequired();
            entity.Property(x => x.ProviderMessageId).HasMaxLength(200);
            entity.Property(x => x.DeliveryStatus).HasMaxLength(40).IsRequired();
            entity.Property(x => x.FailureReason).HasMaxLength(2000);
            entity.HasIndex(x => new { x.CampaignId, x.DeliveryStatus });
            entity.HasIndex(x => new { x.CampaignId, x.DeviceId, x.ScheduleExecutionId });

            entity.HasOne(x => x.Campaign)
                .WithMany(x => x.Deliveries)
                .HasForeignKey(x => x.CampaignId)
                .OnDelete(DeleteBehavior.Cascade);
        });
    }
}
