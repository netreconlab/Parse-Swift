//
//  ParsePushAppleNotificationTests.swift
//  ParseSwift
//
//  Created by Relay on 12/10/26.
//  Copyright © 2026 Network Reconnaissance Lab. All rights reserved.
//

import Foundation
import XCTest
@testable import ParseSwift

// swiftlint:disable line_length

private struct NotificationTestContentState: Codable, Sendable, Equatable {
    var currentHealthLevel: Double
    var eventDescription: String
}

private struct NotificationTestDatedState: Codable, Sendable, Equatable {
    var endsAt: Date
    var status: String
}

class ParsePushAppleNotificationTests: XCTestCase, @unchecked Sendable {

    override func setUp() async throws {
        try await super.setUp()
        guard let url = URL(string: "http://localhost:1337/parse") else {
            XCTFail("Should create valid URL")
            return
        }
        try await ParseSwift.initialize(applicationId: "applicationId",
                                        clientKey: "clientKey",
                                        primaryKey: "primaryKey",
                                        serverURL: url,
                                        testing: true)
    }

    override func tearDown() async throws {
        try await super.tearDown()
        MockURLProtocol.removeAll()
        #if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
        try KeychainStore.shared.deleteAll()
        #endif
        try await ParseStorage.shared.deleteAll()
    }

    func testDecodeApplePayloadFromNotification() throws {
        var applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
            .setBadge(1)
            .setSound("default")
        applePayload.threadId = "yep"
        applePayload.interruptionLevel = "time-sensitive"
        applePayload.filterCriteria = "myFocus"
        applePayload.topic = "com.parse.example"
        applePayload.collapseId = "nope"
        applePayload.pushType = .background
        applePayload.priority = 5
        applePayload.id = UUID()
        applePayload.requestId = UUID()
        applePayload.channelId = "channel"

        // The format sent by `ParsePush` and stored by Parse Server in `_PushStatus`.
        let notification = ParsePushAppleNotification(payload: applePayload)
        let encoded = try ParseCoding.jsonEncoder().encode(notification)
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadApple.self, from: encoded)
        XCTAssertEqual(decoded, applePayload)

