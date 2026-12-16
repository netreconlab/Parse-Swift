//: [Previous](@previous)

/*:
 This page starts, updates, and ends a real Live Activity on an iPhone
 by sending push notifications through your Parse Server.

 The code in this Playground is intended to run at the
 server level only. It is not intended to be run in client
 applications as it requires the use of the primary key.

 Before you run this page:
 1. Your Parse Server needs parse-server-push-adapter 6.9.1 or later, which is
 included in Parse Server 8.0.0 and later. Earlier versions ignore the `pushType`
 that a Live Activity needs.
 2. Configure the `push` option of your Parse Server with an APNs key for your app.
 Its `topic` is your app's bundle identifier. Use `production: false` when you run
 a debug build of the app from Xcode.
 3. Your iOS app needs a widget extension that declares the Live Activity and
 `NSSupportsLiveActivities` set to `YES` in its `Info.plist`. See Apple's guide,
 "Displaying live data with Live Activities":
 https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities

 A Playground runs on macOS, where ActivityKit is not available, so the app's part
 is shown here as text. Add code like this to your iOS app. It prints the two push
 tokens this page needs:

     import ActivityKit

     struct GameAttributes: ActivityAttributes {
         struct ContentState: Codable, Hashable {
             var homeScore: Int
             var awayScore: Int
         }
         var homeTeam: String
         var awayTeam: String
     }

     // iOS 17.2 and later: the token your server uses to start a Live Activity.
     Task {
         for await token in Activity<GameAttributes>.pushToStartTokenUpdates {
             let hexToken = token.map { String(format: "%02x", $0) }.joined()
             print("Push-to-start token: \(hexToken)")
         }
     }

     // The token your server uses to update and end a Live Activity that is running.
     Task {
         for await activity in Activity<GameAttributes>.activityUpdates {
             Task {
                 for await token in activity.pushTokenUpdates {
                     let hexToken = token.map { String(format: "%02x", $0) }.joined()
                     print("Activity push token: \(hexToken)")
                 }
             }
         }
     }

 In a real app, the app saves each token on a `ParseInstallation` as soon as it
 receives it. On this page, you paste the tokens and the Playground saves the
 installations for you.
 */

import PlaygroundSupport
import Foundation
import ParseSwift

PlaygroundPage.current.needsIndefiniteExecution = true

Task {
    do {
        try await initializeParse()
    } catch {
        assertionFailure("Error initializing Parse-Swift: \(error)")
    }
}

struct Installation: ParseInstallation {
    //: These are required by `ParseObject`.
    var objectId: String?
    var createdAt: Date?
    var updatedAt: Date?
    var ACL: ParseACL?
    var originalData: Data?

    //: These are required by `ParseInstallation`.
    var installationId: String?
    var deviceType: String?
    var deviceToken: String?
    var badge: Int?
    var timeZone: String?
    var channels: [String]?
    var appName: String?
    var appIdentifier: String?
    var appVersion: String?
    var parseVersion: String?
    var localeIdentifier: String?

    //: Your custom keys
    var liveActivityId: String?

    /*:
     Optional - implement your own version of merge
     for faster decoding after updating your `ParseObject`.
     */
    func merge(with object: Self) throws -> Self {
        var updated = try mergeParse(with: object)
        if updated.shouldRestoreKey(\.liveActivityId,
                                     original: object) {
            updated.liveActivityId = object.liveActivityId
        }
        return updated
    }
}

/*:
 The server does not need ActivityKit. It only needs `Codable` copies of the
 app's types with the same property names and types, because ActivityKit decodes
 the JSON you send into the app's own types.
 */
struct GameAttributes: Codable, Sendable {
    var homeTeam: String
    var awayTeam: String
}

//: A copy of `GameAttributes.ContentState` in the app.
struct GameContentState: Codable, Sendable {
    var homeScore: Int
    var awayScore: Int
}

/*:
 Replace these values with your own. The bundle identifier is the one of your
 iOS app, not of its widget extension.
 */
let appBundleIdentifier = "com.example.app"
let pushToStartToken = "Paste the push-to-start token your app printed"
let liveActivityId = "game-123"

/*:
 A Live Activity token is not the device token your app registers for regular
 notifications. The parse-server-push-adapter sends a push to the `deviceToken`
 of each installation the query matches, so save each Live Activity token on its
 own installation. The `appIdentifier` tells the adapter which APNs key to use and
 which topic to send to, and the custom `liveActivityId` key lets you query it.

 Queries for regular pushes, like the ones on the "Cloud Push Notifications"
 page, should leave these installations out, for example with
 `doesNotExist(key: "liveActivityId")`.
 */
var pushToStartInstallation = Installation()
pushToStartInstallation.installationId = UUID().uuidString.lowercased()
pushToStartInstallation.deviceType = "ios"
pushToStartInstallation.appIdentifier = appBundleIdentifier
pushToStartInstallation.deviceToken = pushToStartToken
pushToStartInstallation.liveActivityId = "\(liveActivityId)-start"

pushToStartInstallation.save(options: [.usePrimaryKey]) { result in
    switch result {
    case .success(let savedInstallation):
        print("Saved the push-to-start installation: \(savedInstallation)")
        //: Update the stored property so you can delete it at the end.
        pushToStartInstallation = savedInstallation
    case .failure(let error):
        print("Could not save the push-to-start installation: \(error)")
    }
}

/*:
 APNs requires `event` and `timestamp` in every Live Activity push, and neither
 the parse-server-push-adapter nor node-apn adds them, so create the payload with
 `init(event:timestamp:)`. The timestamp defaults to the current time.

 A start event also needs the attributes, the name of your `ActivityAttributes`
 type, the first content state, and an alert. A Live Activity alert carries its
 own `sound`; use `default` or the name of a sound file in your app's bundle.
 */
