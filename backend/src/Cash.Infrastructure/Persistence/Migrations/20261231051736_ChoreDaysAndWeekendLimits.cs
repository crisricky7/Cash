using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace Cash.Infrastructure.Persistence.Migrations
{
    /// <inheritdoc />
    public partial class ChoreDaysAndWeekendLimits : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<int>(
                name: "Days",
                table: "Chores",
                type: "integer",
                nullable: false,
                // The chores saved before are for every day.
                defaultValue: 127);

            migrationBuilder.AddColumn<bool>(
                name: "HasWeekendLimits",
                table: "Children",
                type: "boolean",
                nullable: false,
                defaultValue: false);

            migrationBuilder.AddColumn<int>(
                name: "WeekendAllowedFromMinute",
                table: "Children",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "WeekendAllowedToMinute",
                table: "Children",
                type: "integer",
                nullable: true);

            migrationBuilder.AddColumn<int>(
                name: "WeekendDailyLimitMinutes",
                table: "Children",
                type: "integer",
                nullable: true);
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropColumn(
                name: "Days",
                table: "Chores");

            migrationBuilder.DropColumn(
                name: "HasWeekendLimits",
                table: "Children");

            migrationBuilder.DropColumn(
                name: "WeekendAllowedFromMinute",
                table: "Children");

            migrationBuilder.DropColumn(
                name: "WeekendAllowedToMinute",
                table: "Children");

            migrationBuilder.DropColumn(
                name: "WeekendDailyLimitMinutes",
                table: "Children");
        }
    }
}
