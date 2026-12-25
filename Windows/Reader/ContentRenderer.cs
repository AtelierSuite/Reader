using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;

namespace Reader;

/// Builds the reader from Hanami's content blocks, as the Mac's ContentBlockView does.
public static partial class ContentRenderer
{
    const double BodySize = 15;

    public static IEnumerable<UIElement> Blocks(JsonElement blocks, Action<string> openLink)
    {
        foreach (var block in blocks.EnumerateArray())
        {
            var element = Block(block, openLink);
            if (element != null) yield return element;
        }
    }

    static UIElement? Block(JsonElement block, Action<string> openLink)
    {
        switch (block.GetProperty("type").GetString())
        {
            case "text":
                return Text(block.GetProperty("text").GetString() ?? "", openLink);
            case "image":
                return Picture(block.GetProperty("url").GetString());
            case "code":
                return Code(block.GetProperty("text").GetString() ?? "");
            case "math":
                return Code(block.GetProperty("text").GetString() ?? "");
            case "table":
                return Table(block);
            case "definitions":
                return Definitions(block, openLink);
            case "youtube":
                var id = block.GetProperty("id").GetString();
                return LinkCard("", "YouTube", $"https://www.youtube.com/watch?v={id}", openLink);
            case "video":
            case "audio":
            case "link":
            case "embed":
                var url = block.GetProperty("url").GetString() ?? "";
                var glyph = block.GetProperty("type").GetString() switch { "audio" => "", "video" => "", _ => "" };
                var label = Json.String(block, "provider") ?? (Uri.TryCreate(url, UriKind.Absolute, out var uri) ? uri.Host : url);
                return LinkCard(glyph, label, url, openLink);
            default:
                return null;
        }
    }

    public static RichTextBlock Text(string markdown, Action<string> openLink, double size = BodySize)
    {
        var text = new RichTextBlock { FontSize = size, LineHeight = size * 1.6, IsTextSelectionEnabled = true, TextWrapping = TextWrapping.Wrap };
        var paragraph = new Paragraph();
        var lines = markdown.Split('\n');
        for (var index = 0; index < lines.Length; index++)
        {
            if (index > 0) paragraph.Inlines.Add(new LineBreak());
            var (line, scale) = lines[index] switch
            {
                var l when l.StartsWith("### ") => (l[4..], 1.15),
                var l when l.StartsWith("## ") => (l[3..], 1.35),
                var l when l.StartsWith("# ") => (l[2..], 1.6),
                var l => (l, 1.0),
            };
            if (scale == 1.0)
            {
                foreach (var inline in Inlines(line, openLink, size)) paragraph.Inlines.Add(inline);
                continue;
            }
            var heading = new Span { FontSize = size * scale, FontWeight = FontWeights.SemiBold };
            foreach (var inline in Inlines(line, openLink, size * scale)) heading.Inlines.Add(inline);
            paragraph.Inlines.Add(heading);
        }
        text.Blocks.Add(paragraph);
        return text;
    }

