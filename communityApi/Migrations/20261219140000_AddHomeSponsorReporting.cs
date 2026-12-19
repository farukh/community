using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace communityApi.Migrations;

public partial class AddHomeSponsorReporting : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.CreateTable(
            name: "HomeSponsorDays",
            columns: table => new
            {
                PromotionId = table.Column<int>(type: "int", nullable: false),
                Day = table.Column<DateOnly>(type: "date", nullable: false),
                Impressions = table.Column<int>(type: "int", nullable: false),
                CallTaps = table.Column<int>(type: "int", nullable: false),
                WhatsAppTaps = table.Column<int>(type: "int", nullable: false),
            },
            constraints: table =>
            {
                table.PrimaryKey("PK_HomeSponsorDays", x => new { x.PromotionId, x.Day });
                table.ForeignKey("FK_HomeSponsorDays_Promotions_PromotionId", x => x.PromotionId,
                    "Promotions", "Id", onDelete: ReferentialAction.Cascade);
            });
    }

    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropTable("HomeSponsorDays");
    }
}
