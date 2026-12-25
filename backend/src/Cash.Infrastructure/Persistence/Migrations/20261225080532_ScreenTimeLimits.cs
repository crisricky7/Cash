using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Cash.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class ScreenTimeLimits : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "AllowedFromMinute",
                table: "Children",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "AllowedToMinute",
                table: "Children",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "DailyLimitMinutes",
                table: "Children",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<DateOnly>(
                name: "UsageDay",
                table: "Children",
                type: "date",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "UsageDayMinutes",
                table: "Children",
                type: "integer",
                nullable: false,
                defaultValue: 0);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "AllowedFromMinute",
                table: "Children");

            migrationBuilder.DropColumn(
                name: "AllowedToMinute",
                table: "Children");

            migrationBuilder.DropColumn(
                name: "DailyLimitMinutes",
                table: "Children");

            migrationBuilder.DropColumn(
                name: "UsageDay",
                table: "Children");

            migrationBuilder.DropColumn(
                name: "UsageDayMinutes",
                table: "Children");
        }
    }
}
