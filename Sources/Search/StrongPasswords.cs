using System.Security.Cryptography;
using System.Text.Json.Serialization;

namespace Search.Core;

public sealed partial class Preferences
{
    [JsonPropertyName(StrongPasswords.Key)]
    public bool GeneratesPasswords { get; set; }
}

public static class StrongPasswords
{
    public const string Key = "passwords.generate";
    public const string MenuLabel = "Suggest strong password";
    public const int Length = 20;

    private const string Alphabet = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!#$%&*+-=?@^_";

    public static bool CanOffer(bool enabled, bool isPrivate, bool mainFrame, Uri? address) =>
        enabled && !isPrivate && mainFrame &&
        address is { IsAbsoluteUri: true, Scheme: "https", Host.Length: > 0, UserInfo.Length: 0 };

    public static string Generate()
    {
        Span<char> password = stackalloc char[Length];
        int groups;
        // Resampling preserves a uniform distribution among strings with all four classes.
        do
        {
            groups = 0;
            for (var index = 0; index < password.Length; index++)
            {
                var character = Alphabet[RandomNumberGenerator.GetInt32(Alphabet.Length)];
                password[index] = character;
                groups |= character switch
                {
                    >= 'a' and <= 'z' => 1,
                    >= 'A' and <= 'Z' => 2,
                    >= '0' and <= '9' => 4,
                    _ => 8
                };
            }
        } while (groups != 15);
        return new string(password);
    }
}
