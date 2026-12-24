using Community.Api.Data;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace communityApi.Migrations;

[DbContext(typeof(ApplicationDbContext))]
[Migration("20261224132000_AddDailyUtilitySyncProvenance")]
public sealed class AddDailyUtilitySyncProvenance : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder) =>
        migrationBuilder.AddColumn<bool>(name: "AllowsAutomaticUpdates", table: "DailyUtilityReadings",
            type: "bit", nullable: false, defaultValue: false);

    protected override void Down(MigrationBuilder migrationBuilder) =>
        migrationBuilder.DropColumn(name: "AllowsAutomaticUpdates", table: "DailyUtilityReadings");
}
