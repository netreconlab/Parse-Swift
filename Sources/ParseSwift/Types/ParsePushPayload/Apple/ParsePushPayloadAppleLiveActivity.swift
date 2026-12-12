//
//  ParsePushPayloadAppleLiveActivity.swift
//  ParseSwift
//
//  Created by Corey Baker on 9/16/24.
//  Copyright © 2024 Network Reconnaissance Lab. All rights reserved.
//

import Foundation

// swiftlint:disable line_length

/**
 The payload data for an Apple LiveActivity push notification.
 For more information, see [Apple's documentation](https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications).

 APNs requires `event` and `timestamp` in every Live Activity push, and Apple's examples send
 `content-state` (see `setContentState(_:)`) with each event. Neither the parse-server-push-adapter
 nor node-apn adds these fields, so use `init(event:timestamp:)` to create the payload. `init()`,
 `init(alert:)`, and `init(body:)` leave both fields `nil`, so they are deprecated.

 The payload sets `pushType` to `liveactivity`, so the adapter adds `.push-type.liveactivity` to the
 `appIdentifier` of each installation when `topic` is `nil`. It also sets `priority` to 5. Without a
 priority, node-apn sends 10, and the system limits how many priority 10 updates an app receives.

 The payload has no `badge` or `sound`. A Live Activity push does not badge the app icon, and Apple
 places the sound of a Live Activity alert inside `alert`, so set it with `ParsePushAppleAlert.sound`.
 */
public struct ParsePushPayloadAppleLiveActivity: ParsePushApplePayload {

    /// A LiveActivity event.
    public enum Event: String, Sendable, Codable {
        /// Start a LiveActivity.
        case start
        /// Update a LiveActivity.
        case update
        /// End a LiveActivity.
        case end
    }

    /**
     The string that describes whether you start, update, or end an ongoing Live Activity.
     - important: Required by APNs. It is not added for you if it is `nil`.
     */
    public var event: Event?

    public var contentAvailable: Int?

    public var mutableContent: Int?

    public var priority: Int?

    public var topic: String?

    public var collapseId: String?

    public var relevanceScore: Double?

    public var targetContentId: String?

    public var interruptionLevel: String?

    public var pushType: ParsePushPayloadApple.PushType? = .liveactivity

    public var category: String?

    public var urlArgs: [String]?

    public var threadId: String?

    public var id: UUID?

    public var requestId: UUID?

    public var channelId: String?

    public var alert: ParsePushAppleAlert?

    /**
     The UNIX timestamp, in seconds, that marks the time when you send the remote notification that
     starts, updates, or ends a Live Activity. The system uses it to show the most recent update
     and to ignore older ones, so set it to the current time.
     - important: Required by APNs. It is not added for you if it is `nil`.
     */
    public var timestamp: Int?

    /**
     The UNIX timestamp that represents the date at which a Live Activity becomes stale, or out of date.
     */
    public var staleDate: Int?

    /**
     The UNIX timestamp that represents the date at which the system ends a Live Activity and removes
     it from the Dynamic Island and the Lock Screen.
     */
    public var dismissalDate: Int?

    /**
     The name of your `ActivityAttributes` type, for example `GameAttributes`, not the name of its
     `ContentState`. Required when the `event` is `start`, along with `setAttributes(_:)`.
     */
    public var attributesType: String?

    /**
     The criteria the system evaluates to determine if it displays the notification in the current Focus.
     */
    public var filterCriteria: String?

    /**
     Set to 1 to have the system create a push token for the Live Activity that this push starts.
     The app receives the token from the activity's `pushTokenUpdates`, and you send the activity's
     updates to it. Encoded as `input-push-token`.
     - note: Only used when the `event` is `start`. Supported on iOS 18 and iPadOS 18 or later.
     */
    public var inputPushToken: Int?

    /**
     The ID of a broadcast channel. The Live Activity that this push starts listens for updates on
     the channel, so you send its updates with `channelId`. Encoded as `input-push-channel`.
     - note: Only used when the `event` is `start`. Supported on iOS 18 and iPadOS 18 or later.
     Create the channel before you send the push. On earlier versions, the Live Activity does not start.
     */
    public var inputPushChannel: String?

    var contentState: AnyCodable?
    var attributes: AnyCodable?

