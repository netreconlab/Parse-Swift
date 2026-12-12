//
//  ParsePushPayloadAny.swift
//  ParseSwift
//
//  Created by Corey Baker on 6/8/22.
//  Copyright © 2022 Network Reconnaissance Lab. All rights reserved.
//

import Foundation

/**
 The payload data for both a `ParsePushPayloadApple` and
 `ParsePushPayloadFirebase` push notification.

 Use this type to read the `payload` of a `ParsePushStatus` when your pushes mix platforms.
 It decodes the `aps` format that `ParsePushPayloadApple` is sent in and the flat format
 sent by earlier versions of the SDK.
 - warning: When you send this payload, it is encoded flat, not under `aps`, so the same
 `data` can also go to Android installations. The Apple fields use the flat keys that the
 parse-server-push-adapter reads: it copies `alert`, `badge`, `sound`, `category`, `threadId`,
 `interruptionLevel`, `targetContentIdentifier`, `content-available`, and `mutable-content` into
 `aps`, and reads the header fields (`pushType`, `collapseId`, `priority`, `topic`, `id`,
 `requestId`, and `channelId`). The adapter has no flat key for `filterCriteria`, `urlArgs`, or
 `relevanceScore`, so they reach the device as custom data outside `aps`, where the system ignores
 them. To send them, use `convertToApple()` and send the `ParsePushPayloadApple`.
 */
