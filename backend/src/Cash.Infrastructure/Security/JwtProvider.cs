using System.IdentityModel.Tokens.Jwt;
using System.Security.Claims;
using System.Security.Cryptography;
using System.Text;
using Cash.Domain.Entities;
using Cash.Domain.Interfaces;
using Microsoft.Extensions.Configuration;
using Microsoft.IdentityModel.Tokens;

namespace Cash.Infrastructure.Security;

public class JwtProvider(IConfiguration configuration) : IJwtProvider
{
    public string GenerateToken(User user) => Sign(TimeSpan.FromDays(30),
        new Claim(JwtRegisteredClaimNames.Sub, user.Id.ToString()),
        new Claim(JwtRegisteredClaimNames.Email, user.Email),
        new Claim("fullName", user.FullName),
        new Claim("householdId", user.HouseholdId.ToString()),
        new Claim(ICurrentUser.SessionVersionClaim, user.SessionVersion.ToString()),
        new Claim(ClaimTypes.Role, user.Role));

    // Longer, because a child cannot sign in again without an adult. An adult can unlink the device at any time.
    public string GenerateToken(Child child) => Sign(TimeSpan.FromDays(365),
        new Claim(ICurrentUser.ChildIdClaim, child.Id.ToString()),
        new Claim("householdId", child.HouseholdId.ToString()),
        new Claim(ICurrentUser.SessionVersionClaim, child.SessionVersion.ToString()));

    private string Sign(TimeSpan lifetime, params Claim[] claims)
    {
        var secret = configuration["Jwt:Secret"]
            ?? throw new InvalidOperationException("Falta la variable de entorno Jwt__Secret.");
        var key = new SymmetricSecurityKey(Encoding.UTF8.GetBytes(secret));
        var creds = new SigningCredentials(key, SecurityAlgorithms.HmacSha256);

        var token = new JwtSecurityToken(
            issuer: "Cash.Api",
            audience: "Cash.Mobile",
            claims: claims,
            expires: DateTime.UtcNow.Add(lifetime),
            signingCredentials: creds);

        return new JwtSecurityTokenHandler().WriteToken(token);
    }

    private const int Iterations = 600_000;
    private const int SaltSize = 16;
    private const int KeySize = 32;

    public string HashPassword(string password)
    {
        var salt = RandomNumberGenerator.GetBytes(SaltSize);
        var key = Rfc2898DeriveBytes.Pbkdf2(password, salt, Iterations, HashAlgorithmName.SHA256, KeySize);
        return $"pbkdf2-sha256${Iterations}${Convert.ToBase64String(salt)}${Convert.ToBase64String(key)}";
    }

    public bool VerifyPassword(string password, string hash)
    {
        var parts = hash.Split('$');
        if (parts is not ["pbkdf2-sha256", var iterations, var salt, var expected]) return false;
        var expectedKey = Convert.FromBase64String(expected);
        var key = Rfc2898DeriveBytes.Pbkdf2(password, Convert.FromBase64String(salt), int.Parse(iterations), HashAlgorithmName.SHA256, expectedKey.Length);
        return CryptographicOperations.FixedTimeEquals(key, expectedKey);
    }
}
