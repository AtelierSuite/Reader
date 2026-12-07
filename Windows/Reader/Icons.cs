namespace Reader;

/// Segoe Fluent stand-ins for the SF Symbols the Apple apps store as list icons.
public static class Icons
{
    public static readonly (string Symbol, string Glyph)[] ListIcons =
    [
        ("newspaper", ""), ("book.closed", ""), ("globe", ""), ("megaphone", ""),
        ("flame", ""), ("bolt", ""), ("magnifyingglass", ""), ("laptopcomputer", ""),
        ("iphone", ""), ("cpu", ""), ("wifi", ""), ("atom", ""),
        ("stethoscope", ""), ("sportscourt", ""), ("trophy", ""), ("bicycle", ""),
        ("film", ""), ("tv", ""), ("camera", ""), ("sparkles", ""),
        ("music.note", ""), ("headphones", ""), ("mic.fill", ""), ("fork.knife", ""),
        ("cart", ""), ("pawprint", ""), ("leaf", ""), ("tree", ""),
        ("airplane", ""), ("car", ""), ("house", ""), ("briefcase", ""),
        ("chart.line.uptrend.xyaxis", ""), ("dollarsign.circle", ""), ("heart", ""), ("star", ""),
        ("gamecontroller", ""), ("paintpalette", ""), ("person.2", ""), ("bubble.left.and.bubble.right", ""),
    ];

    public static string ListGlyph(string? symbol)
    {
        if (symbol == null) return "";
        foreach (var (name, glyph) in ListIcons)
        {
            if (name == symbol || symbol.StartsWith(name + ".")) return glyph;
        }
        if (symbol.StartsWith("play.rectangle")) return "\uE714";
        return "";
    }
}
