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

var updatePayload = ParsePushPayloadAppleLiveActivity()
    .setContentState(GameContentState(homeScore: 1, awayScore: 0))
updatePayload.event = .update
updatePayload.timestamp = Int(Date().timeIntervalSince1970)

// The app saved an installation for this activity. Its deviceToken is the
// token from Activity.pushTokenUpdates and liveActivityId is a custom key.
let liveActivityQuery = Installation.query("liveActivityId" == "game-123")

// Leave topic empty so the push adapter adds the
// ".push-type.liveactivity" suffix to the app identifier
let updatePush = ParsePush(payload: updatePayload, query: liveActivityQuery)

// SERVER-SIDE: requires the primary key
Task {
    do {
        let statusId = try await updatePush.send()
        print("The Live Activity update was created with id: \"\(statusId)\"")
    } catch {
        print("Could not send Live Activity update: \(error)")
    }
}
