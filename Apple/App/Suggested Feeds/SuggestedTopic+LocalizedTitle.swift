import Foundation

extension SuggestedTopic {

    var localizedTitle: String {
        switch title {
        case "Headlines": String(localized: "SuggestedFeeds.Topic.Headlines", table: "Feeds")
        case "Technology": String(localized: "SuggestedFeeds.Topic.Technology", table: "Feeds")
        case "Developer": String(localized: "SuggestedFeeds.Topic.Developer", table: "Feeds")
        case "Science": String(localized: "SuggestedFeeds.Topic.Science", table: "Feeds")
        case "Security": String(localized: "SuggestedFeeds.Topic.Security", table: "Feeds")
        case "Gaming": String(localized: "SuggestedFeeds.Topic.Gaming", table: "Feeds")
        case "Culture": String(localized: "SuggestedFeeds.Topic.Culture", table: "Feeds")
        case "Economics": String(localized: "SuggestedFeeds.Topic.Economics", table: "Feeds")
        case "Business": String(localized: "SuggestedFeeds.Topic.Business", table: "Feeds")
        case "Sports": String(localized: "SuggestedFeeds.Topic.Sports", table: "Feeds")
        case "Politics": String(localized: "SuggestedFeeds.Topic.Politics", table: "Feeds")
        case "Weather": String(localized: "SuggestedFeeds.Topic.Weather", table: "Feeds")
        case "System Status": String(localized: "SuggestedFeeds.Topic.SystemStatus", table: "Feeds")
        case "Videos": String(localized: "SuggestedFeeds.Topic.Videos", table: "Feeds")
        case "Podcasts": String(localized: "SuggestedFeeds.Topic.Podcasts", table: "Feeds")
        case "Fediverse": String(localized: "SuggestedFeeds.Topic.Fediverse", table: "Feeds")
        default: title
        }
    }

    var systemImage: String {
        switch title {
        case "Headlines": "newspaper"
        case "Technology": "cpu"
        case "Developer": "chevron.left.forwardslash.chevron.right"
        case "Science": "atom"
        case "Security": "lock.shield"
        case "Gaming": "gamecontroller"
        case "Culture": "paintpalette"
        case "Economics": "chart.line.uptrend.xyaxis"
        case "Business": "briefcase"
        case "Sports": "sportscourt"
        case "Politics": "building.columns"
        case "Weather": "cloud.sun"
        case "System Status": "server.rack"
        case "Videos": "play.rectangle"
        case "Podcasts": "waveform"
        case "Fediverse": "globe"
        default: "dot.radiowaves.up.forward"
        }
    }
}
