//
//  ParsePushPayloadAppleLiveActivityTests.swift
//  ParseSwift
//
//  Created by Corey Baker on 12/10/26.
//  Copyright © 2026 Network Reconnaissance Lab. All rights reserved.
//

import Foundation
import XCTest
@testable import ParseSwift

/// A developer's own `ParsePushApplePayload` type that stores a `badge`.
private struct LiveActivityTestCustomApplePayload: ParsePushApplePayload {
    var id: UUID?
    var requestId: UUID?
    var channelId: String?
    var collapseId: String?
    var priority: Int?
    var topic: String?
    var pushType: ParsePushPayloadApple.PushType?
    var contentAvailable: Int?
    var mutableContent: Int?
    var alert: ParsePushAppleAlert?
    var category: String?
    var urlArgs: [String]?
    var targetContentId: String?
    var threadId: String?
    var interruptionLevel: String?
    var relevanceScore: Double?
    var badge: Int?

    enum CodingKeys: String, CodingKey {
        case alert, badge
    }
}

class ParsePushPayloadAppleLiveActivityTests: XCTestCase, @unchecked Sendable {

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

    func encodedSendData<V: ParsePushPayloadable>(_ push: ParsePush<V>) throws -> [String: Any] {
        let encoded = try ParseCoding.jsonEncoder().encode(push.sendCommand().body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        return try XCTUnwrap(json["data"] as? [String: Any])
    }

    func testInputPushTokenAndChannelAreSentInsideAps() throws {
        var payload = ParsePushPayloadAppleLiveActivity(event: .start, timestamp: 1685952000)
        payload.inputPushToken = 1
        payload.inputPushChannel = "dHN0LXNyY2gtY2hubA=="
        let data = try encodedSendData(ParsePush(payload: payload))
        XCTAssertNil(data["input-push-token"])
        XCTAssertNil(data["input-push-channel"])
        XCTAssertNil(data["inputPushToken"])
        XCTAssertNil(data["inputPushChannel"])
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertEqual(aps["input-push-token"] as? Int, 1)
        XCTAssertEqual(aps["input-push-channel"] as? String, "dHN0LXNyY2gtY2hubA==")
        XCTAssertNil(aps["inputPushToken"])
        XCTAssertNil(aps["inputPushChannel"])
    }

    func testInputPushTokenAndChannelDecode() throws {
        var payload = ParsePushPayloadAppleLiveActivity(event: .start, timestamp: 1685952000)
        payload.inputPushToken = 1
        payload.inputPushChannel = "dHN0LXNyY2gtY2hubA=="

        // The format sent by `ParsePush` and stored by Parse Server in `_PushStatus`.
        let notification = ParsePushAppleNotification(payload: payload)
        let encoded = try ParseCoding.jsonEncoder().encode(notification)
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAppleLiveActivity.self, from: encoded)
        XCTAssertEqual(decoded.inputPushToken, 1)
        XCTAssertEqual(decoded.inputPushChannel, "dHN0LXNyY2gtY2hubA==")
        XCTAssertEqual(decoded, payload)

        // The payload on its own, as it appears inside `aps`.
        guard let jsonData = "{\"event\":\"start\",\"input-push-channel\":\"channel\",\"input-push-token\":1}"
            .data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decodedFlat = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAppleLiveActivity.self,
                                                               from: jsonData)
        XCTAssertEqual(decodedFlat.event, .start)
        XCTAssertEqual(decodedFlat.inputPushToken, 1)
        XCTAssertEqual(decodedFlat.inputPushChannel, "channel")
    }

    func testInputPushTokenAndChannelAreOmittedWhenNil() throws {
        let payload = ParsePushPayloadAppleLiveActivity(event: .update, timestamp: 1685952000)
        let data = try encodedSendData(ParsePush(payload: payload))
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertNil(aps["input-push-token"])
        XCTAssertNil(aps["input-push-channel"])
    }

    func testLiveActivityHasNoBadgeOrSound() throws {
        // A stored push with a badge or sound still decodes, but neither is kept or sent again.
        // swiftlint:disable:next line_length
        guard let jsonData = "{\"aps\":{\"badge\":1,\"event\":\"update\",\"sound\":\"chime.aiff\"},\"badge\":2,\"pushType\":\"liveactivity\"}"
            .data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAppleLiveActivity.self, from: jsonData)
        XCTAssertEqual(decoded.event, .update)
        let data = try encodedSendData(ParsePush(payload: decoded))
        XCTAssertNil(data["badge"])
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertNil(aps["badge"])
        XCTAssertNil(aps["sound"])
        XCTAssertEqual(aps["event"] as? String, "update")
    }

    func testCustomApplePayloadKeepsBadgeInsideAps() throws {
        // Only `ParsePushPayloadApple` moves its badge next to `aps`, as `ParsePushApplePayload` documents.
        var payload = LiveActivityTestCustomApplePayload(body: "hello world")
        payload.badge = 3
        payload.pushType = .alert
        let data = try encodedSendData(ParsePush(payload: payload))
        XCTAssertNil(data["badge"])
        XCTAssertEqual(data["pushType"] as? String, "alert")
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertEqual(aps["badge"] as? Int, 3)
        let alert = try XCTUnwrap(aps["alert"] as? [String: Any])
        XCTAssertEqual(alert["body"] as? String, "hello world")
    }

    func testAlertSoundIsSentInsideAlert() throws {
        var alert = ParsePushAppleAlert(body: "The game has started!")
        alert.sound = "chime.aiff"
        var payload = ParsePushPayloadAppleLiveActivity(event: .start, timestamp: 1685952000)
        payload.alert = alert
        let data = try encodedSendData(ParsePush(payload: payload))
        XCTAssertNil(data["sound"])
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertNil(aps["sound"])
        let encodedAlert = try XCTUnwrap(aps["alert"] as? [String: Any])
        XCTAssertEqual(encodedAlert["body"] as? String, "The game has started!")
        XCTAssertEqual(encodedAlert["sound"] as? String, "chime.aiff")

        // The sound reads back from the format stored in `_PushStatus`.
        let notification = ParsePushAppleNotification(payload: payload)
        let encoded = try ParseCoding.jsonEncoder().encode(notification)
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAppleLiveActivity.self, from: encoded)
        XCTAssertEqual(decoded.alert?.sound, "chime.aiff")
        XCTAssertEqual(decoded, payload)
    }

    func testAlertSoundIsOmittedWhenNil() throws {
        let alert = ParsePushAppleAlert(body: "hello")
        let encoded = try ParseCoding.jsonEncoder().encode(alert)
        XCTAssertEqual(String(decoding: encoded, as: UTF8.self), "{\"body\":\"hello\"}")
        guard let jsonData = "{\"body\":\"hello\",\"sound\":\"default\"}".data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushAppleAlert.self, from: jsonData)
        XCTAssertEqual(decoded.sound, "default")
        XCTAssertEqual(decoded.body, "hello")
    }

    @available(*, deprecated, message: "Tests the deprecated initializers.")
    func testDeprecatedInitializersLeaveEventAndTimestampNil() throws {
        let empty = ParsePushPayloadAppleLiveActivity()
        let withBody = ParsePushPayloadAppleLiveActivity(body: "Goal!")
        let withAlert = ParsePushPayloadAppleLiveActivity(alert: ParsePushAppleAlert(body: "Goal!"))
        for payload in [empty, withBody, withAlert] {
            XCTAssertNil(payload.event)
            XCTAssertNil(payload.timestamp)
            XCTAssertEqual(payload.priority, 5)
            XCTAssertEqual(payload.pushType, .liveactivity)
        }
        XCTAssertNil(empty.alert)
        XCTAssertEqual(withBody.alert?.body, "Goal!")
        XCTAssertEqual(withBody, withAlert)
    }

    func testEventInitializerMatchesDeprecatedDefaults() throws {
        // Generic code, such as decoding a `ParsePushStatus`, still reaches `init()` through
        // `ParsePushPayloadable`, so both initializers must share the same defaults.
        func makePayload<P: ParsePushPayloadable>(_ type: P.Type) -> P { P() }
        var empty = makePayload(ParsePushPayloadAppleLiveActivity.self)
        XCTAssertNil(empty.event)
        XCTAssertNil(empty.timestamp)
        empty.event = .update
        empty.timestamp = 1685952000
        XCTAssertEqual(empty, ParsePushPayloadAppleLiveActivity(event: .update, timestamp: 1685952000))
    }
}
