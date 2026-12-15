using Community.Api.Data;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace communityApi.Migrations;

[DbContext(typeof(ApplicationDbContext))]
[Migration("20261215213000_AddNoDefaultBlockWaterReminder")]
public sealed class AddNoDefaultBlockWaterReminder : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.AddColumn<int>(
            name: "NoDefaultBlockMinutes",
            table: "WaterReminderSettings",
            type: "int",
            nullable: false,
            defaultValue: 600);
        migrationBuilder.AddColumn<string>(
            name: "NoDefaultBlockMessage",
            table: "WaterReminderSettings",
            type: "nvarchar(180)",
            maxLength: 180,
            nullable: false,
            defaultValue: "Water supply kab ani hay? Check in App…");
    }

    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropColumn(name: "NoDefaultBlockMinutes", table: "WaterReminderSettings");
        migrationBuilder.DropColumn(name: "NoDefaultBlockMessage", table: "WaterReminderSettings");
    }
}
