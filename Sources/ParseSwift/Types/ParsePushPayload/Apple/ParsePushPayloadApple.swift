//
//  ParsePushPayload.swift
//  ParseSwift
//
//  Created by Corey Baker on 6/5/22.
//  Copyright © 2022 Network Reconnaissance Lab. All rights reserved.
//

import Foundation

// swiftlint:disable line_length

/// The payload data for an Apple push notification.
public struct ParsePushPayloadApple: ParsePushApplePayload {

    // MARK: Header and other high level information.
    public var collapseId: String?
    public var priority: Int?
    public var pushType: PushType? = .alert
    public var topic: String?

    // MARK: Broadcast push notification information.
    public var id: UUID?
    public var requestId: UUID?
    public var channelId: String?

    // MARK: APS information.
    public var contentAvailable: Int?
    public var mutableContent: Int?
    public var relevanceScore: Double?
    public var targetContentId: String?
    public var interruptionLevel: String?
    public var category: String?
    public var urlArgs: [String]?
    public var threadId: String?
    /**
     The criteria the system evaluates to determine if it displays the notification in the current Focus.
     For more information, see [SetFocusFilterIntent](https://developer.apple.com/documentation/AppIntents/SetFocusFilterIntent).
     */
    public var filterCriteria: String?
    public var alert: ParsePushAppleAlert?

    var badge: AnyCodable?
    var sound: AnyCodable?

    /// The type of notification. The value is sent as the `apns-push-type` header.
    /// For more details, see [Apple Documentation](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns).
    public enum PushType: String, Codable, Sendable {
        /// Send as an alert.
        case alert
        /// Send as a background notification.
        case background
        /// Send as a location query notification.
        case location
        /// Send as a Voice-over-IP notification.
        case voip
        /// Send as a watchOS complication notification.
        case complication
        /// Send as a File Provider notification.
        case fileprovider
        /// Send as a mobile device management notification.
        case mdm
        /// Send as a Push to Talk notification.
        case pushtotalk
        /// Send as a Live Activity notification.
        case liveactivity
    }

    enum CodingKeys: String, CodingKey {
        case relevanceScore = "relevance-score"
        case targetContentId = "target-content-id"
        case mutableContent = "mutable-content"
        case contentAvailable = "content-available"
        case interruptionLevel = "interruption-level"
        case urlArgs = "url-args"
        case threadId = "thread-id"
        case filterCriteria = "filter-criteria"
        case category, sound, badge, alert
    }

    public init() {}

    public init(from decoder: Decoder) throws {
        // A push request sent by this SDK nests the payload under `aps` and keeps
        // the header fields next to it, so decode that format when it is present.
        let notificationValues = try decoder.container(keyedBy: ParsePushAppleNotificationKey.self)
        if notificationValues.contains(.aps) {
            let notification = try ParsePushAppleNotification<Self>(from: decoder)
            self = notification.applyHeaders(to: notification.payload ?? Self())
            return
        }
        let values = try decoder.container(keyedBy: CodingKeys.self)
        // Earlier versions of the SDK sent a flat format that used other names for some
        // `aps` keys and kept the header fields in the payload. That format can still be
        // in the `payload` of older `ParsePushStatus` objects, so fall back to those keys.
        let legacyValues = try decoder.container(keyedBy: LegacyCodingKeys.self)
        do {
            alert = try values.decode(ParsePushAppleAlert.self, forKey: .alert)
        } catch {
            if let alertBody = try values.decodeIfPresent(String.self, forKey: .alert) {
                alert = ParsePushAppleAlert(body: alertBody)
            }
        }
        relevanceScore = try values.decodeIfPresent(Double.self, forKey: .relevanceScore)
        targetContentId = try values.decodeIfPresent(String.self, forKey: .targetContentId)
            ?? legacyValues.decodeIfPresent(String.self, forKey: .targetContentId)
        mutableContent = try values.decodeIfPresent(Int.self, forKey: .mutableContent)
        contentAvailable = try values.decodeIfPresent(Int.self, forKey: .contentAvailable)
        category = try values.decodeIfPresent(String.self, forKey: .category)
        sound = try values.decodeIfPresent(AnyCodable.self, forKey: .sound)
        badge = try values.decodeIfPresent(AnyCodable.self, forKey: .badge)
        threadId = try values.decodeIfPresent(String.self, forKey: .threadId)
            ?? legacyValues.decodeIfPresent(String.self, forKey: .threadId)
        interruptionLevel = try values.decodeIfPresent(String.self, forKey: .interruptionLevel)
            ?? legacyValues.decodeIfPresent(String.self, forKey: .interruptionLevel)
        urlArgs = try values.decodeIfPresent([String].self, forKey: .urlArgs)
            ?? legacyValues.decodeIfPresent([String].self, forKey: .urlArgs)
        filterCriteria = try values.decodeIfPresent(String.self, forKey: .filterCriteria)
        try decodeLegacyHeaders(legacyValues)
    }

