using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace Reader;

/// Strings in the user's language, from the tables convert-strings.ps1 makes out of the Apple apps' catalogues.
public static partial class Loc
{
    static Dictionary<string, string> table = new();
    public static string Language { get; private set; } = "en";
    public static IReadOnlyDictionary<string, string> Table => table;

    public static void Load()
    {
        var folder = Path.Combine(AppContext.BaseDirectory, "Strings");
        var available = new List<string> { "en" };
        try
        {
            using var index = JsonDocument.Parse(File.ReadAllText(Path.Combine(folder, "languages.json")));
            available = index.RootElement.GetProperty("languages").EnumerateArray().Select(l => l.GetString()!).ToList();
        }
        catch
        {
            // Only English then.
        }
        Language = Pick(available, CultureInfo.CurrentUICulture.Name);
        foreach (var code in new[] { Language, "en" })
        {
            try
            {
                table = JsonSerializer.Deserialize<Dictionary<string, string>>(File.ReadAllText(Path.Combine(folder, $"app-{code}.json"))) ?? new();
                Language = code;
                return;
            }
            catch
            {
                // Try the next.
            }
        }
    }

    static string Pick(List<string> available, string culture)
    {
        var tag = culture.ToLowerInvariant();
        if (tag.StartsWith("zh"))
        {
            var traditional = TraditionalChinese().IsMatch(tag);
            var choice = traditional ? "zh-Hant" : "zh-Hans";
            if (available.Contains(choice)) return choice;
        }
        var language = tag.Split('-')[0];
        return available.FirstOrDefault(code => code.ToLowerInvariant() == tag || code.ToLowerInvariant() == language) ?? "en";
    }

    /// The string for `key` in the catalogue `table`, with Apple-style placeholders (%@, %lld, %1$@) filled in order.
    public static string T(string table, string key, params object[] values) => Format(Loc.table.GetValueOrDefault($"{table}:{key}", key), values);

    public static string T(string key) => table.GetValueOrDefault(key, key);

    static string Format(string text, object[] values)
    {
        var index = 0;
        return Placeholder().Replace(text, match =>
        {
            var position = match.Groups[1].Success ? int.Parse(match.Groups[1].Value) - 1 : index++;
            return position < values.Length ? values[position]?.ToString() ?? "" : "";
        });
    }

    /// A compact elapsed time, such as "5m" or "5分", for content rows.
    public static string Relative(int value, string unit)
    {
        var language = Language.Split('-')[0];
        var suffix = (language, unit) switch
        {
            ("ja", "minute") => "分",
            ("ja", "hour") => "時間",
            ("zh", "minute") => "分钟",
            ("zh", "hour") => "小时",
            ("ko", "minute") => "분",
            ("ko", "hour") => "시간",
            (_, "minute") => "m",
            _ => "h",
        };
        return $"{value}{suffix}";
    }

    [GeneratedRegex(@"%(?:(\d+)\$)?(@|lld|ld|d|f|\.\d+f)")]
    private static partial Regex Placeholder();

    [GeneratedRegex("hant|tw|hk|mo")]
    private static partial Regex TraditionalChinese();
}
