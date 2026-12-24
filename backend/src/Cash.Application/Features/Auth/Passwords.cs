using System.Security.Cryptography;
using System.Text;
using Cash.Domain;

namespace Cash.Application.Features.Auth;

public static class Passwords
{
    private const int MinLength = 8;
    // Without characters that look alike, because people copy the code by hand.
    private const string CodeAlphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";

    public static void RequireValid(string? password)
    {
        if ((password ?? "").Length < MinLength)
            throw new InvalidRequestException($"La contraseña debe tener al menos {MinLength} caracteres.");
    }

    /// <summary>A code like ABCD-EFGH-JKMN-PQRS. Only its hash is stored, so it can be shown once.</summary>
    public static string NewRecoveryCode() =>
        string.Join('-', Enumerable.Range(0, 4).Select(_ => RandomNumberGenerator.GetString(CodeAlphabet, 4)));

    // A plain hash is enough: the code is random, with about 79 bits, so it cannot be guessed like a password.
    public static string HashRecoveryCode(string code) => Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(Normalize(code))));

    public static bool VerifyRecoveryCode(string? code, string? hash) =>
        hash is not null && CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(HashRecoveryCode(code ?? "")), Encoding.ASCII.GetBytes(hash));

    private static string Normalize(string code) =>
        new(code.ToUpperInvariant().Where(char.IsAsciiLetterOrDigit).ToArray());
}
