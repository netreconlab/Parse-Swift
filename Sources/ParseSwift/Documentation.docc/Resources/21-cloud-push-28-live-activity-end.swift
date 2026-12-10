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

let liveActivityQuery = Installation.query("liveActivityId" == "game-123")

// An end event carries the final content state
var endPayload = ParsePushPayloadAppleLiveActivity()
    .setContentState(GameContentState(homeScore: 3, awayScore: 2))
endPayload.event = .end
let now = Date()
endPayload.timestamp = Int(now.timeIntervalSince1970)
// Keep the final score on the Lock Screen for one hour
endPayload.dismissalDate = Int(now.addingTimeInterval(60 * 60).timeIntervalSince1970)

let endPush = ParsePush(payload: endPayload, query: liveActivityQuery)

// SERVER-SIDE: requires the primary key
Task {
    do {
        let statusId = try await endPush.send()
        print("The Live Activity end was created with id: \"\(statusId)\"")
    } catch {
        print("Could not end Live Activity: \(error)")
    }
}
