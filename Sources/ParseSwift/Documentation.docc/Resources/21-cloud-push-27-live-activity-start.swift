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
var startPayload = ParsePushPayloadAppleLiveActivity(event: .start)
    .setAttributes(GameAttributes(homeTeam: "Lions", awayTeam: "Tigers"))
    .setContentState(GameContentState(homeScore: 0, awayScore: 0))
// The name of your ActivityAttributes type, not of its ContentState
startPayload.attributesType = "GameAttributes"
var startAlert = ParsePushAppleAlert(body: "The game has started!")
// A Live Activity alert carries its own sound
startAlert.sound = "default"
startPayload.alert = startAlert
// iOS 18 and later: ask the system for a push token for the new Live Activity.
// The app receives it from pushTokenUpdates and saves it for updates.
startPayload.inputPushToken = 1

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
