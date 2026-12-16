//
//  ParsePushNotificationBody.swift
//  ParseSwift
//
//  Created by Corey Baker on 9/17/24.
//  Copyright © 2024 Network Reconnaissance Lab. All rights reserved.
//

import Foundation

/// The request body sent to the Parse Server `push` endpoint.
struct ParsePushNotificationBody: ParseTypeable {
    var `where`: QueryWhere?
    var channels: Set<String>?
    var data: AnyCodable?
    var pushTime: Date?
    var expirationTime: TimeInterval?
    var expirationInterval: Int?

    enum CodingKeys: String, CodingKey {
        case pushTime = "push_time"
        case expirationTime = "expiration_time"
        case expirationInterval = "expiration_interval"
        case `where`, channels, data
    }

    /**
     Create the request body for a push notification.

     The payload type is checked at run time, not at compile time, because callers such as
     `ParsePush.sendCommand()` only know that the payload is `ParsePushPayloadable`.
     A payload that conforms to `ParsePushApplePayload` is wrapped in `ParsePushAppleNotification`,
     which nests it under `aps` and lifts the notification header fields to the top level of `data`.
     Any other payload is sent as is.
     - parameter push: The push notification to send.
     */
    init<T: ParsePushPayloadable>(push: ParsePush<T>) {
        self.where = push.where
        self.channels = push.channels
        self.pushTime = push.pushTime
        self.expirationTime = push.expirationTime
        self.expirationInterval = push.expirationInterval
        guard let payload = push.payload else {
            return
        }
        if let applePayload = payload as? any ParsePushApplePayload {
            self.data = Self.appleData(applePayload)
        } else {
            self.data = AnyCodable(payload)
        }
    }

    static func appleData<P: ParsePushApplePayload>(_ payload: P) -> AnyCodable {
        AnyCodable(ParsePushAppleNotification(payload: payload))
    }
}