    /// The keys of the flat format sent by earlier versions of the SDK that differ from `CodingKeys`.
    enum LegacyCodingKeys: String, CodingKey {
        case targetContentId = "targetContentIdentifier"
        case pushType = "push_type"
        case collapseId = "collapse_id"
        case threadId, interruptionLevel, urlArgs, priority, topic
    }

    /// Read the header fields that the flat format of earlier versions kept in the payload.
    /// A missing `push_type` keeps the default `pushType`.
    mutating func decodeLegacyHeaders(_ values: KeyedDecodingContainer<LegacyCodingKeys>) throws {
        priority = try values.decodeIfPresent(Int.self, forKey: .priority)
        topic = try values.decodeIfPresent(String.self, forKey: .topic)
        collapseId = try values.decodeIfPresent(String.self, forKey: .collapseId)
        if let legacyPushType = try values.decodeIfPresent(PushType.self, forKey: .pushType) {
            pushType = legacyPushType
        }
    }
}

extension ParsePushPayloadApple {

    /**
     Set the name of a sound file in your app’s main bundle or in the Library/Sounds folder
     of your app’s container directory. For information about how to prepare sounds, see
     [UNNotificationSound](https://developer.apple.com/documentation/usernotifications/unnotificationsound).
     - parameter sound: An instance of `ParsePushAppleSound`.
     - returns: A mutated instance of `ParsePushPayloadApple` for easy chaining.
     - warning: For Apple OS's only.
     */
    public func setSound(_ sound: ParsePushAppleSound) -> Self {
        var mutablePayload = self
        mutablePayload.sound = AnyCodable(sound)
        return mutablePayload
    }

    /**
     Set the name of a sound file in your app’s main bundle or in the Library/Sounds folder
     of your app’s container directory. Specify the string “default” to play the system
     sound. Pass a string for **regular** notifications. For critical alerts, pass the sound
     `ParsePushAppleSound` instead. For information about how to prepare sounds, see
     [UNNotificationSound](https://developer.apple.com/documentation/usernotifications/unnotificationsound).
     - parameter sound: A `String` or any `Codable` object that can be sent to APN.
     - returns: A mutated instance of `ParsePushPayloadApple` for easy chaining.
     - warning: For Apple OS's only.
     */
    public func setSound<V>(_ sound: V) -> Self where V: Codable & Sendable {
        var mutablePayload = self
        mutablePayload.sound = AnyCodable(sound)
        return mutablePayload
    }

    /**
     Get the sound using any type that conforms to `Codable`.
     - returns: The sound casted to the inferred type.
     - throws: An error of type `ParseError`.
     */
    public func getSound<V>() throws -> V where V: Codable & Sendable {
        guard let sound = sound?.value as? V else {
            throw ParseError(code: .otherCause,
                             message: "Cannot be casted to the inferred type")
        }
        return sound
    }

    /**
     Set the badge to a specific value to display on your app's icon.
     - parameter number: The number to display in a badge on your app’s icon.
     Specify 0 to remove the current badge, if any.
     - returns: A mutated instance of `ParsePushPayloadApple` for easy chaining.
     - warning: For Apple OS's only.
     */
    public func setBadge(_ number: Int) -> Self {
        var mutablePayload = self
        mutablePayload.badge = AnyCodable(number)
        return mutablePayload
    }

    /**
     Increment the badge value by 1 to display on your app's icon.
     - warning: For Apple OS's only.
     - returns: A mutated instance of `ParsePushPayloadApple` for easy chaining.
     */
    public func incrementBadge() -> Self {
        var mutablePayload = self
        mutablePayload.badge = AnyCodable(ParseOperationIncrement(amount: 1))
        return mutablePayload
    }
}
