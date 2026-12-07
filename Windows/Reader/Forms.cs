using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace Reader;

/// The grouped-form pieces the Mac's sheets are built from: titled cards of rows with an optional footer.
public static class Forms
{
    public static Brush Secondary => (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"];

    public static StackPanel Page() => new() { Spacing = 18, Padding = new Thickness(2, 4, 2, 8) };

    public static UIElement Section(string? header, IEnumerable<UIElement> rows, string? footer = null)
    {
        var section = new StackPanel { Spacing = 6 };
        if (!string.IsNullOrEmpty(header))
        {
            section.Children.Add(new TextBlock { Text = header, Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"] });
        }
        var card = new StackPanel
        {
            Spacing = 10,
            Padding = new Thickness(14, 12, 14, 12),
            CornerRadius = new CornerRadius(8),
            Background = (Brush)Application.Current.Resources["CardBackgroundFillColorDefaultBrush"],
            BorderBrush = (Brush)Application.Current.Resources["CardStrokeColorDefaultBrush"],
            BorderThickness = new Thickness(1),
        };
        foreach (var row in rows) card.Children.Add(row);
        section.Children.Add(card);
        if (!string.IsNullOrEmpty(footer))
        {
            section.Children.Add(new TextBlock { Text = footer, TextWrapping = TextWrapping.Wrap, Foreground = Secondary, Style = (Style)Application.Current.Resources["CaptionTextBlockStyle"] });
        }
        return section;
    }

    public static UIElement Row(string label, UIElement control)
    {
        var grid = new Grid { ColumnSpacing = 16 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.Children.Add(new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center, TextWrapping = TextWrapping.Wrap });
        if (control is FrameworkElement element) element.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn((FrameworkElement)control, 1);
        grid.Children.Add(control);
        return grid;
    }

    public static TextBlock Note(string text) => new() { Text = text, TextWrapping = TextWrapping.Wrap, Foreground = Secondary };

    public static ComboBox Choice(IEnumerable<(string Id, string Name)> options, string selected, Action<string> changed, double width = 220)
    {
        var box = new ComboBox { MinWidth = width };
        foreach (var (id, name) in options) box.Items.Add(new ComboBoxItem { Content = name, Tag = id });
        box.SelectedItem = box.Items.Cast<ComboBoxItem>().FirstOrDefault(item => (string)item.Tag == selected) ?? box.Items.FirstOrDefault();
        box.SelectionChanged += (_, _) =>
        {
            if (box.SelectedItem is ComboBoxItem { Tag: string id }) changed(id);
        };
        return box;
    }

    public static ToggleSwitch Switch(bool on, Action<bool> changed)
    {
        var toggle = new ToggleSwitch { IsOn = on, OnContent = "", OffContent = "", MinWidth = 0 };
        toggle.Toggled += (_, _) => changed(toggle.IsOn);
        return toggle;
    }

    /// A text field whose value is committed when it loses focus or Enter is pressed.
    public static TextBox Field(string text, string? placeholder, Action<string> committed, bool multiline = false)
    {
        var box = new TextBox { Text = text, PlaceholderText = placeholder ?? "", AcceptsReturn = multiline, TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap };
        if (multiline) box.MinHeight = 72;
        var last = text;
        void Commit()
        {
            if (box.Text == last) return;
            last = box.Text;
            committed(box.Text);
        }
        box.LostFocus += (_, _) => Commit();
        box.KeyDown += (_, e) =>
        {
            if (multiline || e.Key != Windows.System.VirtualKey.Enter) return;
            e.Handled = true;
            Commit();
        };
        return box;
    }

    /// An editable list of words with a field to add more, as the rules tabs have.
    public static UIElement WordList(string header, string placeholder, string addLabel, string? footer, List<string> words,
        Action<List<string>> changed, IEnumerable<string>? suggestions = null)
    {
        var items = new StackPanel { Spacing = 4 };
        var suggestionPanel = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        var input = new TextBox { PlaceholderText = placeholder };
        var add = new Button { Content = addLabel, IsEnabled = false };
        var suggested = suggestions?.ToList() ?? [];

        void Render()
        {
            items.Children.Clear();
            foreach (var word in words.ToList())
            {
                var row = new Grid();
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                row.Children.Add(new TextBlock { Text = word, VerticalAlignment = VerticalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis });
                var remove = new Button { Content = new FontIcon { Glyph = "", FontSize = 11 }, Padding = new Thickness(8, 6, 8, 6), Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent), BorderThickness = new Thickness(0) };
                remove.Click += (_, _) =>
                {
                    words.Remove(word);
                    changed(words);
                    Render();
                };
                Grid.SetColumn(remove, 1);
                row.Children.Add(remove);
                items.Children.Add(row);
            }
            suggestionPanel.Children.Clear();
            foreach (var suggestion in suggested.Where(s => !words.Contains(s)).Take(8))
            {
                var chip = new Button { Content = suggestion, CornerRadius = new CornerRadius(12), Padding = new Thickness(10, 3, 10, 4) };
                chip.Click += (_, _) =>
                {
                    words.Add(suggestion);
                    changed(words);
                    Render();
                };
                suggestionPanel.Children.Add(chip);
            }
        }

        void Add()
        {
            var word = input.Text.Trim();
            if (word.Length == 0 || words.Contains(word)) return;
            words.Add(word);
            input.Text = "";
            changed(words);
            Render();
        }

        input.TextChanged += (_, _) => add.IsEnabled = input.Text.Trim().Length > 0;
        input.KeyDown += (_, e) =>
        {
            if (e.Key != Windows.System.VirtualKey.Enter) return;
            e.Handled = true;
            Add();
        };
        add.Click += (_, _) => Add();
        var entry = new Grid { ColumnSpacing = 8 };
        entry.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        entry.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        entry.Children.Add(input);
        Grid.SetColumn(add, 1);
        entry.Children.Add(add);
        Render();
        var rows = new List<UIElement> { entry };
        if (suggested.Count > 0) rows.Add(new ScrollViewer { Content = suggestionPanel, HorizontalScrollMode = ScrollMode.Enabled, HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden, VerticalScrollMode = ScrollMode.Disabled });
        rows.Add(items);
        return Section(header, rows, footer);
    }
}
