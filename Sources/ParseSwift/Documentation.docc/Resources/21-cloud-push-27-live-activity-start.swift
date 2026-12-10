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

// To start a Live Activity, the app saves the token from
// Activity<GameAttributes>.pushToStartTokenUpdates on an installation.
let startQuery = Installation.query("liveActivityId" == "game-123-start")

// A start event needs the attributes, their type name, the initial
// content state, and an alert
var startPayload = ParsePushPayloadAppleLiveActivity()
    .setAttributes(GameAttributes(homeTeam: "Lions", awayTeam: "Tigers"))
    .setContentState(GameContentState(homeScore: 0, awayScore: 0))
startPayload.event = .start
// Must match the name of your ActivityAttributes type
startPayload.attributesType = "GameAttributes"
startPayload.timestamp = Int(Date().timeIntervalSince1970)
startPayload.alert = ParsePushAppleAlert(body: "The game has started!")

let startPush = ParsePush(payload: startPayload, query: startQuery)

// SERVER-SIDE: requires the primary key
Task {
    do {
        let statusId = try await startPush.send()
        print("The Live Activity start was created with id: \"\(statusId)\"")
    } catch {
        print("Could not start Live Activity: \(error)")
    }
}
