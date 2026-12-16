import Foundation
import ParseSwift

// Mirror the ActivityAttributes your app declares with ActivityKit.
// The server only needs Codable copies of these types, not ActivityKit itself.
struct GameAttributes: Codable, Sendable {
    var homeTeam: String
    var awayTeam: String
}

// Mirror the ContentState of your ActivityAttributes.
// The property names and types have to match, because ActivityKit
// decodes the pushed JSON into your ContentState.
struct GameContentState: Codable, Sendable {
    var homeScore: Int
    var awayScore: Int
}
