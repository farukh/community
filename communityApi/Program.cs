
using System.Text;
using System.Threading.RateLimiting;
using Community.Api.Data;
using Community.Api.Models;
using Community.Api.Models.WaterSupply;
using Community.Api.Services;
using Community.Api.Services.Notifications;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.AspNetCore.Identity;
using Microsoft.AspNetCore.RateLimiting;
using Microsoft.Data.SqlClient;
using Microsoft.EntityFrameworkCore;
using Microsoft.IdentityModel.Tokens;

var builder = WebApplication.CreateBuilder(args);
builder.Services.AddSingleton(TimeProvider.System);

// 1. Register controllers and API documentation
builder.Services.AddControllers();
builder.Services.AddOpenApi();

// 2. Register SQL Server database
var connectionString = builder.Configuration.GetConnectionString("DefaultConnection");
#if NEIGHBORHUB_STAGING
// Require the existing staging DB before registration or startup migration.
if (string.IsNullOrWhiteSpace(connectionString) ||
    !string.Equals(new SqlConnectionStringBuilder(connectionString).InitialCatalog,
        "db86872", StringComparison.OrdinalIgnoreCase))
{
    throw new InvalidOperationException("The database does not match the staging guard.");
}
#elif NEIGHBORHUB_PRODUCTION
// The guarded production artifact must not point at the staging database.
if (string.IsNullOrWhiteSpace(connectionString) ||
    !string.Equals(new SqlConnectionStringBuilder(connectionString).InitialCatalog,
        "db86319", StringComparison.OrdinalIgnoreCase))
{
    throw new InvalidOperationException("The database does not match the production guard.");
}
#endif
builder.Services.AddDbContext<ApplicationDbContext>(options =>
    options.UseSqlServer(connectionString));

// 3. Register password hashing and JWT token services
builder.Services.AddScoped<
    IPasswordHasher<Admin>,
    PasswordHasher<Admin>>();

builder.Services.AddScoped<TokenService>();

// 4. Configure JWT authentication
var jwtKey = builder.Configuration["Jwt:Key"]
    ?? throw new InvalidOperationException(
        "Configure Jwt:Key before starting the API.");

if (Encoding.UTF8.GetByteCount(jwtKey) < 32)
{
    throw new InvalidOperationException(
        "JWT signing key must contain at least 32 bytes.");
}

var jwtIssuer = builder.Configuration["Jwt:Issuer"]
    ?? throw new InvalidOperationException(
        "Configure Jwt:Issuer.");

var jwtAudience = builder.Configuration["Jwt:Audience"]
    ?? throw new InvalidOperationException(
        "Configure Jwt:Audience.");

builder.Services
    .AddAuthentication(JwtBearerDefaults.AuthenticationScheme)
    .AddJwtBearer(options =>
    {
        options.Events = new JwtBearerEvents { OnTokenValidated = OperatorAccess.ValidateSessionAsync };
        options.TokenValidationParameters =
            new TokenValidationParameters
            {
                ValidateIssuer = true,
                ValidIssuer = jwtIssuer,

                ValidateAudience = true,
                ValidAudience = jwtAudience,

                ValidateIssuerSigningKey = true,
                IssuerSigningKey = new SymmetricSecurityKey(
                    Encoding.UTF8.GetBytes(jwtKey)),

                ValidateLifetime = true,
                ClockSkew = TimeSpan.FromSeconds(30)
            };
    });

builder.Services.AddAuthorization();
// Bound load on the anonymous best-effort reporting endpoint without retaining IPs.
builder.Services.AddRateLimiter(options =>
{
    options.RejectionStatusCode = StatusCodes.Status429TooManyRequests;
#if NEIGHBORHUB_STAGING
    // Shared narrow limit for capability lookups; no IP or token tracking.
    options.AddFixedWindowLimiter("private-sponsor-preview", settings =>
    {
        settings.PermitLimit = 120;
        settings.Window = TimeSpan.FromMinutes(1);
        settings.QueueLimit = 0;
    });
#endif
    options.AddFixedWindowLimiter("home-sponsor-stats", settings =>
    {
        settings.PermitLimit = 180;
        settings.Window = TimeSpan.FromMinutes(1);
        settings.QueueLimit = 0;
    });
});
builder.Services.AddScoped<WaterSupplyService>();

builder.Services.Configure<FirebaseOptions>(
    builder.Configuration.GetSection(FirebaseOptions.SectionName));
