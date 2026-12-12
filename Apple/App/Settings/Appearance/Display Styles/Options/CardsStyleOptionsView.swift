import SwiftUI
import Hanami

struct CardsStyleOptionsView: View {

    @AppStorage(DisplayStyleOptions.storageKey(for: .cards)) private var options = DisplayStyleOptions()

    var body: some View {
        DisplayStyleTitleLinesPicker(style: .cards)

        Picker(String(localized: "StyleOption.LeftSwipeAction", table: "Articles"), selection: leftSwipeAction) {
            ForEach(CardsLeftSwipeActionOption.allCases, id: \.self) { action in
                Text(action.localizedName).tag(action)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.UpSwipeAction", table: "Articles"), selection: upSwipeAction) {
            ForEach(CardsUpSwipeActionOption.allCases, id: \.self) { action in
                Text(action.localizedName).tag(action)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.DeckOrder", table: "Articles"), selection: deckOrder) {
            ForEach(CardsOrderOption.allCases, id: \.self) { order in
                Text(order.localizedName).tag(order)
            }
        }
        .pickerStyle(.menu)

        Picker(String(localized: "StyleOption.SwipeSensitivity", table: "Articles"), selection: swipeSensitivity) {
            ForEach(SwipeSensitivityOption.allCases, id: \.self) { sensitivity in
                Text(sensitivity.localizedName).tag(sensitivity)
            }
        }
        .pickerStyle(.menu)

        Toggle(String(localized: "StyleOption.SwapSwipeDirections", table: "Articles"), isOn: swapSwipeDirections)
        Toggle(String(localized: "StyleOption.ShowSummary", table: "Articles"), isOn: showSummary)
        Toggle(String(localized: "StyleOption.IncludeReadContent", table: "Articles"), isOn: includeReadContent)
        Toggle(String(localized: "StyleOption.SendSkippedToEnd", table: "Articles"), isOn: persistentSkip)
    }

    private var leftSwipeAction: Binding<CardsLeftSwipeActionOption> {
        Binding {
            options.resolvedCardsLeftSwipeAction
        } set: { value in
            options.cardsLeftSwipeAction = value == .skip ? nil : value
        }
    }

    private var upSwipeAction: Binding<CardsUpSwipeActionOption> {
        Binding {
            options.resolvedCardsUpSwipeAction
        } set: { value in
            options.cardsUpSwipeAction = value == .none ? nil : value
        }
    }

    private var deckOrder: Binding<CardsOrderOption> {
        Binding {
            options.resolvedCardsOrder
        } set: { value in
            options.cardsOrder = value == .newest ? nil : value
        }
    }

    private var swipeSensitivity: Binding<SwipeSensitivityOption> {
        Binding {
            options.resolvedSwipeSensitivity
        } set: { value in
            options.swipeSensitivity = value == .medium ? nil : value
        }
    }

    private var swapSwipeDirections: Binding<Bool> {
        Binding {
            options.swapSwipeActions ?? false
        } set: { value in
            options.swapSwipeActions = value ? true : nil
        }
    }

    private var showSummary: Binding<Bool> {
        Binding {
            (options.summaryLines ?? 2) > 0
        } set: { value in
            options.summaryLines = value ? nil : 0
        }
    }

    private var includeReadContent: Binding<Bool> {
        Binding {
            options.includeReadItems ?? false
        } set: { value in
            options.includeReadItems = value ? true : nil
        }
    }

    private var persistentSkip: Binding<Bool> {
        Binding {
            options.persistentSkip ?? false
        } set: { value in
            options.persistentSkip = value ? true : nil
        }
    }
}
