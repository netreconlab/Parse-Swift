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

// Create the payload that updates a running Live Activity.
// APNs requires the event and the timestamp, and nothing adds them for you.
// The timestamp defaults to now; the system uses it to ignore older updates.
let updatePayload = ParsePushPayloadAppleLiveActivity(event: .update)
    .setContentState(GameContentState(homeScore: 1, awayScore: 0))
