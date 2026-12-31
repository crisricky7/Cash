using System.Text.RegularExpressions;
using Npgsql;

namespace Cash.Infrastructure.Persistence;

/// <summary>Reads where the database is, as Npgsql's "Host=...;Database=..." text or as the postgresql:// address that hosts such as Neon give.</summary>
public static partial class DatabaseConnection
{
    // A database that sleeps when nobody uses it closes the connections it had. Dropping them sooner avoids sending a query through a dead one.
    private const string Defaults = "Connection Idle Lifetime=60;";

    public static string Parse(string setting)
    {
        try
        {
            var address = Address().Match(setting);
            return address.Success ? FromAddress(new Uri(address.Value)) : new NpgsqlConnectionStringBuilder(Defaults + setting).ConnectionString;
        }
        catch (Exception ex) when (ex is ArgumentException or FormatException)
        {
            // The original error repeats the whole value, with the password, and it would end up in the host's logs.
            throw new InvalidOperationException("La variable de entorno ConnectionStrings__DefaultConnection no tiene un formato válido.");
        }
    }

    private static string FromAddress(Uri address)
    {
        var login = address.UserInfo.Split(':', 2).Select(Uri.UnescapeDataString).ToList();
        var connection = new NpgsqlConnectionStringBuilder(Defaults)
        {
            Host = address.Host,
            Database = Uri.UnescapeDataString(address.AbsolutePath.TrimStart('/')),
            Username = login[0],
            Password = login.ElementAtOrDefault(1)
        };
        if (address.Port > 0) connection.Port = address.Port;

        foreach (var option in address.Query.TrimStart('?').Split('&'))
        {
            var (name, value) = option.Split('=', 2) is [var n, var v] ? (n, Uri.UnescapeDataString(v)) : (option, "");
            if (name == "sslmode") connection.SslMode = Enum.Parse<SslMode>(value.Replace("-", ""), ignoreCase: true);
            if (name == "channel_binding") connection.ChannelBinding = Enum.Parse<ChannelBinding>(value, ignoreCase: true);
        }
        return connection.ConnectionString;
    }

    // It can come inside other text, such as psql '...' or DATABASE_URL="...".
    [GeneratedRegex("""postgres(ql)?://[^\s'"]+""")]
    private static partial Regex Address();
}
