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
}
