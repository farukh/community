using Community.Api.Data;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace communityApi.Migrations;

[DbContext(typeof(ApplicationDbContext))]
[Migration("20261224160000_AddPromotionCampaignDrafts")]
public sealed class AddPromotionCampaignDrafts : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.AddColumn<string>(name: "CampaignOffer", table: "Promotions",
            type: "nvarchar(80)", maxLength: 80, nullable: true);
        migrationBuilder.CreateTable(
            name: "PromotionPreviewDrafts",
            columns: table => new
            {
                Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                ContactId = table.Column<int>(type: "int", nullable: false),
                ShowVisitingCard = table.Column<bool>(type: "bit", nullable: false),
                HomeImage = table.Column<byte[]>(type: "varbinary(max)", nullable: true),
                CampaignOffer = table.Column<string>(type: "nvarchar(80)", maxLength: 80, nullable: true),
                TokenHash = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: true),
                ExpiresAtUtc = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: true),
                UpdatedAtUtc = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: false),
                Converted = table.Column<bool>(type: "bit", nullable: false),
                Version = table.Column<Guid>(type: "uniqueidentifier", nullable: false)
            },
            constraints: table => table.PrimaryKey("PK_PromotionPreviewDrafts", x => x.Id));
        migrationBuilder.CreateIndex(name: "IX_PromotionPreviewDrafts_TokenHash", table: "PromotionPreviewDrafts", column: "TokenHash");
    }

    protected override void Down(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.DropTable(name: "PromotionPreviewDrafts");
        migrationBuilder.DropColumn(name: "CampaignOffer", table: "Promotions");
    }
}