    /// Inline Markdown as Hanami writes it: **bold**, *italic*, `code`, [links](url), backslash
    /// escapes, and {{RUBY}}base{{RT}}reading{{/RUBY}} annotations.
    static IEnumerable<Inline> Inlines(string markdown, Action<string> openLink, double size)
    {
        var bold = false;
        var italic = false;
        var buffer = new StringBuilder();
        var index = 0;

        Run Flush()
        {
            var run = new Run { Text = buffer.ToString() };
            if (bold) run.FontWeight = FontWeights.SemiBold;
            if (italic) run.FontStyle = Windows.UI.Text.FontStyle.Italic;
            buffer.Clear();
            return run;
        }

        while (index < markdown.Length)
        {
            var character = markdown[index];
            if (character == '\\' && index + 1 < markdown.Length && IsPunctuation(markdown[index + 1]))
            {
                buffer.Append(markdown[index + 1]);
                index += 2;
                continue;
            }
            if (markdown.AsSpan(index).StartsWith("{{RUBY}}"))
            {
                var match = Ruby().Match(markdown, index);
                if (match.Success && match.Index == index)
                {
                    if (buffer.Length > 0) yield return Flush();
                    yield return RubyInline(match.Groups[1].Value, match.Groups[2].Value, size);
                    index += match.Length;
                    continue;
                }
            }
            if (markdown.AsSpan(index).StartsWith("{{INLINEIMG}}"))
            {
                var match = InlineImg().Match(markdown, index);
                if (match.Success && match.Index == index)
                {
                    if (buffer.Length > 0) yield return Flush();
                    yield return InlineImageElement(match.Groups[1].Value, size);
                    index += match.Length;
                    continue;
                }
            }
            if (character == '`')
            {
                var end = markdown.IndexOf('`', index + 1);
                if (end > index)
                {
                    if (buffer.Length > 0) yield return Flush();
                    yield return new Run { Text = markdown[(index + 1)..end], FontFamily = new FontFamily("Cascadia Mono, Consolas") };
                    index = end + 1;
                    continue;
                }
            }
            if (character == '[')
            {
                var match = Link().Match(markdown, index);
                if (match.Success && match.Index == index)
                {
                    if (buffer.Length > 0) yield return Flush();
                    var link = new Hyperlink();
                    var target = match.Groups[2].Value;
                    link.Click += (_, _) => openLink(target);
                    foreach (var inline in Inlines(match.Groups[1].Value, openLink, size)) link.Inlines.Add(inline);
                    yield return link;
                    index += match.Length;
                    continue;
                }
            }
            if (character == '*' || character == '_')
            {
                var doubled = index + 1 < markdown.Length && markdown[index + 1] == character;
                if (doubled)
                {
                    if (buffer.Length > 0) yield return Flush();
                    bold = !bold;
                    index += 2;
                    continue;
                }
                if (character == '*' || IsWordBoundary(markdown, index))
                {
                    if (buffer.Length > 0) yield return Flush();
                    italic = !italic;
                    index += 1;
                    continue;
                }
            }
            buffer.Append(character);
            index += 1;
        }
        if (buffer.Length > 0) yield return Flush();
    }

    static bool IsPunctuation(char character) => char.IsPunctuation(character) || char.IsSymbol(character);

    static bool IsWordBoundary(string text, int index) =>
        index == 0 || index == text.Length - 1 || !char.IsLetterOrDigit(text[index - 1]) || !char.IsLetterOrDigit(text[index + 1]);

    static Inline RubyInline(string text, string reading, double size)
    {
        var stack = new StackPanel { Orientation = Orientation.Vertical };
        stack.Children.Add(new TextBlock { Text = reading, FontSize = size * 0.5, HorizontalAlignment = HorizontalAlignment.Center, Opacity = 0.8 });
        stack.Children.Add(new TextBlock { Text = text, FontSize = size, HorizontalAlignment = HorizontalAlignment.Center });
        return new InlineUIContainer { Child = stack };
    }

    static UIElement? Picture(string? url)
    {
        var source = FeedIcons.Image(url, 1440);
        if (source == null) return null;
        var image = new Image { Source = source, Stretch = Stretch.Uniform, MaxHeight = 900, HorizontalAlignment = HorizontalAlignment.Center };
        return new Border { CornerRadius = new CornerRadius(8), Child = image, HorizontalAlignment = HorizontalAlignment.Center };
    }

    static UIElement Code(string code) => new Border
    {
        Background = (Brush)Application.Current.Resources["SubtleFillColorSecondaryBrush"],
        CornerRadius = new CornerRadius(6),
        Padding = new Thickness(12, 10, 12, 10),
        Child = new ScrollViewer
        {
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollMode = ScrollMode.Enabled,
            VerticalScrollMode = ScrollMode.Disabled,
            Content = new TextBlock { Text = code, FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 12.5, IsTextSelectionEnabled = true },
        },
    };