var startPayload = ParsePushPayloadAppleLiveActivity(event: .start)
    .setAttributes(GameAttributes(homeTeam: "Lions", awayTeam: "Tigers"))
    .setContentState(GameContentState(homeScore: 0, awayScore: 0))
startPayload.attributesType = "GameAttributes"
var startAlert = ParsePushAppleAlert(body: "The game has started!")
startAlert.title = "Lions vs Tigers"
startAlert.sound = "default"
startPayload.alert = startAlert

/*:
 On iOS 18 and later, set `inputPushToken` to 1 so the system creates a push token
 for the Live Activity that this push starts. The app receives it from
 `pushTokenUpdates`, and you use it below to update and end the Live Activity.
 To have the Live Activity listen on a broadcast channel instead, set
 `inputPushChannel` to the channel ID.
 */
startPayload.inputPushToken = 1

/*:
 Leave `topic` empty. The payload's `pushType` is `liveactivity`, so the adapter
 sends to your bundle identifier with the `.push-type.liveactivity` suffix.
 */
let startQuery = Installation.query("liveActivityId" == "\(liveActivityId)-start")
let startPush = ParsePush(payload: startPayload, query: startQuery)

//: Creating this property to use later in the playground.
var pushStatusId = ""

//: Send the push. The Live Activity appears on the Lock Screen of the iPhone.
startPush.send { result in
    switch result {
    case .success(let statusId):
        print("The Live Activity start was created with id: \"\(statusId)\"")
        //: Update the stored property with the lastest status id.
        pushStatusId = statusId
    case .failure(let error):
        print("Could not start the Live Activity: \(error)")
    }
}

/*:
 You can fetch the status of the push and read the content state that was sent.
 Parse Server stores the push in a moment, so wait before you run this.
 */
startPush.fetchStatus(pushStatusId) { result in
    switch result {
    case .success(let pushStatus):
        print("The push status is: \"\(pushStatus.status ?? "unknown")\"")
        print("Sent: \(pushStatus.numSent ?? 0), failed: \(pushStatus.numFailed ?? 0)")
        do {
            let contentState: GameContentState? = try pushStatus.payload?.getContentState()
            print("The content state that was sent: \(String(describing: contentState))")
        } catch {
            print("Could not read the content state: \(error)")
        }
    case .failure(let error):
        print("Could not fetch push status: \(error)")
    }
}

/*:
 Once the Live Activity starts, the app prints its own push token from
 `pushTokenUpdates`. Paste it here and save it on a second installation.
 This is the token you use to update and end the Live Activity.
 */
let activityPushToken = "Paste the activity push token your app printed"

var activityInstallation = Installation()
activityInstallation.installationId = UUID().uuidString.lowercased()
activityInstallation.deviceType = "ios"
activityInstallation.appIdentifier = appBundleIdentifier
activityInstallation.deviceToken = activityPushToken
activityInstallation.liveActivityId = liveActivityId

activityInstallation.save(options: [.usePrimaryKey]) { result in
    switch result {
    case .success(let savedInstallation):
        print("Saved the Live Activity installation: \(savedInstallation)")
        //: Update the stored property so you can delete it at the end.
        activityInstallation = savedInstallation
    case .failure(let error):
        print("Could not save the Live Activity installation: \(error)")
    }
}

//: Update the score. The payload only needs the new content state.
let updatePayload = ParsePushPayloadAppleLiveActivity(event: .update)
    .setContentState(GameContentState(homeScore: 1, awayScore: 0))

let liveActivityQuery = Installation.query("liveActivityId" == liveActivityId)
let updatePush = ParsePush(payload: updatePayload, query: liveActivityQuery)

//: Send the push. The score on the iPhone changes to 1 - 0.
updatePush.send { result in
    switch result {
    case .success(let statusId):
        print("The Live Activity update was created with id: \"\(statusId)\"")
        //: Update the stored property with the lastest status id.
        pushStatusId = statusId
    case .failure(let error):
        print("Could not update the Live Activity: \(error)")
    }
}

/*:
 End the Live Activity with the final content state. The `dismissalDate`
 keeps it on the Lock Screen for one more minute.
 */
let endDate = Date()
var endPayload = ParsePushPayloadAppleLiveActivity(event: .end,
                                                   timestamp: Int(endDate.timeIntervalSince1970))
    .setContentState(GameContentState(homeScore: 3, awayScore: 2))
endPayload.dismissalDate = Int(endDate.addingTimeInterval(60).timeIntervalSince1970)

let endPush = ParsePush(payload: endPayload, query: liveActivityQuery)

//: Send the push. The Live Activity shows the final score and ends.
endPush.send { result in
    switch result {
    case .success(let statusId):
        print("The Live Activity end was created with id: \"\(statusId)\"")
        //: Update the stored property with the lastest status id.
        pushStatusId = statusId
    case .failure(let error):
        print("Could not end the Live Activity: \(error)")
    }
}

/*:
 The push token of an ended Live Activity cannot be used again, so delete the
 installation that holds it. Your app should do the same when an activity ends.
 */
activityInstallation.delete(options: [.usePrimaryKey]) { result in
    switch result {
    case .success:
        print("Deleted the Live Activity installation")
    case .failure(let error):
        print("Could not delete the Live Activity installation: \(error)")
    }
}

/*:
 The push-to-start token stays valid until the system gives your app a new one.
 Delete its installation too, so this page leaves no test data on your server.
 */
pushToStartInstallation.delete(options: [.usePrimaryKey]) { result in
    switch result {
    case .success:
        print("Deleted the push-to-start installation")
    case .failure(let error):
        print("Could not delete the push-to-start installation: \(error)")
    }
}

PlaygroundPage.current.finishExecution()

//: [Next](@next)