builder.Services.AddHttpClient("fcm");
builder.Services.AddSingleton<NotificationScheduleCalculator>();
builder.Services.AddScoped<NotificationAudienceService>();
builder.Services.AddScoped<FcmPushService>();
builder.Services.AddScoped<NotificationDispatchService>();
builder.Services.AddScoped<NotificationCampaignService>();
#if !NEIGHBORHUB_STAGING
builder.Services.AddHostedService<NotificationDispatchWorker>();
#endif
builder.Services.AddSingleton(TimeProvider.System);
builder.Services.AddScoped<NotificationRetentionService>();
#if !NEIGHBORHUB_STAGING
builder.Services.AddHostedService<NotificationRetentionWorker>();
#endif

builder.Services.AddCors(options =>
{
    // Flutter web (Chrome/Edge) calls this API from another origin
    // (localhost:xxxxx or the hosted website). Without these headers the
    // browser blocks every fetch and the UI shows a generic connection error.
    options.AddPolicy("Frontend", policy =>
        policy.AllowAnyOrigin()
            .AllowAnyHeader()
            .AllowAnyMethod()
            .SetPreflightMaxAge(TimeSpan.FromHours(1)));
});

var app = builder.Build();

// 5. Development API documentation
if (app.Environment.IsDevelopment())
{
    app.MapOpenApi();
}

// 6. Configure the HTTP request pipeline.
// HTTPS is terminated by the host (usama498.bsite.net). Redirecting again inside
// the app makes every request bounce between http and https.
// CORS must run before auth so preflight OPTIONS succeeds for anonymous GETs
// (water schedule, water supply, shuttle, etc.).

#if NEIGHBORHUB_STAGING
app.Use(async (context, next) =>
{
    if (context.Request.Path.StartsWithSegments("/api/notifications") ||
        context.Request.Path.StartsWithSegments("/api/admin/notifications") ||
        context.Request.Path.StartsWithSegments("/api/admin/notification-templates"))
    {
        context.Response.StatusCode = StatusCodes.Status404NotFound;
        return;
    }

    await next();
});
#endif

app.UseCors("Frontend");
app.UseRateLimiter();

app.UseAuthentication();
app.UseAuthorization();

// 7. Register controller routes
app.MapControllers();

// Site root is the Flutter web app (hosted under /web/). Without this, `/`
// falls through to Kestrel as an empty 404 and looks like a blank page.
app.MapGet("/", () => Results.Redirect("/web/"));

using (var scope = app.Services.CreateScope())
{
    var db = scope.ServiceProvider
        .GetRequiredService<ApplicationDbContext>();

    var hasher = scope.ServiceProvider
        .GetRequiredService<IPasswordHasher<Admin>>();

    var logger = app.Logger;
    var connection = db.Database.GetDbConnection();

    logger.LogInformation(
        "Admin bootstrap is using database {Database} on {DataSource}.",
        connection.Database,
        connection.DataSource);

    // Apply pending EF migrations before any seed queries (e.g. WaterSupplySocieties).
    // Without this, a new deploy crashes on startup and IIS returns 502.5.
    await db.Database.MigrateAsync();
    logger.LogInformation("Database migrations are up to date.");

    var email = app.Configuration["BootstrapAdmin:Email"];
    var password = app.Configuration["BootstrapAdmin:Password"];

    if (string.IsNullOrWhiteSpace(email) ||
        string.IsNullOrWhiteSpace(password))
    {
        logger.LogWarning(
            "Bootstrap admin was not created because BootstrapAdmin:Email or BootstrapAdmin:Password is not configured.");
    }
    else
    {
        try
        {
            if (!await db.Database.CanConnectAsync())
            {
                throw new InvalidOperationException(
                    "Bootstrap admin seeding could not connect to the configured database.");
            }

            var normalizedEmail = Admin.NormalizeEmail(email);

            var exists = await db.Admins
                .AnyAsync(a => a.Email == normalizedEmail);

            if (!exists)
            {
                var admin = new Admin
                {
                    Email = normalizedEmail,
                    PasswordHash = string.Empty,
                    IsActive = true
                };

                admin.PasswordHash = hasher.HashPassword(
                    admin,
                    password);

                db.Admins.Add(admin);
                await db.SaveChangesAsync();

                logger.LogInformation(
                    "Bootstrap admin created for {Email}.",
                    normalizedEmail);
            }
            else
            {
                logger.LogInformation(
                    "Bootstrap admin already exists for {Email}.",
                    normalizedEmail);
            }
        }
        catch (DbUpdateException ex) when (IsDuplicateAdminEmail(ex))
        {
            logger.LogWarning(
                "Bootstrap admin was not inserted because that email is already stored.");
        }
        catch (Exception ex)
        {
            logger.LogError(
                ex,
                "Bootstrap admin seeding failed for database {Database} on {DataSource}.",
                connection.Database,
                connection.DataSource);
            throw;
        }
    }

    await SeedWaterScheduleAsync(db, logger);
    await SeedWaterSupplySocietiesAndBlocksAsync(db, logger);
    // Societies/blocks must exist before content seeder creates schedule day-blocks.
    await CommunityContentSeeder.SeedAsync(db, logger);
    await NotificationTemplateSeeder.SeedAsync(db, logger);
}