public struct ParsePushPayloadAny: ParsePushApplePayloadable, ParsePushFirebasePayloadable {
    public var topic: String?
    public var collapseId: String?
    public var pushType: ParsePushPayloadApple.PushType?
    public var category: String?
    public var urlArgs: [String]?
    public var targetContentId: String?
    public var threadId: String?
    public var interruptionLevel: String?
    public var relevanceScore: Double?
    public var uri: URL?
    public var title: String?
    public var collapseKey: String?
    public var delayWhileIdle: Bool?
    public var restrictedPackageName: String?
    public var dryRun: Bool?
    public var data: [String: String]?
    public var notification: ParsePushFirebaseNotification?
    public var alert: ParsePushAppleAlert?
    /**
     The unique ID for the notification. Sent as the `apns-id` header.
     - note: For Apple OS's only.
     */
    public var id: UUID?
    /**
     The unique ID for this request.
     - note: For Apple OS's only. Used for broadcast push notifications.
     */
    public var requestId: UUID?
    /**
     A base64-encoded string that identifies the channel to publish the payload.
     - note: For Apple OS's only. Used for broadcast push notifications.
     */
    public var channelId: String?
    /**
     The criteria the system evaluates to determine if it displays the notification in the current Focus.
     - note: For Apple OS's only. The parse-server-push-adapter only delivers this value inside `aps`,
     so send it with `ParsePushPayloadApple`, for example by using `convertToApple()`.
     */
    public var filterCriteria: String?
    var badge: AnyCodable?
    var sound: AnyCodable?
    var priority: AnyCodable?
    var contentAvailable: AnyCodable?
    var mutableContent: AnyCodable?

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: RawCodingKey.self)
        // An Apple push sent by this SDK nests the Apple payload under `aps` and keeps
        // the notification header fields next to it. Other pushes use a flat format,
        // so read the Apple payload fields from `aps` when it is present.
        let apsValues: KeyedDecodingContainer<RawCodingKey>
        if values.contains(.key("aps")) {
            apsValues = try values.nestedContainer(keyedBy: RawCodingKey.self, forKey: .key("aps"))
        } else {
            apsValues = values
        }
        // Earlier versions of this type wrote `relevanceScore` and `targetContentId`.
        relevanceScore = try Self.decodeIfPresent(Double.self, apsValues, keys: ["relevance-score", "relevanceScore"])
        targetContentId = try Self.decodeIfPresent(String.self,
                                                   apsValues,
                                                   keys: ["target-content-id",
                                                          "targetContentIdentifier",
                                                          "targetContentId"])
        mutableContent = try Self.decodeAny(apsValues, first: "mutable-content", second: "mutableContent")
        contentAvailable = try Self.decodeAny(apsValues, first: "content-available", second: "contentAvailable")
        priority = try Self.decodePriority(values)
        pushType = try Self.decodeIfPresent(ParsePushPayloadApple.PushType.self,
                                            values,
                                            keys: ["pushType", "push_type"])
        collapseId = try Self.decodeIfPresent(String.self, values, keys: ["collapseId", "collapse_id"])
        category = try apsValues.decodeIfPresent(String.self, forKey: .key("category"))
        sound = try apsValues.decodeIfPresent(AnyCodable.self, forKey: .key("sound"))
        // The `aps` format keeps the badge next to `aps`, where Parse Server reads it.
        badge = try values.decodeIfPresent(AnyCodable.self, forKey: .key("badge"))
            ?? apsValues.decodeIfPresent(AnyCodable.self, forKey: .key("badge"))
        alert = try Self.decodeAlert(apsValues)
        threadId = try Self.decodeIfPresent(String.self, apsValues, keys: ["thread-id", "threadId"])
        topic = try values.decodeIfPresent(String.self, forKey: .key("topic"))
        // This payload can hold data for any platform, where these keys may be custom
        // data in another format. Only a value in the APNs format is read as the header field.
        id = try? values.decodeIfPresent(UUID.self, forKey: .key("id"))
        requestId = try? values.decodeIfPresent(UUID.self, forKey: .key("requestId"))
        channelId = try? values.decodeIfPresent(String.self, forKey: .key("channelId"))
        filterCriteria = try Self.decodeIfPresent(String.self,
                                                  apsValues,
                                                  keys: ["filter-criteria", "filterCriteria"])
        interruptionLevel = try Self.decodeIfPresent(String.self,
                                                     apsValues,
                                                     keys: ["interruption-level", "interruptionLevel"])
        urlArgs = try Self.decodeIfPresent([String].self, apsValues, keys: ["url-args", "urlArgs"])
        title = try values.decodeIfPresent(String.self, forKey: .key("title"))
        uri = try values.decodeIfPresent(URL.self, forKey: .key("uri"))
        collapseKey = try values.decodeIfPresent(String.self, forKey: .key("collapseKey"))
        delayWhileIdle = try values.decodeIfPresent(Bool.self, forKey: .key("delayWhileIdle"))
        restrictedPackageName = try values.decodeIfPresent(String.self, forKey: .key("restrictedPackageName"))
        dryRun = try values.decodeIfPresent(Bool.self, forKey: .key("dryRun"))
        data = try values.decodeIfPresent([String: String].self, forKey: .key("data"))
        notification = try values.decodeIfPresent(ParsePushFirebaseNotification.self, forKey: .key("notification"))
    }

    /// Decode the value of the first key in `keys` that is present.
    static func decodeIfPresent<T: Decodable>(
        _ type: T.Type,
        _ values: KeyedDecodingContainer<RawCodingKey>,
        keys: [String]
    ) throws -> T? {
        guard let key = keys.first(where: { values.contains(.key($0)) }) else {
            return nil
        }
        return try values.decodeIfPresent(type, forKey: .key(key))
    }

    static func decodeAny(
        _ values: KeyedDecodingContainer<RawCodingKey>,
        first: String,
        second: String
    ) throws -> AnyCodable? {
        do {
            return try values.decode(AnyCodable.self, forKey: .key(first))
        } catch {
            return try values.decodeIfPresent(AnyCodable.self, forKey: .key(second))
        }
    }

    static func decodePriority(
        _ values: KeyedDecodingContainer<RawCodingKey>
    ) throws -> AnyCodable? {
        do {
            let priorityInt = try values.decode(Int.self, forKey: .key("priority"))
            return AnyCodable(priorityInt)
        } catch {
            if let priorityString = try values.decodeIfPresent(String.self, forKey: .key("priority")),
                let priorityEnum = ParsePushPayloadFirebase.PushPriority(rawValue: priorityString) {
                return AnyCodable(priorityEnum)
            }
            return nil
        }
    }

    static func decodeAlert(
        _ values: KeyedDecodingContainer<RawCodingKey>
    ) throws -> ParsePushAppleAlert? {
        do {
            return try values.decode(ParsePushAppleAlert.self, forKey: .key("alert"))
        } catch {
            if let alertBody = try? values.decode(String.self, forKey: .key("alert")) {
                return ParsePushAppleAlert(body: alertBody)
            }
            return nil
        }
    }

    public init() {}

    /**
     Convert the current `ParsePushPayloadAny` to `ParsePushPayloadApple`.
     - returns: A `ParsePushPayloadApple` instance.
     */
    public func convertToApple() -> ParsePushPayloadApple {
        var payload = ParsePushPayloadApple()
        payload.topic = topic
        payload.collapseId = collapseId
        // Only override the default `pushType` when a value is present so the
        // resulting payload keeps its default when converting from an `Any` payload
        // that does not specify one.
        if let pushType = pushType {
            payload.pushType = pushType
        }
        payload.category = category
        payload.urlArgs = urlArgs
        payload.targetContentId = targetContentId
        payload.threadId = threadId
        payload.interruptionLevel = interruptionLevel
        payload.relevanceScore = relevanceScore
        payload.alert = alert
        payload.id = id
        payload.requestId = requestId
        payload.channelId = channelId
        payload.filterCriteria = filterCriteria
        payload.badge = badge
        payload.sound = sound
        if let priority = priority?.value as? Int {
            payload.priority = priority
        }
        if let contentAvailable = contentAvailable?.value as? Int {
            payload.contentAvailable = contentAvailable
        }
        if let mutableContent = mutableContent?.value as? Int {
            payload.mutableContent = mutableContent
        }
        return payload
    }

    /**
     Convert the current `ParsePushPayloadAny` to `ParsePushPayloadFirebase`.
     - returns: A `ParsePushPayloadFirebase` instance.
     */
    public func convertToFirebase() -> ParsePushPayloadFirebase {
        var payload = ParsePushPayloadFirebase()
        payload.uri = uri
        payload.title = title
        payload.collapseKey = collapseKey
        payload.delayWhileIdle = delayWhileIdle
        payload.restrictedPackageName = restrictedPackageName
        payload.dryRun = dryRun
        payload.data = data
        payload.notification = notification
        if let priority = priority?.value as? ParsePushPayloadFirebase.PushPriority {
            payload.priority = priority
        }
        if let contentAvailable = contentAvailable?.value as? Bool {
            payload.contentAvailable = contentAvailable
        }
        if let mutableContent = mutableContent?.value as? Bool {
            payload.mutableContent = mutableContent
        }
        return payload
    }
}

