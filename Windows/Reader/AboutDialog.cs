using System.Reflection;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;

namespace Reader;

/// The Mac's About window: the app, its version and source code, then the open source software
/// this build bundles, each license folded under its project.
public sealed class AboutDialog : ContentDialog
{
    static readonly (string Name, string License, string Text)[] Dependencies =
    [
        ("SponsorBlock", "CC BY-NC-SA 4.0",
            """
Uses SponsorBlock data licensed under CC BY-NC-SA 4.0 from https://sponsor.ajay.app/.
"""),
        ("SQLite", "Public Domain",
            """
SQLite is in the public domain. See https://sqlite.org/copyright.html
"""),
        ("SQLite.swift", "MIT License",
            """
(The MIT License)

Copyright (c) 2014-2015 Stephen Celis <stephen@stephencelis.com>

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""),
        ("Swift", "Apache License 2.0 with Runtime Library Exception",
            """
Copyright (c) Apple Inc. and the Swift project authors

Licensed under the Apache License, Version 2.0 with Runtime Library Exception. See https://swift.org/LICENSE.txt
"""),
        ("swift-crypto", "Apache License 2.0",
            """
Copyright (c) Apple Inc. and the SwiftCrypto project authors

Licensed under the Apache License, Version 2.0. You may obtain a copy of the License at

http://www.apache.org/licenses/LICENSE-2.0
"""),
        ("SwiftSoup", "MIT License",
            """
The MIT License

Copyright (c) 2009-2025 Jonathan Hedley <https://jsoup.org/>
Swift port copyright (c) 2016-2025 Nabil Chatbi

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""),
        ("Windows App SDK", "MIT License",
            """
Copyright (c) Microsoft Corporation.

Licensed under the MIT License. See https://github.com/microsoft/WindowsAppSDK/blob/main/LICENSE
"""),
    ];

    public AboutDialog()
    {
        Title = Loc.T("Mac", "Menu.About", "Reader");
        CloseButtonText = Loc.T("Shared.Done");
        DefaultButton = ContentDialogButton.Close;
        Resources["ContentDialogMaxWidth"] = 640.0;

        var informational = Assembly.GetExecutingAssembly().GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion ?? "";
        var parts = informational.Split('+');
        var version = Loc.T("Mac", "About.Version %@ %@", parts[0], parts.Length > 1 ? parts[1] : "Windows");

        var identity = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 18 };
        identity.Children.Add(new Image { Source = new BitmapImage(new Uri(Path.Combine(AppContext.BaseDirectory, "Assets", "Reader.png"))), Width = 72, Height = 72 });
        var text = new StackPanel { Spacing = 4, VerticalAlignment = VerticalAlignment.Center };
        text.Children.Add(new TextBlock { Text = "Reader", Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"] });
        text.Children.Add(new TextBlock { Text = version, IsTextSelectionEnabled = true, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"] });
        text.Children.Add(new HyperlinkButton { Content = Loc.T("More.SourceCode"), NavigateUri = new Uri("https://github.com/AtelierSuite/Reader"), Padding = new Thickness(0) });
        identity.Children.Add(text);

        var attributions = new StackPanel { Spacing = 6 };
        attributions.Children.Add(new TextBlock { Text = Loc.T("More.Attribution"), Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"], Margin = new Thickness(0, 8, 0, 4) });
        foreach (var (name, license, licenseText) in Dependencies)
        {
            var header = new Grid();
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            header.Children.Add(new TextBlock { Text = name });
            var licenseLabel = new TextBlock { Text = license, Foreground = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"], Margin = new Thickness(12, 0, 0, 0) };
            Grid.SetColumn(licenseLabel, 1);
            header.Children.Add(licenseLabel);
            attributions.Children.Add(new Expander
            {
                Header = header,
                HorizontalAlignment = HorizontalAlignment.Stretch,
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
                Content = new TextBlock { Text = licenseText.Trim(), FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 11, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true },
            });
        }

        var page = new StackPanel { Spacing = 12, Width = 560 };
        page.Children.Add(identity);
        page.Children.Add(attributions);
        Content = new ScrollViewer { Content = page, MaxHeight = 520, Padding = new Thickness(0, 0, 14, 0) };
    }
}