        let decodedNotification = try ParseCoding.jsonDecoder().decode(
            ParsePushAppleNotification<ParsePushPayloadApple>.self,
            from: encoded
        )
        XCTAssertEqual(decodedNotification.topic, "com.parse.example")
        XCTAssertEqual(decodedNotification.collapseId, "nope")
        XCTAssertEqual(decodedNotification.pushType, .background)
        XCTAssertEqual(decodedNotification.priority, 5)
        XCTAssertEqual(decodedNotification.id, applePayload.id)
        XCTAssertEqual(decodedNotification.requestId, applePayload.requestId)
        XCTAssertEqual(decodedNotification.channelId, "channel")
    }

    func testDecodeApplePayloadFromNotificationKeepsDefaults() throws {
        let applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
        guard let jsonData = "{\"aps\":{\"alert\":{\"body\":\"Hello from ParseSwift!\"}}}".data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadApple.self, from: jsonData)
        XCTAssertEqual(decoded, applePayload)
        XCTAssertEqual(decoded.pushType, .alert)
    }

    func testDecodeApplePayloadFromLegacyFlatFormat() throws {
        // The flat format sent by earlier versions of the SDK, which can still be
        // stored in the `payload` of older `_PushStatus` objects.
        guard let jsonData = "{\"alert\":{\"body\":\"pull up\"},\"badge\":1,\"collapse_id\":\"nope\",\"content-available\":1,\"interruptionLevel\":\"yolo\",\"mutable-content\":1,\"priority\":6,\"push_type\":\"background\",\"relevance-score\":2,\"sound\":\"wow\",\"targetContentIdentifier\":\"press\",\"threadId\":\"yep\",\"topic\":\"naw\",\"urlArgs\":[\"help\"]}".data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        var expected = ParsePushPayloadApple(body: "pull up")
            .setBadge(1)
            .setSound("wow")
        expected.collapseId = "nope"
        expected.contentAvailable = 1
        expected.interruptionLevel = "yolo"
        expected.mutableContent = 1
        expected.priority = 6
        expected.pushType = .background
        expected.relevanceScore = 2.0
        expected.targetContentId = "press"
        expected.threadId = "yep"
        expected.topic = "naw"
        expected.urlArgs = ["help"]
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadApple.self, from: jsonData)
        XCTAssertEqual(decoded, expected)
        // Both decoders read the legacy format the same way.
        let decodedAny = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAny.self, from: jsonData).convertToApple()
        XCTAssertEqual(decoded, decodedAny)
    }

    func testDecodeApplePayloadFromLegacyFlatFormatKeepsDefaults() throws {
        // Without `push_type`, the default push type is kept.
        guard let jsonData = "{\"alert\":{\"body\":\"pull up\"},\"threadId\":\"yep\"}".data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadApple.self, from: jsonData)
        XCTAssertEqual(decoded.pushType, .alert)
        XCTAssertEqual(decoded.threadId, "yep")
        XCTAssertNil(decoded.priority)
        XCTAssertNil(decoded.topic)
        XCTAssertNil(decoded.collapseId)
    }

    func testDecodeApplePayloadPrefersCurrentKeysOverLegacyKeys() throws {
        guard let jsonData = "{\"thread-id\":\"new\",\"threadId\":\"old\",\"target-content-id\":\"new\",\"targetContentIdentifier\":\"old\",\"interruption-level\":\"new\",\"interruptionLevel\":\"old\",\"url-args\":[\"new\"],\"urlArgs\":[\"old\"]}".data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadApple.self, from: jsonData)
        XCTAssertEqual(decoded.threadId, "new")
        XCTAssertEqual(decoded.targetContentId, "new")
        XCTAssertEqual(decoded.interruptionLevel, "new")
        XCTAssertEqual(decoded.urlArgs, ["new"])
    }

    func testDecodeLiveActivityFromNotification() throws {
        var payload = ParsePushPayloadAppleLiveActivity()
            .setContentState(NotificationTestContentState(currentHealthLevel: 1.0, eventDescription: "hi"))
        payload.event = .update
        payload.timestamp = 1685952000
        payload.staleDate = 1685955600
        payload.priority = 10
        payload.topic = "com.parse.example.push-type.liveactivity"

        let notification = ParsePushAppleNotification(payload: payload)
        let encoded = try ParseCoding.jsonEncoder().encode(notification)
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAppleLiveActivity.self, from: encoded)
        XCTAssertEqual(decoded.priority, 10)
        XCTAssertEqual(decoded.pushType, .liveactivity)
        XCTAssertEqual(decoded.topic, "com.parse.example.push-type.liveactivity")
        XCTAssertEqual(decoded.event, .update)
        XCTAssertEqual(decoded.timestamp, 1685952000)
        XCTAssertEqual(decoded.staleDate, 1685955600)
        XCTAssertNotNil(decoded.contentState)

        // Without a priority header, the Live Activity default is kept.
        guard let jsonData = "{\"aps\":{\"event\":\"end\"},\"pushType\":\"liveactivity\"}".data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decodedEnd = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAppleLiveActivity.self, from: jsonData)
        XCTAssertEqual(decodedEnd.event, .end)
        XCTAssertEqual(decodedEnd.priority, 5)
    }

    func testLiveActivityEventInitializer() throws {
        let payload = ParsePushPayloadAppleLiveActivity(event: .update, timestamp: 1685952000)
        XCTAssertEqual(payload.event, .update)
        XCTAssertEqual(payload.timestamp, 1685952000)
        XCTAssertEqual(payload.priority, 5)
        XCTAssertEqual(payload.pushType, .liveactivity)
        // The default timestamp is the time the payload is created.
        let before = Int(Date().timeIntervalSince1970)
        let defaultTimestamp = try XCTUnwrap(ParsePushPayloadAppleLiveActivity(event: .end).timestamp)
        let after = Int(Date().timeIntervalSince1970)
        XCTAssertGreaterThanOrEqual(defaultTimestamp, before)
        XCTAssertLessThanOrEqual(defaultTimestamp, after)
    }

    func testLiveActivityValuesUseDefaultJSONEncoding() throws {
        let endsAt = Date(timeIntervalSinceReferenceDate: 786000000.5)
        let contentState = NotificationTestDatedState(endsAt: endsAt, status: "halftime")
        var payload = ParsePushPayloadAppleLiveActivity()
            .setContentState(contentState)
            .setAttributes(contentState)
        payload.event = .start
        let push = ParsePush(payload: payload, pushTime: endsAt)
        let encoded = try ParseCoding.jsonEncoder().encode(push.sendCommand().body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])

        // The request fields keep the Parse date format.
        let pushTime = try XCTUnwrap(json["push_time"] as? [String: Any])
        XCTAssertEqual(pushTime["__type"] as? String, "Date")

        // The Live Activity values use the default format that ActivityKit decodes.
        let data = try XCTUnwrap(json["data"] as? [String: Any])
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        for key in ["content-state", "attributes"] {
            let value = try XCTUnwrap(aps[key] as? [String: Any])
            XCTAssertNil(value["endsAt"] as? [String: Any])
            XCTAssertEqual(value["endsAt"] as? Double, 786000000.5)
            let valueData = try JSONSerialization.data(withJSONObject: value)
            let decoded = try JSONDecoder().decode(NotificationTestDatedState.self, from: valueData)
            XCTAssertEqual(decoded, contentState)
        }
    }

    func testLiveActivityGettersAfterDecoding() throws {
        let endsAt = Date(timeIntervalSinceReferenceDate: 786000000.5)
        let contentState = NotificationTestDatedState(endsAt: endsAt, status: "final")
        let attributes = NotificationTestContentState(currentHealthLevel: 0.5, eventDescription: "start")
        var payload = ParsePushPayloadAppleLiveActivity()
            .setContentState(contentState)
            .setAttributes(attributes)
        payload.event = .end

        // The format sent by `ParsePush` and stored by Parse Server in `_PushStatus`.
        let notification = ParsePushAppleNotification(payload: payload)
        let encoded = try ParseCoding.jsonEncoder().encode(notification)
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAppleLiveActivity.self, from: encoded)
        let decodedContentState: NotificationTestDatedState = try decoded.getContentState()
        XCTAssertEqual(decodedContentState, contentState)
        let decodedAttributes: NotificationTestContentState = try decoded.getAttributes()
        XCTAssertEqual(decodedAttributes, attributes)
        XCTAssertEqual(decoded, payload)
        XCTAssertThrowsError(try decoded.getAttributes() as String)
        XCTAssertThrowsError(try decoded.getContentState() as NotificationTestContentState)
        XCTAssertThrowsError(try ParsePushPayloadAppleLiveActivity().getContentState() as NotificationTestDatedState)
        XCTAssertThrowsError(try ParsePushPayloadAppleLiveActivity().getAttributes() as NotificationTestDatedState)
    }

    func testParsePushEncodesApplePayloadAsSent() throws {
        var applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
        applePayload.topic = "com.parse.example"
        applePayload.priority = 10
        let push = ParsePush(payload: applePayload, expirationInterval: 7)
        let sentBody = try ParseCoding.jsonEncoder().encode(push.sendCommand().body)
        let encodedPush = try ParseCoding.jsonEncoder().encode(push)
        XCTAssertEqual(encodedPush, sentBody)
        XCTAssertEqual(push.description, String(decoding: sentBody, as: UTF8.self))

        let decoded = try ParseCoding.jsonDecoder().decode(ParsePush<ParsePushPayloadApple>.self, from: encodedPush)
        XCTAssertEqual(decoded.payload, applePayload)
        XCTAssertEqual(decoded.expirationInterval, 7)
    }

    func testDecodeAnyPayloadBroadcastFieldsAndFilterCriteria() throws {
        let id = UUID()
        let requestId = UUID()
        var applePayload = ParsePushPayloadApple(body: "hello")
            .setBadge(2)
        applePayload.id = id
        applePayload.requestId = requestId
        applePayload.channelId = "channel"
        applePayload.filterCriteria = "myFocus"
        let notification = ParsePushAppleNotification(payload: applePayload)
        let encoded = try ParseCoding.jsonEncoder().encode(notification)
        let decodedAny = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAny.self, from: encoded)
        XCTAssertEqual(decodedAny.id, id)
        XCTAssertEqual(decodedAny.requestId, requestId)
        XCTAssertEqual(decodedAny.channelId, "channel")
        XCTAssertEqual(decodedAny.filterCriteria, "myFocus")
        XCTAssertEqual(decodedAny.convertToApple(), applePayload)

        // The flat format keeps the header fields at the top level.
        let encodedAny = try ParseCoding.jsonEncoder().encode(decodedAny)
        let decodedFlat = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAny.self, from: encodedAny)
        XCTAssertEqual(decodedFlat.id, id)
        XCTAssertEqual(decodedFlat.requestId, requestId)
        XCTAssertEqual(decodedFlat.channelId, "channel")
        XCTAssertEqual(decodedFlat.filterCriteria, "myFocus")

        // Custom data that uses the same keys in another format does not fail decoding.
        guard let customData = "{\"id\":5,\"requestId\":\"custom\",\"channelId\":[1],\"alert\":\"hi\"}".data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decodedCustom = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAny.self, from: customData)
        XCTAssertNil(decodedCustom.id)
        XCTAssertNil(decodedCustom.requestId)
        XCTAssertNil(decodedCustom.channelId)
        XCTAssertEqual(decodedCustom.alert?.body, "hi")
    }
}
