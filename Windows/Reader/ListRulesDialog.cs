using System.Text.Json;
using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Reader.Engine;

namespace Reader;

/// A list's rules: the keywords content must have, and the keywords and authors it hides.
public sealed class ListRulesDialog : ContentDialog
{
    public bool Saved { get; private set; }

    ListRulesDialog() { }

    public static async Task<ListRulesDialog?> Load(EngineClient engine, long listId)
    {
        var result = await engine.Call("listRules", new JsonObject { ["id"] = listId });
        if (!result.Ok) return null;
        var dialog = new ListRulesDialog();
        dialog.Build(engine, listId, result.Result);
        return dialog;
    }

    void Build(EngineClient engine, long listId, JsonElement rules)
    {
        Title = Loc.T("Lists", "ListRules.Title");
        PrimaryButtonText = Loc.T("Shared.Done");
        CloseButtonText = Loc.T("Shared.Cancel");
        DefaultButton = ContentDialogButton.Primary;
        Resources["ContentDialogMaxWidth"] = 600.0;

        List<string> Words(string name) => rules.GetProperty(name).EnumerateArray().Select(word => word.GetString()!).ToList();
        var allowed = Words("allowedKeywords");
        var muted = Words("mutedKeywords");
        var authors = Words("mutedAuthors");
        var add = Loc.T("Feeds", "FeedRules.Add");
        var page = Forms.Page();
        page.Width = 520;
        page.Children.Add(Forms.WordList(Loc.T("Feeds", "FeedRules.AllowedKeywords"), Loc.T("Feeds", "FeedRules.AllowedKeywordPlaceholder"), add,
            Loc.T("Lists", "ListRules.AllowedKeywords.Footer"), allowed, _ => { }));
        page.Children.Add(Forms.WordList(Loc.T("Feeds", "FeedRules.MutedKeywords"), Loc.T("Feeds", "FeedRules.KeywordPlaceholder"), add,
            Loc.T("Lists", "ListRules.MutedKeywords.Footer"), muted, _ => { }));
        page.Children.Add(Forms.WordList(Loc.T("Feeds", "FeedRules.MutedAuthors"), Loc.T("Feeds", "FeedRules.AuthorPlaceholder"), add,
            Loc.T("Lists", "ListRules.MutedAuthors.Footer"), authors, _ => { }, Words("authors")));
        Content = new ScrollViewer { Content = page, MaxHeight = 560, Padding = new Thickness(0, 0, 14, 0) };

        static JsonArray Array(List<string> words) => new(words.Select(word => (JsonNode)word!).ToArray());
        PrimaryButtonClick += async (_, e) =>
        {
            var deferral = e.GetDeferral();
            var result = await engine.Call("saveListRules", new JsonObject
            {
                ["id"] = listId,
                ["allowedKeywords"] = Array(allowed),
                ["mutedKeywords"] = Array(muted),
                ["mutedAuthors"] = Array(authors),
            });
            Saved = result.Ok;
            if (!result.Ok) e.Cancel = true;
            deferral.Complete();
        };
    }
}