// MARK: Encodable
extension ParsePushPayloadAny {
    /*
     Encodes the flat format. The Apple fields use the keys that the
     parse-server-push-adapter reads from a flat `data` (`src/APNS.js`), and
     every key written here is read back by `init(from:)`.
     */
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: RawCodingKey.self)
        // Apple notification header fields.
        try container.encodeIfPresent(topic, forKey: .key("topic"))
        try container.encodeIfPresent(collapseId, forKey: .key("collapseId"))
        try container.encodeIfPresent(pushType, forKey: .key("pushType"))
        try container.encodeIfPresent(id, forKey: .key("id"))
        try container.encodeIfPresent(requestId, forKey: .key("requestId"))
        try container.encodeIfPresent(channelId, forKey: .key("channelId"))
        // Read by both the Apple and Firebase adapters.
        try container.encodeIfPresent(priority, forKey: .key("priority"))
        try container.encodeIfPresent(title, forKey: .key("title"))
        // Apple fields the adapter copies into `aps`.
        try container.encodeIfPresent(alert, forKey: .key("alert"))
        try container.encodeIfPresent(badge, forKey: .key("badge"))
        try container.encodeIfPresent(sound, forKey: .key("sound"))
        try container.encodeIfPresent(category, forKey: .key("category"))
        try container.encodeIfPresent(threadId, forKey: .key("threadId"))
        try container.encodeIfPresent(interruptionLevel, forKey: .key("interruptionLevel"))
        try container.encodeIfPresent(targetContentId, forKey: .key("targetContentIdentifier"))
        try container.encodeIfPresent(contentAvailable, forKey: .key("content-available"))
        try container.encodeIfPresent(mutableContent, forKey: .key("mutable-content"))
        // Apple fields the adapter has no flat key for.
        try container.encodeIfPresent(relevanceScore, forKey: .key("relevance-score"))
        try container.encodeIfPresent(urlArgs, forKey: .key("urlArgs"))
        try container.encodeIfPresent(filterCriteria, forKey: .key("filterCriteria"))
        // Firebase fields.
        try container.encodeIfPresent(uri, forKey: .key("uri"))
        try container.encodeIfPresent(collapseKey, forKey: .key("collapseKey"))
        try container.encodeIfPresent(delayWhileIdle, forKey: .key("delayWhileIdle"))
        try container.encodeIfPresent(restrictedPackageName, forKey: .key("restrictedPackageName"))
        try container.encodeIfPresent(dryRun, forKey: .key("dryRun"))
        try container.encodeIfPresent(data, forKey: .key("data"))
        try container.encodeIfPresent(notification, forKey: .key("notification"))
    }
}