    static UIElement Table(JsonElement block)
    {
        var header = block.GetProperty("header").EnumerateArray().Select(cell => cell.GetString() ?? "").ToList();
        var rows = block.GetProperty("rows").EnumerateArray().Select(row => row.EnumerateArray().Select(cell => cell.GetString() ?? "").ToList()).ToList();
        var columns = Math.Max(header.Count, rows.Count == 0 ? 0 : rows.Max(row => row.Count));
        var grid = new Grid { ColumnSpacing = 0 };
        for (var column = 0; column < columns; column++) grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var allRows = new List<(List<string> Cells, bool IsHeader)>();
        if (header.Count > 0) allRows.Add((header, true));
        allRows.AddRange(rows.Select(row => (row, false)));
        var stroke = (Brush)Application.Current.Resources["DividerStrokeColorDefaultBrush"];
        for (var row = 0; row < allRows.Count; row++)
        {
            grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            for (var column = 0; column < allRows[row].Cells.Count; column++)
            {
                var cell = new Border
                {
                    BorderBrush = stroke,
                    BorderThickness = new Thickness(0, 0, 0, 1),
                    Padding = new Thickness(10, 6, 10, 6),
                    Child = new TextBlock
                    {
                        Text = allRows[row].Cells[column],
                        TextWrapping = TextWrapping.Wrap,
                        MaxWidth = 280,
                        FontWeight = allRows[row].IsHeader ? FontWeights.SemiBold : FontWeights.Normal,
                        IsTextSelectionEnabled = true,
                    },
                };
                Grid.SetRow(cell, row);
                Grid.SetColumn(cell, column);
                grid.Children.Add(cell);
            }
        }
        return new ScrollViewer
        {
            HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            HorizontalScrollMode = ScrollMode.Enabled,
            VerticalScrollMode = ScrollMode.Disabled,
            Content = grid,
        };
    }

    static UIElement Definitions(JsonElement block, Action<string> openLink)
    {
        var stack = new StackPanel { Spacing = 6 };
        foreach (var item in block.GetProperty("items").EnumerateArray())
        {
            stack.Children.Add(new TextBlock { Text = item.GetProperty("term").GetString(), FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
            foreach (var definition in item.GetProperty("definitions").EnumerateArray())
            {
                var text = Text(definition.GetString() ?? "", openLink);
                text.Margin = new Thickness(16, 0, 0, 0);
                stack.Children.Add(text);
            }
        }
        return stack;
    }

    public static UIElement LinkCard(string glyph, string label, string url, Action<string> openLink)
    {
        var button = new Button
        {
            HorizontalAlignment = HorizontalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Left,
            Padding = new Thickness(12, 10, 12, 10),
        };
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        row.Children.Add(new FontIcon { Glyph = glyph, FontSize = 16 });
        var labels = new StackPanel();
        labels.Children.Add(new TextBlock { Text = label, FontWeight = FontWeights.SemiBold });
        labels.Children.Add(new TextBlock
        {
            Text = url,
            TextTrimming = TextTrimming.CharacterEllipsis,
            Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"],
            Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
        });
        row.Children.Add(labels);
        button.Content = row;
        button.Click += (_, _) => openLink(url);
        return button;
    }

    static Inline InlineImageElement(string payload, double size)
    {
        var separator = payload.IndexOf('|');
        var url = separator >= 0 ? payload[..separator] : payload;
        var alt = separator >= 0 ? payload[(separator + 1)..] : "";
        if (FeedIcons.Image(url, (int)(size * 2)) is { } source)
        {
            var height = size * 1.2;
            var image = new Image
            {
                Source = source,
                Height = height,
                Stretch = Stretch.Uniform,
                Margin = new Thickness(1, 0, 1, -height * 0.12),
            };
            if (!string.IsNullOrEmpty(alt)) ToolTipService.SetToolTip(image, alt);
            return new InlineUIContainer { Child = image };
        }
        return new Run { Text = alt };
    }

    [GeneratedRegex(@"\{\{RUBY\}\}(.*?)\{\{RT\}\}(.*?)\{\{/RUBY\}\}")]
    private static partial Regex Ruby();

    [GeneratedRegex(@"\{\{INLINEIMG\}\}(.+?)\{\{/INLINEIMG\}\}")]
    private static partial Regex InlineImg();

    [GeneratedRegex(@"\[((?:[^\[\]]|\\\]|\\\[)*)\]\(([^)\s]+)\)")]
    private static partial Regex Link();
}
