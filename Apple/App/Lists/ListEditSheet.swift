import SwiftUI
import Hanami

struct ListEditSheet: View {

    @Environment(FeedManager.self) var feedManager
    @SheetDismiss var dismiss

    let list: FeedList?

    @State private var name = ""
    @State private var selectedIcon = ListIcon.newspaper.rawValue
    @State private var useDefaultDisplayStyle: Bool = true
    @State private var selectedStyle: FeedDisplayStyle = .inbox
    @State private var selectedFeedIDs: Set<Int64> = []
    @State private var feedSearchText = ""
    @State private var hasInitialized = false
    @FocusState private var isNameFieldFocused: Bool

    private var trimmedFeedSearchText: String {
        feedSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredFeeds: [Feed] {
        guard !trimmedFeedSearchText.isEmpty else { return feedManager.feeds }
        return feedManager.feeds.filter { feed in
            feed.title.localizedCaseInsensitiveContains(trimmedFeedSearchText)
                || feed.displayDomain.localizedCaseInsensitiveContains(trimmedFeedSearchText)
        }
    }

    private var resolvedDisplayStyle: String? {
        useDefaultDisplayStyle ? nil : selectedStyle.rawValue
    }

    private var isEditing: Bool { list != nil }

    private var isFilteringFeeds: Bool {
        showsBottomFeedSearch && !trimmedFeedSearchText.isEmpty
    }

    private var showsBottomFeedSearch: Bool {
        #if os(macOS)
        false
        #else
        !isEditing && !feedManager.feeds.isEmpty
        #endif
    }

    private var nameAlreadyExists: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        return feedManager.lists.contains { existing in
            existing.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame
            && existing.id != (list?.id ?? -1)
        }
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && !nameAlreadyExists
    }

    var body: some View {
        NavigationStack {
            Form {
                if !isFilteringFeeds {
                    Section {
                        TextField(
                            String(localized: "ListEdit.NamePlaceholder", table: "Lists"),
                            text: $name,
                            prompt: Text(String(localized: "ListEdit.NamePlaceholder", table: "Lists"))
                        )
                        .labelsHidden()
                        .focused($isNameFieldFocused)
                        if nameAlreadyExists {
                            Text(String(localized: "ListEdit.NameExists", table: "Lists"))
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }

                    Section(String(localized: "ListEdit.Icon", table: "Lists")) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHGrid(
                                rows: Array(repeating: GridItem(.fixed(44), spacing: 12), count: 4),
                                spacing: 12
                            ) {
                                ForEach(ListIcon.allCases) { icon in
                                    Button {
                                        selectedIcon = icon.rawValue
                                    } label: {
                                        Image(systemName: icon.rawValue)
                                            .font(.title2)
                                            .frame(width: 44, height: 44)
                                            .background(
                                                selectedIcon == icon.rawValue
                                                    ? AnyShapeStyle(.tint.opacity(0.4))
                                                    : AnyShapeStyle(.clear)
                                            )
                                            .clipShape(.rect(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(icon.rawValue)
                                }
                            }
                            .padding(.horizontal, 18)
                            .padding(.vertical, 18)
                        }
                        .listRowInsets(EdgeInsets())
                    }
                }

                if !isEditing {
                    if !isFilteringFeeds {
                        Section(String(localized: "ListEdit.DisplayStyle", table: "Lists")) {
                            Toggle(String(localized: "ListEdit.DisplayStyle.UseDefault", table: "Lists"),
                                   isOn: $useDefaultDisplayStyle)
                            if !useDefaultDisplayStyle {
                                Picker(
                                    String(localized: "ListEdit.DisplayStyle", table: "Lists"),
                                    selection: $selectedStyle
                                ) {
                                    ForEach(FeedDisplayStyleSection.allCases, id: \.self) { section in
                                        Section(section.localizedTitle) {
                                            ForEach(section.styles.filter {
                                                $0 != .video && $0 != .podcast
                                            }, id: \.self) { style in
                                                Text(style.localizedName).tag(style)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Section(String(localized: "ListEdit.Feeds", table: "Lists")) {
                        if feedManager.feeds.isEmpty {
                            Text(String(localized: "ListEdit.Feeds.Empty", table: "Lists"))
                                .foregroundStyle(.secondary)
                        } else {
                            #if os(macOS)
                            SheetSearchField(
                                text: $feedSearchText,
                                prompt: String(localized: "FeedList.SearchPrompt", table: "Feeds")
                            )
                            #endif
                            if filteredFeeds.isEmpty {
                                ContentUnavailableView.search(text: trimmedFeedSearchText)
                            } else {
                                ForEach(filteredFeeds) { feed in
                                    Button {
                                        if selectedFeedIDs.contains(feed.id) {
                                            selectedFeedIDs.remove(feed.id)
                                        } else {
                                            selectedFeedIDs.insert(feed.id)
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            FeedIcon(feed: feed, size: 28, cornerRadius: 6)
                                            Text(feed.title)
                                                .font(.body)
                                                .lineLimit(1)
                                                .foregroundStyle(.primary)
                                            Spacer()
                                            if selectedFeedIDs.contains(feed.id) {
                                                Image(systemName: "checkmark")
                                                    .foregroundStyle(.accent)
                                            }
                                        }
                                        .contentShape(.rect)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .sheetTitle(isEditing
                        ? String(localized: "ListEdit.Title.Edit", table: "Lists")
                        : String(localized: "ListEdit.Title.New", table: "Lists"))
            .compatibleSoftScrollEdgeEffectStyle()
            .sheetSearchable(
                text: $feedSearchText,
                prompt: String(localized: "FeedList.SearchPrompt", table: "Feeds"),
                isPresented: showsBottomFeedSearch
            )
            .sheetActions {
                Button(role: .cancel) {
                    dismiss()
                }
            } trailing: {
                Button(role: .confirm) {
                    save()
                }
                .disabled(!canSave)
            }
            .onAppear {
                guard !hasInitialized else { return }
                hasInitialized = true
                if let list {
                    name = list.name
                    selectedIcon = list.icon
                    if let savedStyle = list.displayStyle,
                       let style = FeedDisplayStyle(rawValue: savedStyle) {
                        useDefaultDisplayStyle = false
                        selectedStyle = style
                    } else {
                        useDefaultDisplayStyle = true
                    }
                    selectedFeedIDs = feedManager.feedIDs(for: list)
                } else {
                    isNameFieldFocused = true
                }
            }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        if let list {
            feedManager.updateList(list, name: trimmedName, icon: selectedIcon,
                                   displayStyle: list.displayStyle)
        } else {
            if let newListID = try? feedManager.createList(name: trimmedName, icon: selectedIcon),
               let newList = feedManager.lists.first(where: { $0.id == newListID }) {
                for id in selectedFeedIDs {
                    if let feed = feedManager.feedsByID[id] {
                        feedManager.addFeedToList(newList, feed: feed)
                    }
                }
                if let displayStyle = resolvedDisplayStyle {
                    feedManager.updateList(
                        newList,
                        name: trimmedName,
                        icon: selectedIcon,
                        displayStyle: displayStyle
                    )
                }
            }
        }
        dismiss()
    }
}
