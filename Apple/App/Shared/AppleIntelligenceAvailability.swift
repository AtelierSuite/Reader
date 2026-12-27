import FoundationModels

@MainActor
enum AppleIntelligenceAvailability {

    static var isAvailable: Bool {
        SystemLanguageModel.default.availability == .available
    }
}
