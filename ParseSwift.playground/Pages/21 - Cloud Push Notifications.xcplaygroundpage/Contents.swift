//: [Previous](@previous)

/*:
 The code in this Playground is intended to run at the
 server level only. It is not intended to be run in client
 applications as it requires the use of the primary key.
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
    var customKey: String?

    /*:
     Optional - implement your own version of merge
     for faster decoding after updating your `ParseObject`.
     */
    func merge(with object: Self) throws -> Self {
        var updated = try mergeParse(with: object)
        if updated.shouldRestoreKey(\.customKey,
                                     original: object) {
            updated.customKey = object.customKey
        }
        return updated
    }
}

/*:
 We will begin by creating the payload information we want to
 send in the push notification.
 */
let helloAlert = ParsePushAppleAlert(body: "Hello from ParseSwift!")
let applePayload = ParsePushPayloadApple(alert: helloAlert)
    .setBadge(1)

/*:
 We now crate a query where the `objectId`
 is not null or undefined.
*/
let installationQuery = Installation.query(isNotNull(key: "objectId"))

//: Now create a new push notification using the payload and query.
let push = ParsePush(payload: applePayload, query: installationQuery)

//: Creating this property to use later in the playground.
var pushStatusId = ""

//: You can send the push notification whenever you are ready.
push.send { result in
    switch result {
    case .success(let statusId):
        print("The push was created with id: \"\(statusId)\"")
        //: Update the stored property with the lastest status id.
        pushStatusId = statusId
    case .failure(let error):
        print("Could not create push: \(error)")
    }
}

//: You can fetch the status of notificaiton if you know it is id.
push.fetchStatus(pushStatusId) { result in
    switch result {
    case .success(let pushStatus):
        print("The push status is: \"\(pushStatus)\"")
    case .failure(let error):
        print("Could not fetch push status: \(error)")
    }
}

/*:
 Lets create another Push, this time by incrementing the badge
 and using channels instead of a query.
 */
let helloAgainAlert = ParsePushAppleAlert(body: "Hello from ParseSwift again!")
let applePayload2 = ParsePushPayloadApple(alert: helloAgainAlert)
    .incrementBadge()

var push2 = ParsePush(payload: applePayload2)
//: Set all channels the notificatioin should be published to.
push2.channels = Set(["newDevices"])

//: You can send the push notification whenever you are ready.
push2.send { result in
    switch result {
    case .success(let statusId):
        print("The push was created with id: \"\(statusId)\"")
        //: Update the stored property with the lastest status id.
        pushStatusId = statusId
    case .failure(let error):
        print("Could not create push: \(error)")
    }
}

/*:
 Similar to before, you can fetch the status of notificaiton
 if you know the id.
 */
push2.fetchStatus(pushStatusId) { result in
    switch result {
    case .success(let pushStatus):
        print("The push status is: \"\(pushStatus)\"")
    case .failure(let error):
        print("Could not fetch push status: \(error)")
    }
}

/*:
 You can also start, update, and end a Live Activity with a push notification.
 The content state has to match the `ContentState` of your `ActivityAttributes`.
 The "Cloud Push Live Activities" page walks through a real Live Activity
 from start to end.
 */
struct ScoreContentState: Codable, Sendable {
    var homeScore: Int
    var awayScore: Int
}

/*:
 APNs requires `event` and `timestamp` in every Live Activity push, and nothing
 adds them for you, so create the payload with `init(event:timestamp:)`.
 The timestamp defaults to the current time.
 */
let liveActivityPayload = ParsePushPayloadAppleLiveActivity(event: .update)
    .setContentState(ScoreContentState(homeScore: 1, awayScore: 0))

/*:
 A Live Activity has its own push token, which is not the device token your app
 registers for regular notifications. The parse-server-push-adapter sends to the
 `deviceToken` of every installation the query matches, so the app has to save the
 activity's push token where your query can find it. In this example, when the app
 receives a token from `Activity.pushTokenUpdates`, it saves an installation with
 that token as its `deviceToken`, its bundle identifier as `appIdentifier`, `ios` as
 `deviceType`, and a custom `liveActivityId` key that identifies the activity.
 To start a Live Activity, save the token from `Activity.pushToStartTokenUpdates`
 the same way.

 Leave `topic` empty so the parse-server-push-adapter can add the
 `.push-type.liveactivity` suffix to your app identifier.
 */
let liveActivityQuery = Installation.query("liveActivityId" == "game-123")
let liveActivityPush = ParsePush(payload: liveActivityPayload, query: liveActivityQuery)

//: You can send the push notification whenever you are ready.
liveActivityPush.send { result in
    switch result {
    case .success(let statusId):
        print("The Live Activity push was created with id: \"\(statusId)\"")
    case .failure(let error):
        print("Could not create push: \(error)")
    }
}

/*:
 You can also send push notifications using Firebase Cloud Messanger.
 */
let helloNotification = ParsePushFirebaseNotification(body: "Hello from ParseSwift using FCM!")
let firebasePayload = ParsePushPayloadFirebase(notification: helloNotification)

let push3 = ParsePush(payload: firebasePayload, query: installationQuery)

//: You can send the push notification whenever you are ready.
push3.send { result in
    switch result {
    case .success(let statusId):
        print("The Firebase push was created with id: \"\(statusId)\"")
        //: Update the stored property with the lastest status id.
        pushStatusId = statusId
    case .failure(let error):
        print("Could not create push: \(error)")
    }
}

/*:
 Similar to before, you can fetch the status of notificaiton
 if you know the id.
 */
push3.fetchStatus(pushStatusId) { result in
    switch result {
    case .success(let pushStatus):
        print("The Firebase push status is: \"\(pushStatus)\"")
    case .failure(let error):
        print("Could not fetch push status: \(error)")
    }
}

/*:
 If you have a mixed push environment and are querying
 multiple ParsePushStatus's you will can use the any
 payload, `ParsePushPayloadAny`.
 */
let query = ParsePushStatus<ParsePushPayloadAny>
    .query(isNotNull(key: "objectId"))

/*:
 Be sure to add the `.userMasterKey option when doing
 anything with `ParsePushStatus` directly.
*/
query.findAll(options: [.usePrimaryKey]) { result in
    switch result {
    case .success(let pushStatus):
        print("All matching statuses: \"\(pushStatus)\"")
    case .failure(let error):
        print("Could not perform query: \(error)")
    }
}

PlaygroundPage.current.finishExecution()
//: [Next](@next)