    enum CodingKeys: String, CodingKey {
        case relevanceScore = "relevance-score"
        case targetContentId = "target-content-id"
        case mutableContent = "mutable-content"
        case contentAvailable = "content-available"
        case interruptionLevel = "interruption-level"
        case urlArgs = "url-args"
        case threadId = "thread-id"
        case contentState = "content-state"
        case staleDate = "stale-date"
        case dismissalDate = "dismissal-date"
        case attributesType = "attributes-type"
        case filterCriteria = "filter-criteria"
        case inputPushToken = "input-push-token"
        case inputPushChannel = "input-push-channel"
        case category, alert, event, timestamp, attributes
    }

    /// The lowest Live Activity priority, used by default.
    static let defaultPriority = 5

    /**
     Create a payload without the `event` and `timestamp` that APNs requires. Parse Server accepts
     the push, but APNs rejects it for every installation, which shows only as `numFailed` in the
     `ParsePushStatus`.
     - note: Required by `ParsePushPayloadable`, so it cannot be removed.
     */
    @available(*, deprecated,
               message: "Use init(event:timestamp:), which sets the event and timestamp APNs requires")
    public init() {
        self.init(liveActivityEvent: nil, timestamp: nil)
    }

    /**
     Create a payload for a Live Activity event, with the two fields APNs requires in every
     Live Activity push.
     - parameter event: Whether to start, update, or end the Live Activity.
     - parameter timestamp: The UNIX time, in seconds, at which you send the push.
     Defaults to the current time.
     */
    public init(event: Event, timestamp: Int = Int(Date().timeIntervalSince1970)) {
        self.init(liveActivityEvent: event, timestamp: timestamp)
    }

    /**
     Create a payload without the `event` and `timestamp` that APNs requires.
     - parameter alert: The alert payload for the Live Activity push notification.
     */
    @available(*, deprecated, message: "Use init(event:timestamp:) and set alert")
    public init(alert: ParsePushAppleAlert) {
        self.init()
        self.alert = alert
    }

    /**
     Create a payload without the `event` and `timestamp` that APNs requires.
     - parameter body: The body message to display for the Live Activity push notification.
     */
    @available(*, deprecated, message: "Use init(event:timestamp:) and set alert")
    public init(body: String) {
        self.init()
        self.body = body
    }

    /// Sets the defaults every initializer shares, so they cannot drift apart.
    private init(liveActivityEvent event: Event?, timestamp: Int?) {
        // Set to the lowest live activity priority by default.
        priority = Self.defaultPriority
        self.event = event
        self.timestamp = timestamp
    }

    public init(from decoder: Decoder) throws {
        // A push request sent by this SDK nests the payload under `aps` and keeps
        // the header fields next to it, so decode that format when it is present.
        let notificationValues = try decoder.container(keyedBy: ParsePushAppleNotificationKey.self)
        if notificationValues.contains(.aps) {
            let notification = try ParsePushAppleNotification<Self>(from: decoder)
            let payload = notification.payload ?? Self(liveActivityEvent: nil, timestamp: nil)
            self = notification.applyHeaders(to: payload)
            return
        }
        // The priority is a header field and is not part of the `aps` payload,
        // so keep the same default as the other initializers.
        priority = Self.defaultPriority
        let values = try decoder.container(keyedBy: CodingKeys.self)
        do {
            alert = try values.decode(ParsePushAppleAlert.self, forKey: .alert)
        } catch {
            if let alertBody = try values.decodeIfPresent(String.self, forKey: .alert) {
                alert = ParsePushAppleAlert(body: alertBody)
            }
        }
        relevanceScore = try values.decodeIfPresent(Double.self, forKey: .relevanceScore)
        targetContentId = try values.decodeIfPresent(String.self, forKey: .targetContentId)
        mutableContent = try values.decodeIfPresent(Int.self, forKey: .mutableContent)
        contentAvailable = try values.decodeIfPresent(Int.self, forKey: .contentAvailable)
        category = try values.decodeIfPresent(String.self, forKey: .category)
        threadId = try values.decodeIfPresent(String.self, forKey: .threadId)
        event = try values.decodeIfPresent(Event.self, forKey: .event)
        timestamp = try values.decodeIfPresent(Int.self, forKey: .timestamp)
        staleDate = try values.decodeIfPresent(Int.self, forKey: .staleDate)
        dismissalDate = try values.decodeIfPresent(Int.self, forKey: .dismissalDate)
        attributesType = try values.decodeIfPresent(String.self, forKey: .attributesType)
        contentState = try values.decodeIfPresent(AnyCodable.self, forKey: .contentState)
        attributes = try values.decodeIfPresent(AnyCodable.self, forKey: .attributes)
        filterCriteria = try values.decodeIfPresent(String.self, forKey: .filterCriteria)
        inputPushToken = try values.decodeIfPresent(Int.self, forKey: .inputPushToken)
        inputPushChannel = try values.decodeIfPresent(String.self, forKey: .inputPushChannel)
        interruptionLevel = try values.decodeIfPresent(String.self, forKey: .interruptionLevel)
        urlArgs = try values.decodeIfPresent([String].self, forKey: .urlArgs)
    }
}

