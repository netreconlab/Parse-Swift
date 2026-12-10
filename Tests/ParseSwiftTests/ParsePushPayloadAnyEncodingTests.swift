//
//  ParsePushPayloadAnyEncodingTests.swift
//  ParseSwift
//
//  Created by Relay on 12/10/26.
//  Copyright © 2026 Network Reconnaissance Lab. All rights reserved.
//

import Foundation
import XCTest
@testable import ParseSwift

class ParsePushPayloadAnyEncodingTests: XCTestCase, @unchecked Sendable {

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

    func applePayload() -> ParsePushPayloadAny {
        var anyPayload = ParsePushPayloadAny()
        anyPayload.alert = ParsePushAppleAlert(body: "hello world")
        anyPayload.badge = AnyCodable(1)
        anyPayload.sound = AnyCodable("default")
        anyPayload.category = "game"
        anyPayload.threadId = "yep"
        anyPayload.interruptionLevel = "active"
        anyPayload.targetContentId = "press"
        anyPayload.contentAvailable = AnyCodable(1)
        anyPayload.mutableContent = AnyCodable(1)
        anyPayload.relevanceScore = 2.0
        anyPayload.urlArgs = ["help"]
        anyPayload.filterCriteria = "myFocus"
        anyPayload.topic = "com.parse.example"
        anyPayload.collapseId = "nope"
        anyPayload.pushType = .background
        anyPayload.priority = AnyCodable(5)
        return anyPayload
    }

    func testAppleFieldsUseTheKeysTheAdapterReads() throws {
        let data = try encodedSendData(ParsePush(payload: applePayload()))
        // Still sent flat, so the same `data` can go to Android installations.
        XCTAssertNil(data["aps"])
        // The keys parse-server-push-adapter `APNS.js` copies into `aps`.
        XCTAssertEqual(data["content-available"] as? Int, 1)
        XCTAssertEqual(data["mutable-content"] as? Int, 1)
        XCTAssertEqual(data["targetContentIdentifier"] as? String, "press")
        XCTAssertEqual(data["threadId"] as? String, "yep")
        XCTAssertEqual(data["interruptionLevel"] as? String, "active")
        XCTAssertEqual(data["category"] as? String, "game")
        XCTAssertEqual(data["badge"] as? Int, 1)
        XCTAssertEqual(data["sound"] as? String, "default")
        let alert = try XCTUnwrap(data["alert"] as? [String: Any])
        XCTAssertEqual(alert["body"] as? String, "hello world")
        // The header fields.
        XCTAssertEqual(data["pushType"] as? String, "background")
        XCTAssertEqual(data["collapseId"] as? String, "nope")
        XCTAssertEqual(data["topic"] as? String, "com.parse.example")
        XCTAssertEqual(data["priority"] as? Int, 5)
        // Fields the adapter has no flat key for.
        XCTAssertEqual(data["relevance-score"] as? Double, 2.0)
        XCTAssertEqual(data["urlArgs"] as? [String], ["help"])
        XCTAssertEqual(data["filterCriteria"] as? String, "myFocus")
        // The property names are no longer sent.
        XCTAssertNil(data["contentAvailable"])
        XCTAssertNil(data["mutableContent"])
        XCTAssertNil(data["targetContentId"])
        XCTAssertNil(data["relevanceScore"])
    }

    func testAppleFieldsRoundTrip() throws {
        let anyPayload = applePayload()
        let encoded = try ParseCoding.jsonEncoder().encode(anyPayload)
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAny.self, from: encoded)
        XCTAssertEqual(decoded.convertToApple(), anyPayload.convertToApple())
        XCTAssertEqual(decoded.targetContentId, "press")
        XCTAssertEqual(decoded.relevanceScore, 2.0)
        XCTAssertEqual(decoded.filterCriteria, "myFocus")
    }

    func testFirebaseFieldsRoundTrip() throws {
        var anyPayload = ParsePushPayloadAny()
        anyPayload.notification = ParsePushFirebaseNotification(title: "hello", body: "android")
        anyPayload.data = ["help": "you"]
        anyPayload.collapseKey = "nope"
        anyPayload.delayWhileIdle = false
        anyPayload.dryRun = false
        anyPayload.title = "peace"
        anyPayload.restrictedPackageName = "geez"
        anyPayload.uri = URL(string: "https://parse.org")
        anyPayload.priority = AnyCodable(ParsePushPayloadFirebase.PushPriority.high)
        let encoded = try ParseCoding.jsonEncoder().encode(anyPayload)
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAny.self, from: encoded)
        XCTAssertEqual(decoded.convertToFirebase(), anyPayload.convertToFirebase())
    }

    func testDecodesKeysWrittenByEarlierVersions() throws {
        // Earlier versions encoded `ParsePushPayloadAny` with its property names.
        // swiftlint:disable:next line_length
        guard let jsonData = "{\"contentAvailable\":1,\"mutableContent\":1,\"relevanceScore\":2,\"targetContentId\":\"press\"}"
            .data(using: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let decoded = try ParseCoding.jsonDecoder().decode(ParsePushPayloadAny.self, from: jsonData)
        let apple = decoded.convertToApple()
        XCTAssertEqual(apple.contentAvailable, 1)
        XCTAssertEqual(apple.mutableContent, 1)
        XCTAssertEqual(apple.relevanceScore, 2.0)
        XCTAssertEqual(apple.targetContentId, "press")
    }
}
