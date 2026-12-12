import AppKit
import Hanami

/// The display style menu, shared by the toolbar and the View menu.
extension BrowserWindowController {

    var displayStyleContext: ContentStyleContext? {
        let location = history.current
        guard location.styleKey != nil else { return nil }
        let articles = ContentQuery(feedManager: feedManager).articles(for: location)
        return ContentStyleContext(location: location, articles: articles, feedManager: feedManager)
    }

    func refreshDisplayStyleItem() {
        let location = history.current
        guard location.styleKey != nil else {
            toolbarController.updateDisplayStyleItem(context: nil)
            return
        }
        Task { [weak self] in
            guard let self else { return }
            let articles = await ContentQuery(feedManager: feedManager).loadArticles(for: location)
            guard history.current == location else { return }
            toolbarController.updateDisplayStyleItem(
                context: ContentStyleContext(location: location, articles: articles, feedManager: feedManager)
            )
        }
    }

    func populateDisplayStyleMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let context = displayStyleContext else { return }
        let current = context.effectiveStyle
        for (index, section) in context.menuSections.enumerated() {
            if index > 0 {
                menu.addItem(.separator())
            }
            menu.addItem(.sectionHeader(title: section.title))
            for style in section.styles {
                let item = ActionMenuItem(style.localizedName, symbolName: style.symbol) { [weak self] in
                    self?.applyDisplayStyle(style)
                }
                item.state = style == current ? .on : .off
                menu.addItem(item)
            }
        }
        if let titleLinesItem = titleLinesItem(for: current) {
            menu.addItem(.separator())
            menu.addItem(titleLinesItem)
        }
    }

    private func titleLinesItem(for style: FeedDisplayStyle) -> NSMenuItem? {
        let options = DisplayStyleOptions.stored(for: style)
        guard let currentLines = options.resolvedTitleLineSelection(for: style) else { return nil }
        let item = NSMenuItem()
        item.title = String(localized: "StyleOption.TitleLines", table: "Articles")
        let submenu = NSMenu()
        for lines in DisplayStyleOptions.titleLineChoices {
            let choice = ActionMenuItem(lines.formatted()) { [weak self] in
                self?.applyTitleLines(lines, to: style)
            }
            choice.state = lines == currentLines ? .on : .off
            submenu.addItem(choice)
        }
        if style.supportsUnlimitedTitleLines {
            let choice = ActionMenuItem(String(localized: "StyleOption.Unlimited", table: "Articles")) { [weak self] in
                self?.applyTitleLines(DisplayStyleOptions.unlimitedLinesValue, to: style)
            }
            choice.state = currentLines == DisplayStyleOptions.unlimitedLinesValue ? .on : .off
            submenu.addItem(choice)
        }
        item.submenu = submenu
        return item
    }

    func applyTitleLines(_ lines: Int, to style: FeedDisplayStyle) {
        var options = DisplayStyleOptions.stored(for: style)
        options.setTitleLines(lines, for: style)
        options.save(for: style)
        splitViewController.detailViewController.reloadStyle(at: history.current)
    }

    func applyDisplayStyle(_ style: FeedDisplayStyle) {
        displayStyleContext?.save(style, in: feedManager)
        splitViewController.detailViewController.reloadStyle(at: history.current)
        refreshDisplayStyleItem()
    }
}

/// Fills the View menu's Display Style submenu from whichever window is key.
final class DisplayStyleMenuDelegate: NSObject, NSMenuDelegate {

    static let shared = DisplayStyleMenuDelegate()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        (NSApp.keyWindow?.windowController as? BrowserWindowController)?.populateDisplayStyleMenu(menu)
    }
}