extension ParsePushPayloadAppleLiveActivity {

    /**
     Set the updated or final content for a Live Activity. The content must match the data you
     describe with your custom [ActivityAttributes](https://developer.apple.com/documentation/activitykit/activityattributes)
     `ContentState` implementation.
     - parameter contentState: Any `Codable` object that matches your `ContentState`.
     - returns: A mutated instance of `ParsePushPayloadAppleLiveActivity` for easy chaining.
     - note: ActivityKit decodes the content state with the default `JSONDecoder` strategies,
     so it is encoded with the default `JSONEncoder` strategies instead of the ones Parse uses.
     For example, a `Date` is sent as the number of seconds since 00:00:00 UTC on 1 January 2001.
     */
    public func setContentState<V>(_ contentState: V) -> Self where V: Codable & Sendable {
        var mutablePayload = self
        mutablePayload.contentState = AnyCodable(ParsePushLiveActivityValue(value: contentState))
        return mutablePayload
    }

    /**
     Get the `content-state` using any type that conforms to `Codable`.
     This works on a payload you created and on one that was decoded, for example
     from the `payload` of a `ParsePushStatus`.
     - returns: The content state decoded as the inferred type.
     - throws: An error of type `ParseError` when there is no content state or it
     cannot be decoded as the inferred type.
     */
    public func getContentState<V>() throws -> V where V: Codable & Sendable {
        try Self.liveActivityValue(contentState)
    }

    /**
     Set the data to pass to a Live Activity that you start with a remote push notification.
     - parameter attributes: Any `Codable` object that matches your `ActivityAttributes`.
     - returns: A mutated instance of `ParsePushPayloadAppleLiveActivity` for easy chaining.
     - warning: Used along with `attributesType` when the `event` is `start`.
     - note: ActivityKit decodes the attributes with the default `JSONDecoder` strategies,
     so they are encoded with the default `JSONEncoder` strategies instead of the ones Parse uses.
     For example, a `Date` is sent as the number of seconds since 00:00:00 UTC on 1 January 2001.
     */
    public func setAttributes<V>(_ attributes: V) -> Self where V: Codable & Sendable {
        var mutablePayload = self
        mutablePayload.attributes = AnyCodable(ParsePushLiveActivityValue(value: attributes))
        return mutablePayload
    }

    /**
     Get the `attributes` using any type that conforms to `Codable`.
     This works on a payload you created and on one that was decoded, for example
     from the `payload` of a `ParsePushStatus`.
     - returns: The attributes decoded as the inferred type.
     - throws: An error of type `ParseError` when there are no attributes or they
     cannot be decoded as the inferred type.
     */
    public func getAttributes<V>() throws -> V where V: Codable & Sendable {
        try Self.liveActivityValue(attributes)
    }

    /**
     Return a value stored by `setContentState(_:)` or `setAttributes(_:)`, or one that was decoded.
     A decoded value is held as JSON, so it is decoded as `V` with the default `JSONDecoder`
     strategies, the same way ActivityKit decodes it on the device.
     */
    static func liveActivityValue<V>(_ storedValue: AnyCodable?) throws -> V where V: Codable & Sendable {
        guard let storedValue = storedValue else {
            throw ParseError(code: .otherCause,
                             message: "Cannot be casted to the inferred type because the value is missing")
        }
        if let value = storedValue.value as? ParsePushLiveActivityValue<V> {
            return value.value
        }
        if let value = storedValue.value as? V {
            return value
        }
        do {
            let encoded = try JSONEncoder().encode(storedValue)
            return try JSONDecoder().decode(V.self, from: encoded)
        } catch {
            throw ParseError(message: "Cannot be casted to the inferred type",
                             swift: error)
        }
    }
}

/**
 A Live Activity `content-state` or `attributes` value. It is encoded with the default
 `JSONEncoder` strategies, whichever encoder encodes the payload, because ActivityKit
 decodes these values with the default `JSONDecoder` strategies.
 */
struct ParsePushLiveActivityValue<V: Codable & Sendable>: Encodable, Sendable {
    let value: V

    func encode(to encoder: Encoder) throws {
        let encoded = try JSONEncoder().encode(value)
        let json = try JSONDecoder().decode(AnyCodable.self, from: encoded)
        try json.encode(to: encoder)
    }
}