static async Task SeedWaterScheduleAsync(
    ApplicationDbContext db,
    ILogger logger)
{
    WaterSchedule[] defaults =
    [
        new() { Id = 1, Day = "Monday", Time = "9:00 AM – 11:00 AM & 4:00 PM - 8:00 PM", Status = "Open" },
        new() { Id = 2, Day = "Tuesday", Time = "9:00 AM – 11:00 AM & 4:00 PM - 8:00 PM", Status = "Open" },
        new() { Id = 3, Day = "Wednesday", Time = "9:00 AM – 11:00 AM & 4:00 PM - 8:00 PM", Status = "Open" },
        new() { Id = 4, Day = "Thursday", Time = "9:00 AM – 11:00 AM & 4:00 PM - 8:00 PM", Status = "Open" },
        new() { Id = 5, Day = "Friday", Time = "9:00 AM – 11:00 AM & 4:00 PM - 8:00 PM", Status = "Open" },
        new() { Id = 6, Day = "Saturday", Time = "9:00 AM – 11:00 AM & 4:00 PM - 8:00 PM", Status = "Open" },
        new() { Id = 0, Day = "Sunday", Time = "9:00 AM – 11:00 AM & 4:00 PM - 8:00 PM", Status = "Open" }
    ];

    try
    {
        if (!await db.Database.CanConnectAsync())
        {
            throw new InvalidOperationException(
                "Water schedule seeding could not connect to the configured database.");
        }

        var existingIds = await db.WaterSchedules
            .Select(item => item.Id)
            .ToListAsync();

        var missing = defaults
            .Where(item => !existingIds.Contains(item.Id))
            .ToList();

        if (missing.Count == 0)
        {
            logger.LogInformation(
                "Water schedule already has {Count} stored days.",
                existingIds.Count);
            return;
        }

        db.WaterSchedules.AddRange(missing);
        await db.SaveChangesAsync();

        logger.LogInformation(
            "Stored {Count} water schedule days.",
            missing.Count);
    }
    catch (Exception ex)
    {
        logger.LogError(ex, "Water schedule seeding failed.");
        throw;
    }
}

static async Task SeedWaterSupplySocietiesAndBlocksAsync(
    ApplicationDbContext db,
    ILogger logger)
{
    WaterSupplySociety[] societies =
    [
        new() { Id = "oleander", Name = "Oleander" },
        new() { Id = "lilly", Name = "Lilly" },
    ];

    var existingSocietyIds = await db.WaterSupplySocieties
        .Select(x => x.Id)
        .ToListAsync();

    var missingSocieties = societies
        .Where(s => !existingSocietyIds.Contains(s.Id))
        .ToList();

    if (missingSocieties.Count > 0)
    {
        db.WaterSupplySocieties.AddRange(missingSocieties);
        await db.SaveChangesAsync();
        logger.LogInformation(
            "Stored {Count} water supply societies.",
            missingSocieties.Count);
    }

    // Both societies use A–E; preserve existing blocks and assignments.
    var desiredBlocks = new List<WaterSupplyBlock>();
    foreach (var society in societies)
    {
        var prefix = society.Id == "oleander" ? "OLE" : "LIL";
        var letters = WaterSupplyService.LettersForSociety(society.Id);
        foreach (var letter in letters)
        {
            desiredBlocks.Add(new WaterSupplyBlock
            {
                Id = $"{prefix}-{letter}",
                SocietyId = society.Id,
                Letter = letter,
                Name = $"{society.Name} Block {letter}",
            });
        }
    }

    var existingBlockIds = await db.WaterSupplyBlocks
        .Select(x => x.Id)
        .ToListAsync();

    var missingBlocks = desiredBlocks
        .Where(b => !existingBlockIds.Contains(b.Id))
        .ToList();

    if (missingBlocks.Count == 0)
        return;

    db.WaterSupplyBlocks.AddRange(missingBlocks);
    await db.SaveChangesAsync();

    logger.LogInformation(
        "Stored {Count} water supply blocks.",
        missingBlocks.Count);
}

static bool IsDuplicateAdminEmail(DbUpdateException exception) =>
    exception.InnerException is SqlException sqlException &&
    sqlException.Number is 2601 or 2627;

app.Run();
