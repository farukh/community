using Community.Api.Data;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace communityApi.Migrations;

[DbContext(typeof(ApplicationDbContext))]
[Migration("20261215120200_AddWaterReminderSettings")]
public sealed class AddWaterReminderSettings : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.CreateTable(
            name: "WaterReminderSettings",
            columns: table => new
            {
                Id = table.Column<int>(type: "int", nullable: false),
                DayBeforeMinutes = table.Column<int>(type: "int", nullable: false),
                DayBeforeMessage = table.Column<string>(type: "nvarchar(180)", maxLength: 180, nullable: false),
                SupplyDayMinutes = table.Column<int>(type: "int", nullable: false),
                SupplyDayMessage = table.Column<string>(type: "nvarchar(180)", maxLength: 180, nullable: false)
            },
            constraints: table => table.PrimaryKey("PK_WaterReminderSettings", x => x.Id));

        migrationBuilder.InsertData(
            table: "WaterReminderSettings",
            columns: new[] { "Id", "DayBeforeMinutes", "DayBeforeMessage", "SupplyDayMinutes", "SupplyDayMessage" },
            columnTypes: new[] { "int", "int", "nvarchar(180)", "int", "nvarchar(180)" },
            values: new object[]
            {
                1, 1200,
                "Pani kal supply hona hai ({block}). Motor chalani hai? Apne sector ka schedule check karein.",
                420,
                "Aaj aapke sector ({block}) mein pani ki supply hai. Check karein ke supply aa gayi hai ya nahi."
            });
    }

    protected override void Down(MigrationBuilder migrationBuilder) =>
        migrationBuilder.DropTable("WaterReminderSettings");
}
