using System.Globalization;
using System.Text;
using Cash.Application;
using Cash.Domain.Entities;
using Cash.Domain.Enums;
using Cash.Domain.Interfaces;

namespace Cash.Api;

public static class CsvExportEndpoint
{
    public static void MapExportEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/reports/export-csv", ([AsParameters] TransactionQuery query, IUnitOfWork uow, HouseholdCalendar calendar) =>
        {
            var movements = uow.Transactions.StreamAsync(query.ToFilter(calendar));
            return Results.Stream(output => WriteAsync(output, movements, calendar), "text/csv", "Cash_Reporte.csv");
        }).RequireAuthorization();
    }

    private static async Task WriteAsync(Stream output, IAsyncEnumerable<Transaction> movements, HouseholdCalendar calendar)
    {
        await using var writer = new StreamWriter(output, new UTF8Encoding(encoderShouldEmitUTF8Identifier: false));
        await writer.WriteLineAsync("Fecha,Tipo,Categoria,Descripcion,Cuenta,Miembro,Monto_USD");
        await foreach (var t in movements)
        {
            var tipo = t.Type switch
            {
                TransactionType.Income => "INGRESO",
                TransactionType.Transfer => "TRANSFERENCIA",
                _ => "GASTO"
            };
            var fecha = calendar.ToLocal(t.Date).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
            var monto = t.Amount.ToString("F2", CultureInfo.InvariantCulture);
            await writer.WriteLineAsync($"{fecha},{tipo},{EscapeField(t.Category?.Name)},{EscapeField(t.Description)},{EscapeField(t.Account?.Name)},{EscapeField(t.MemberName)},{monto}");
        }
    }

    private static string EscapeField(string? value)
    {
        if (string.IsNullOrEmpty(value)) return string.Empty;
        return value.IndexOfAny([',', '"', '\n', '\r']) >= 0
            ? $"\"{value.Replace("\"", "\"\"")}\""
            : value;
    }
}
