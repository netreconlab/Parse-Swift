//
//  ParsePushAppleNotification.swift
//  ParseSwift
//
//  Created by Corey Baker on 9/16/24.
//  Copyright © 2024 Network Reconnaissance Lab. All rights reserved.
//

import Foundation

/**
 The `data` of an Apple push request in the format the parse-server-push-adapter expects.
 The payload is nested under `aps` and is delivered to the device as is. The notification
 header fields sit next to `aps` and are used by the adapter to build the APNs request headers.

 The `badge` also sits next to `aps`, because Parse Server reads it from `data.badge` to
 update the `badge` of each installation and to replace an `Increment` with the new count.
 The adapter then copies the number into `aps`. The keys are encoded in sorted order, so
 `aps` comes before `badge` and the adapter does not replace the badge it copied.
 Only the badge of a `ParsePushPayloadApple` is moved; see `ParsePushAppleBadgeable`.
 */
struct ParsePushAppleNotification<P: ParsePushApplePayload>: ParsePushAppleHeader, ParsePushPayloadable {

    // Notification Header properties set by parse-server-push-adapter.
    var collapseId: String?
    var priority: Int?
    var pushType: ParsePushPayloadApple.PushType?
    var topic: String?

    // Notification Header properties used for broadcast push notifications.
    var id: UUID?
    var requestId: UUID?
    var channelId: String?

    // The badge, read by Parse Server from `data.badge` and copied into `aps` by the adapter.
    var badge: AnyCodable?

    // The `aps` payload delivered to the device.
    var payload: P?

    init() {}

    init(payload: P) {
        self.id = payload.id
        self.collapseId = payload.collapseId
        self.requestId = payload.requestId
        self.channelId = payload.channelId
        self.priority = payload.priority
        self.topic = payload.topic
        self.pushType = payload.pushType
        if var badgeable = payload as? any ParsePushAppleBadgeable,
           let badge = badgeable.badge {
            self.badge = badge
            badgeable.badge = nil
            self.payload = badgeable as? P ?? payload
        } else {
            self.payload = payload
        }
    }

    enum CodingKeys: String, CodingKey {
        case payload = "aps"
        case collapseId, priority, topic, id, requestId, channelId, pushType, badge
    }

    /**
     Copy the header fields that are present back onto a payload.
     This is the reverse of `init(payload:)` and is used when decoding `data` that
     was sent in this format, for example the `payload` of a `ParsePushStatus`.
     Header fields and a `badge` that are missing keep the value already set on `payload`.
     - parameter payload: The payload to update.
     - returns: The payload with the header fields applied.
     */
    func applyHeaders(to payload: P) -> P {
        var updatedPayload = payload
        if let id = id {
            updatedPayload.id = id
        }
        if let requestId = requestId {
            updatedPayload.requestId = requestId
        }
        if let channelId = channelId {
            updatedPayload.channelId = channelId
        }
        if let collapseId = collapseId {
            updatedPayload.collapseId = collapseId
        }
        if let priority = priority {
            updatedPayload.priority = priority
        }
        if let topic = topic {
            updatedPayload.topic = topic
        }
        if let pushType = pushType {
            updatedPayload.pushType = pushType
        }
        if let badge = badge,
           var badgeable = updatedPayload as? any ParsePushAppleBadgeable {
            badgeable.badge = badge
            updatedPayload = badgeable as? P ?? updatedPayload
        }
        return updatedPayload
    }
}

/**
 An Apple payload that stores a `badge`. `ParsePushAppleNotification` moves the badge
 out of `aps` and next to it when the payload is sent, and back when it is decoded.
 Only `ParsePushPayloadApple` conforms. The protocol is internal on purpose: a badge in
 another `ParsePushApplePayload` type stays inside `aps`, as `ParsePushApplePayload` documents.
 */
protocol ParsePushAppleBadgeable {
    var badge: AnyCodable? { get set }
}

extension ParsePushPayloadApple: ParsePushAppleBadgeable {}

/// The keys used to detect `data` that is in the `ParsePushAppleNotification` format.
enum ParsePushAppleNotificationKey: String, CodingKey {
    case aps
}
