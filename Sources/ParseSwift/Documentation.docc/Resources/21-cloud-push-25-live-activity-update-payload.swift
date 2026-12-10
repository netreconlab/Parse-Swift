import Foundation
import ParseSwift

struct GameAttributes: Codable, Sendable {
    var homeTeam: String
    var awayTeam: String
}

struct GameContentState: Codable, Sendable {
    var homeScore: Int
    var awayScore: Int
}

// Create the payload that updates a running Live Activity
var updatePayload = ParsePushPayloadAppleLiveActivity()
    .setContentState(GameContentState(homeScore: 1, awayScore: 0))
updatePayload.event = .update
// The system uses the timestamp to ignore updates older than the one it shows
updatePayload.timestamp = Int(Date().timeIntervalSince1970)
