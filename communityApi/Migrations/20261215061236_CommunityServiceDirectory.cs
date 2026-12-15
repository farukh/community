using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace communityApi.Migrations
{
    /// <inheritdoc />
    public partial class CommunityServiceDirectory : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<string>(
                name: "EmergencyNumber",
                table: "Hospitals",
                type: "nvarchar(30)",
                maxLength: 30,
                nullable: true);

            migrationBuilder.AddColumn<DateOnly>(
                name: "EmergencyVerifiedOn",
                table: "Hospitals",
                type: "date",
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "ReceptionNumber",
                table: "Hospitals",
                type: "nvarchar(30)",
                maxLength: 30,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "SecondaryNumber",
                table: "Hospitals",
                type: "nvarchar(30)",
                maxLength: 30,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "SecondaryNumberLabel",
                table: "Hospitals",
                type: "nvarchar(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "WhatsAppNumber",
                table: "Hospitals",
                type: "nvarchar(16)",
                maxLength: 16,
                nullable: true);

            migrationBuilder.AddColumn<string>(
                name: "SecondaryNumberLabel",
                table: "Contacts",
                type: "nvarchar(40)",
                maxLength: 40,
                nullable: true);

            migrationBuilder.CreateTable(
                name: "CommunityServiceContacts",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "uniqueidentifier", nullable: false),
                    Name = table.Column<string>(type: "nvarchar(100)", maxLength: 100, nullable: false),
                    Label = table.Column<string>(type: "nvarchar(50)", maxLength: 50, nullable: true),
                    Phone = table.Column<string>(type: "nvarchar(32)", maxLength: 32, nullable: true),
                    SecondLabel = table.Column<string>(type: "nvarchar(50)", maxLength: 50, nullable: true),
                    SecondPhone = table.Column<string>(type: "nvarchar(32)", maxLength: 32, nullable: true),
                    WhatsAppPhone = table.Column<string>(type: "nvarchar(32)", maxLength: 32, nullable: true),
                    BookingUrl = table.Column<string>(type: "nvarchar(1000)", maxLength: 1000, nullable: true),
                    LastVerifiedOn = table.Column<DateOnly>(type: "date", nullable: true)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_CommunityServiceContacts", x => x.Id);
                });

            migrationBuilder.CreateTable(
                name: "CommunityServiceSections",
                columns: table => new
                {
                    Key = table.Column<string>(type: "nvarchar(64)", maxLength: 64, nullable: false),
                    Title = table.Column<string>(type: "nvarchar(100)", maxLength: 100, nullable: false),
                    Status = table.Column<string>(type: "nvarchar(24)", maxLength: 24, nullable: false),
                    Notice = table.Column<string>(type: "nvarchar(500)", maxLength: 500, nullable: true),
                    Hours = table.Column<string>(type: "nvarchar(250)", maxLength: 250, nullable: true),
                    DirectionsUrl = table.Column<string>(type: "nvarchar(1000)", maxLength: 1000, nullable: true),
                    FeaturedCategoryCode = table.Column<string>(type: "nvarchar(50)", maxLength: 50, nullable: true),
                    SortOrder = table.Column<int>(type: "int", nullable: false),
                    ContactIds = table.Column<string>(type: "nvarchar(1200)", maxLength: 1200, nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_CommunityServiceSections", x => x.Key);
                });
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "CommunityServiceContacts");

            migrationBuilder.DropTable(
                name: "CommunityServiceSections");

            migrationBuilder.DropColumn(
                name: "EmergencyNumber",
                table: "Hospitals");

            migrationBuilder.DropColumn(
                name: "EmergencyVerifiedOn",
                table: "Hospitals");

            migrationBuilder.DropColumn(
                name: "ReceptionNumber",
                table: "Hospitals");

            migrationBuilder.DropColumn(
                name: "SecondaryNumber",
                table: "Hospitals");

            migrationBuilder.DropColumn(
                name: "SecondaryNumberLabel",
                table: "Hospitals");

            migrationBuilder.DropColumn(
                name: "WhatsAppNumber",
                table: "Hospitals");

            migrationBuilder.DropColumn(
                name: "SecondaryNumberLabel",
                table: "Contacts");
        }
    }
}
