using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace communityApi.Migrations
{
    /// <inheritdoc />
    public partial class ExpandPromotions : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropPrimaryKey(
                name: "PK_PromotionSlots",
                table: "PromotionSlots");

            migrationBuilder.AlterColumn<string>(
                name: "Placement",
                table: "PromotionSlots",
                type: "nvarchar(64)",
                maxLength: 64,
                nullable: false,
                oldClrType: typeof(string),
                oldType: "nvarchar(24)",
                oldMaxLength: 24);

            migrationBuilder.AddColumn<int>(
                name: "Lane",
                table: "PromotionSlots",
                type: "int",
                nullable: false,
                defaultValue: 1);

            migrationBuilder.AddColumn<bool>(
                name: "SharedHome",
                table: "Promotions",
                type: "bit",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<string>(
                name: "WhatsAppNumber",
                table: "Contacts",
                type: "nvarchar(16)",
                maxLength: 16,
                nullable: true);

            migrationBuilder.AddColumn<bool>(
                name: "AllowPromotions",
                table: "ContactCategories",
                type: "bit",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddPrimaryKey(
                name: "PK_PromotionSlots",
                table: "PromotionSlots",
                columns: new[] { "Placement", "Day", "Lane" });

            // Keep V1 bookings and payment history. V1 Home was exclusive, so
            // reserve all lanes for those dates without changing the booking.
            migrationBuilder.Sql("""
                UPDATE [ContactCategories] SET [AllowPromotions] = 1 WHERE [Code] = N'BusinessContacts';
                UPDATE [PromotionSlots] SET [Placement] = N'featured:BusinessContacts'
                    WHERE [Placement] = N'featured-business';
                INSERT INTO [PromotionSlots] ([Placement], [Day], [Lane], [PromotionId])
                    SELECT s.[Placement], s.[Day], n.[Lane], s.[PromotionId]
                    FROM [PromotionSlots] s CROSS JOIN (VALUES (2), (3)) n([Lane])
                    WHERE s.[Placement] = N'home' AND s.[Lane] = 1;
                """);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            // Do not discard V1.1 data during a downgrade. Use the pre-upgrade
            // staging backup if a downgrade with new data is necessary.
            migrationBuilder.Sql("""
                IF EXISTS (SELECT 1 FROM [Promotions] WHERE [SharedHome] = 1)
                   OR EXISTS (SELECT 1 FROM [PromotionSlots]
                       WHERE [Placement] NOT IN (N'home', N'featured:BusinessContacts')
                          OR ([Placement] = N'featured:BusinessContacts' AND [Lane] <> 1))
                   OR EXISTS (SELECT 1 FROM [Contacts] WHERE [WhatsAppNumber] IS NOT NULL)
                   OR EXISTS (SELECT 1 FROM [ContactCategories]
                       WHERE [AllowPromotions] <> CASE WHEN [Code] = N'BusinessContacts' THEN 1 ELSE 0 END)
                    THROW 50011, 'V1.1 data exists; restore the approved backup instead of downgrading.', 1;
                DELETE FROM [PromotionSlots] WHERE [Placement] = N'home' AND [Lane] <> 1;
                UPDATE [PromotionSlots] SET [Placement] = N'featured-business'
                    WHERE [Placement] = N'featured:BusinessContacts';
                """);

            migrationBuilder.DropPrimaryKey(
                name: "PK_PromotionSlots",
                table: "PromotionSlots");

            migrationBuilder.DropColumn(
                name: "Lane",
                table: "PromotionSlots");

            migrationBuilder.DropColumn(
                name: "SharedHome",
                table: "Promotions");

            migrationBuilder.DropColumn(
                name: "WhatsAppNumber",
                table: "Contacts");

            migrationBuilder.DropColumn(
                name: "AllowPromotions",
                table: "ContactCategories");

            migrationBuilder.AlterColumn<string>(
                name: "Placement",
                table: "PromotionSlots",
                type: "nvarchar(24)",
                maxLength: 24,
                nullable: false,
                oldClrType: typeof(string),
                oldType: "nvarchar(64)",
                oldMaxLength: 64);

            migrationBuilder.AddPrimaryKey(
                name: "PK_PromotionSlots",
                table: "PromotionSlots",
                columns: new[] { "Placement", "Day" });
        }
    }
}
