using Community.Api.Data;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace communityApi.Migrations;

[DbContext(typeof(ApplicationDbContext))]
[Migration("20261223092000_AddDailyUtilities")]
public sealed class AddDailyUtilities : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) =>
        migrationBuilder.CreateTable(
            name: "DailyUtilityReadings",
            columns: table => new
            {
                Key = table.Column<string>(type: "nvarchar(32)", maxLength: 32, nullable: false),
                Value = table.Column<decimal>(type: "decimal(12,2)", nullable: false),
                EffectiveOn = table.Column<DateOnly>(type: "date", nullable: false),
                ValidThrough = table.Column<DateOnly>(type: "date", nullable: false),
                SourceName = table.Column<string>(type: "nvarchar(200)", maxLength: 200, nullable: false),
                SourceUrl = table.Column<string>(type: "nvarchar(1000)", maxLength: 1000, nullable: false),
                Station = table.Column<string>(type: "nvarchar(120)", maxLength: 120, nullable: true),
                VerifiedAtUtc = table.Column<DateTime>(type: "datetime2", nullable: false),
                Visible = table.Column<bool>(type: "bit", nullable: false),
            },
            constraints: table => table.PrimaryKey("PK_DailyUtilityReadings", x => x.Key));
    protected override void Down(MigrationBuilder migrationBuilder) => migrationBuilder.DropTable("DailyUtilityReadings");
}
