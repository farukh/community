using Community.Api.Data;
using Microsoft.EntityFrameworkCore.Infrastructure;
using Microsoft.EntityFrameworkCore.Migrations;

namespace communityApi.Migrations;

[DbContext(typeof(ApplicationDbContext))]
[Migration("20261226030000_AddPromotionTrial")]
public sealed class AddPromotionTrial : Migration
{
    protected override void Up(MigrationBuilder migrationBuilder)
    {
        migrationBuilder.CreateTable(
            name: "PromotionTrials",
            columns: table => new
            {
                Id = table.Column<int>(type: "int", nullable: false),
                DraftId = table.Column<Guid>(type: "uniqueidentifier", nullable: true),
                DesignHash = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: true),
                StartsAtUtc = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: true),
                EndsAtUtc = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: true),
                StoppedAtUtc = table.Column<DateTimeOffset>(type: "datetimeoffset", nullable: true),
                Version = table.Column<Guid>(type: "uniqueidentifier", nullable: false)
            },
            constraints: table => table.PrimaryKey("PK_PromotionTrials", x => x.Id));
        migrationBuilder.Sql("INSERT INTO [PromotionTrials] ([Id], [Version]) VALUES (1, '00000000-0000-0000-0000-000000000000')");
    }
    protected override void Down(MigrationBuilder migrationBuilder) =>
        migrationBuilder.DropTable(name: "PromotionTrials");
}
