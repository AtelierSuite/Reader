import Foundation
@testable import Hanami

let status = "[2026-12-26T10:00:00.000Z] UserByScreenName status: 200"
let sample = """
    older sample
    [2026-12-26T10:00:00.000Z] Request headers: sample
    [2026-12-26T10:00:00.000Z] HTML preview: sample
    continuation
    \(status)
    """
for module in ["XProvider", "XProvider_QueryIDs", "XProvider:QueryIDs"] {
    precondition(LogManager.displayText(sample, module: module) == status)
}
precondition(LogManager.displayText(sample, module: "Other") == sample)
