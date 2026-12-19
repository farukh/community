using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace communityApi.Migrations;

public partial class AddHomeSponsorCreative : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.AddColumn<byte[]>("HomeImage", "Promotions",
            type: "varbinary(max)", nullable: true);
        migrationBuilder.AddColumn<bool>("ShowVisitingCard", "Promotions",
            type: "bit", nullable: false, defaultValue: false);
    }

    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropColumn("HomeImage", "Promotions");
        migrationBuilder.DropColumn("ShowVisitingCard", "Promotions");
    }
}
