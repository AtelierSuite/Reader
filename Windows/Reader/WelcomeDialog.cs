using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;

namespace Reader;

/// The Mac's first-launch welcome: what Reader does, shown once.
public sealed class WelcomeDialog : ContentDialog
{
    public const string CompletedKey = "Onboarding.Completed";

    public WelcomeDialog()
    {
        PrimaryButtonText = Loc.T("Onboarding", "Continue");
        DefaultButton = ContentDialogButton.Primary;
        Resources["ContentDialogMaxWidth"] = 600.0;

        var page = new StackPanel { Spacing = 22, Width = 480, Padding = new Thickness(8, 8, 8, 0) };
        var heading = new StackPanel { Spacing = 12 };
        heading.Children.Add(new Image { Source = new BitmapImage(new Uri(Path.Combine(AppContext.BaseDirectory, "Assets", "Reader.png"))), Width = 64, Height = 64, HorizontalAlignment = HorizontalAlignment.Left });
        heading.Children.Add(new TextBlock { Text = Loc.T("Onboarding", "Welcome.Title.%@", "Reader"), Style = (Style)Application.Current.Resources["TitleTextBlockStyle"], TextWrapping = TextWrapping.Wrap });
        page.Children.Add(heading);
        foreach (var (glyph, key) in new[] { ("", "Feature.Feeds"), ("", "Feature.ViewStyles"), ("", "Feature.Podcasts") })
        {
            var row = new Grid { ColumnSpacing = 14 };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(32) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.Children.Add(new FontIcon { Glyph = glyph, FontSize = 22, VerticalAlignment = VerticalAlignment.Top, Foreground = (Brush)Application.Current.Resources["AccentTextFillColorPrimaryBrush"] });
            var text = new StackPanel { Spacing = 2 };
            text.Children.Add(new TextBlock { Text = Loc.T("Onboarding", key), Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"] });
            text.Children.Add(new TextBlock { Text = Loc.T("Onboarding", key + ".Description"), TextWrapping = TextWrapping.Wrap, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
            Grid.SetColumn(text, 1);
            row.Children.Add(text);
            page.Children.Add(row);
        }
        Content = page;
    }
}
