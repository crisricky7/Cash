using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Query.SqlExpressions;

namespace Cash.Infrastructure.Persistence;

/// <summary>Text in small letters and without accents, to compare what people write. The app does the same in money.dart.</summary>
public static class PlainText
{
    // The capitals are here too, because lower() leaves them as they are in some databases.
    private const string Accented = "ÁÉÍÓÚÜÑáéíóúü";
    private const string Plain = "aeiouuñaeiouu";

    public static string Of(string text) =>
        string.Concat(text.Trim().ToLowerInvariant().Select(c => Accented.IndexOf(c) is >= 0 and var i ? Plain[i] : c));

    /// <summary>The same as <see cref="Of"/>, inside a query.</summary>
    public static string Sql(string text) => throw new InvalidOperationException("Only for queries.");

    public static void Register(ModelBuilder modelBuilder) =>
        modelBuilder.HasDbFunction(typeof(PlainText).GetMethod(nameof(Sql))!).HasTranslation(arguments =>
        {
            var text = arguments[0];
            SqlExpression Call(string name, params SqlExpression[] values) =>
                new SqlFunctionExpression(name, values, nullable: true, values.Select(_ => true), typeof(string), text.TypeMapping);
            return Call("translate", Call("lower", text), new SqlConstantExpression(Accented, text.TypeMapping), new SqlConstantExpression(Plain, text.TypeMapping));
        });
}
