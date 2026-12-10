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
        relevanceScore = try Self.decodeIfPresent(Double.self, apsValues, keys: ["relevance-score"])
        targetContentId = try Self.decodeIfPresent(String.self,
                                                   apsValues,
                                                   keys: ["target-content-id", "targetContentIdentifier"])
        mutableContent = try Self.decodeAny(apsValues, first: "mutable-content", second: "mutableContent")
        contentAvailable = try Self.decodeAny(apsValues, first: "content-available", second: "contentAvailable")
        priority = try Self.decodePriority(values)
        pushType = try Self.decodeIfPresent(ParsePushPayloadApple.PushType.self,
                                            values,
                                            keys: ["pushType", "push_type"])
        collapseId = try Self.decodeIfPresent(String.self, values, keys: ["collapseId", "collapse_id"])
        category = try apsValues.decodeIfPresent(String.self, forKey: .key("category"))
        sound = try apsValues.decodeIfPresent(AnyCodable.self, forKey: .key("sound"))
        badge = try apsValues.decodeIfPresent(AnyCodable.self, forKey: .key("badge"))
        alert = try Self.decodeAlert(apsValues)
        threadId = try Self.decodeIfPresent(String.self, apsValues, keys: ["thread-id", "threadId"])
        topic = try values.decodeIfPresent(String.self, forKey: .key("topic"))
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
