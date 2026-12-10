//
//  ParsePushTests.swift
//  ParseSwift
//
//  Created by Corey Baker on 6/11/22.
//  Copyright © 2022 Network Reconnaissance Lab. All rights reserved.
//

import Foundation
import XCTest
@testable import ParseSwift

/**
 For testing _PushStatus response of at least Parse Server 5.2.1 and below.
 - warning: This struct should be kept inline with `ParsePushStatus`
 so tests do not break.
*/
internal struct ParsePushStatusResponse: ParseObject {

    var originalData: Data?

    var objectId: String?

    var createdAt: Date?

    var updatedAt: Date?

    var ACL: ParseACL?

    var query: String?

    var pushTime: Date?

    var source: String?

    var payload: String?

    var title: String?

    var expiry: Int?

    var expirationInterval: String?

    var status: String?

    var numSent: Int?

    var numFailed: Int?

    var pushHash: String?

    var errorMessage: ParseError?

    var sentPerType: [String: Int]?

    var failedPerType: [String: Int]?

    var sentPerUTCOffset: [String: Int]?

    var failedPerUTCOffset: [String: Int]?

    var count: Int?

    init() {}

    func setQueryWhere(_ query: QueryWhere) throws -> Self {
        var mutatingResponse = self
        let whereData = try ParseCoding.jsonEncoder().encode(query)
        let whereString = String(decoding: whereData, as: UTF8.self)
        mutatingResponse.query = whereString
        return mutatingResponse
    }

    func setPayload<V: ParsePushPayloadable>(_ payload: V) throws -> Self {
        var mutatingResponse = self
        let payloadData = try ParseCoding.jsonEncoder().encode(payload)
        let payloadString = String(decoding: payloadData, as: UTF8.self)
        mutatingResponse.payload = payloadString
        return mutatingResponse
    }

    enum CodingKeys: String, CodingKey {
        case expirationInterval = "expiration_interval"
        case objectId, createdAt, updatedAt, ACL
        case count, failedPerUTCOffset, sentPerUTCOffset,
             sentPerType, failedPerType, errorMessage, pushHash,
             numFailed, numSent, status, expiry, title, source,
             pushTime, query, payload
    }
}

private struct PushTestContentState: Codable, Sendable, Equatable {
    var score: Int
    var status: String
}

/// A developer's own Apple payload that only conforms to `ParsePushApplePayloadable`.
private struct PushTestCustomApplePayload: ParsePushApplePayloadable {
    var pushType: ParsePushPayloadApple.PushType?
    var alert: ParsePushAppleAlert?
    var category: String?
    var urlArgs: [String]?
    var targetContentId: String?
    var threadId: String?
    var interruptionLevel: String?
    var relevanceScore: Double?
}

class ParsePushTests: XCTestCase, @unchecked Sendable {

    struct Installation: ParseInstallation {
        var installationId: String?
        var deviceType: String?
        var deviceToken: String?
        var badge: Int?
        var timeZone: String?
        var channels: [String]?
        var appName: String?
        var appIdentifier: String?
        var appVersion: String?
        var parseVersion: String?
        var localeIdentifier: String?
        var objectId: String?
        var createdAt: Date?
        var updatedAt: Date?
        var ACL: ParseACL?
        var originalData: Data?
        var customKey: String?

        //: Implement your own version of merge
        func merge(with object: Self) throws -> Self {
            var updated = try mergeParse(with: object)
            if updated.shouldRestoreKey(\.customKey,
                                         original: object) {
                updated.customKey = object.customKey
            }
            return updated
        }
    }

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

    func testInitializers() throws {
        let applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
        let fcmPayload = ParsePushPayloadFirebase(notification: .init(body: "Bye FCM"))
        let installationQuery = Installation.query(isNotNull(key: "objectId"))

        // An Apple payload is described in the format that is sent to the server.
        let push = ParsePush(payload: applePayload)
        XCTAssertEqual(push.debugDescription,
                       "{\"data\":{\"aps\":{\"alert\":{\"body\":\"Hello from ParseSwift!\"}},\"pushType\":\"alert\"}}")
        let push2 = ParsePush(payload: applePayload, query: installationQuery)
        XCTAssertEqual(push2.debugDescription,
                       // swiftlint:disable:next line_length
                       "{\"data\":{\"aps\":{\"alert\":{\"body\":\"Hello from ParseSwift!\"}},\"pushType\":\"alert\"},\"where\":{\"objectId\":{\"$ne\":null}}}")
        let push3 = ParsePush(payload: applePayload, expirationInterval: 7)
        XCTAssertEqual(push3.debugDescription,
                       // swiftlint:disable:next line_length
                       "{\"data\":{\"aps\":{\"alert\":{\"body\":\"Hello from ParseSwift!\"}},\"pushType\":\"alert\"},\"expiration_interval\":7}")
        let push4 = ParsePush(payload: fcmPayload)
        XCTAssertEqual(push4.debugDescription,
                       "{\"data\":{\"notification\":{\"body\":\"Bye FCM\"}}}")
        let push5 = ParsePush(payload: fcmPayload, query: installationQuery)
        XCTAssertEqual(push5.debugDescription,
                       "{\"data\":{\"notification\":{\"body\":\"Bye FCM\"}},\"where\":{\"objectId\":{\"$ne\":null}}}")
        let push6 = ParsePush(payload: fcmPayload, query: installationQuery, expirationInterval: 7)
        XCTAssertEqual(push6.debugDescription,
                       // swiftlint:disable:next line_length
                       "{\"data\":{\"notification\":{\"body\":\"Bye FCM\"}},\"expiration_interval\":7,\"where\":{\"objectId\":{\"$ne\":null}}}")
    }

    func testChannels() throws {
        let currentDate = Date()
        let currentDateInterval = currentDate.timeIntervalSince1970
        let currentDateData = try ParseCoding.jsonEncoder().encode(currentDateInterval)
        guard let currentDateString = String(data: currentDateData, encoding: .utf8) else {
            XCTFail("Should have unwrapped")
            return
        }
        let fcmPayload = ParsePushPayloadFirebase(notification: .init(body: "Bye FCM"))
        var push = ParsePush(payload: fcmPayload, expirationDate: currentDate)
        push.channels = ["hello"]
        XCTAssertEqual(push.description,
                       // swiftlint:disable:next line_length
                       "{\"channels\":[\"hello\"],\"data\":{\"notification\":{\"body\":\"Bye FCM\"}},\"expiration_time\":\(currentDateString)}")
        guard let pushDate = push.expirationDate else {
            XCTFail("Should have unwrapped")
            return
        }
        XCTAssertLessThan(pushDate.timeIntervalSince(currentDate), 1)
        push.expirationTime = nil
        XCTAssertNil(push.expirationDate)
    }

    func encodedSendBody<V: ParsePushPayloadable>(_ push: ParsePush<V>) throws -> String {
        let encoded = try ParseCoding.jsonEncoder().encode(push.sendCommand().body)
        return String(decoding: encoded, as: UTF8.self)
    }

    func encodedSendData<V: ParsePushPayloadable>(_ push: ParsePush<V>) throws -> [String: Any] {
        let encoded = try ParseCoding.jsonEncoder().encode(push.sendCommand().body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        return try XCTUnwrap(json["data"] as? [String: Any])
    }

    func testSendCommandWrapsApplePayload() throws {
        var applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
            .setBadge(1)
        applePayload.topic = "com.parse.example"
        applePayload.collapseId = "hello"
        applePayload.priority = 10
        let installationQuery = Installation.query(isNotNull(key: "objectId"))
        let push = ParsePush(payload: applePayload, query: installationQuery)
        XCTAssertEqual(try encodedSendBody(push),
                       // swiftlint:disable:next line_length
                       "{\"data\":{\"aps\":{\"alert\":{\"body\":\"Hello from ParseSwift!\"}},\"badge\":1,\"collapseId\":\"hello\",\"priority\":10,\"pushType\":\"alert\",\"topic\":\"com.parse.example\"},\"where\":{\"objectId\":{\"$ne\":null}}}")
    }

    func testSendCommandSendsIncrementBadgeNextToAps() throws {
        // Parse Server reads `data.badge` to replace an `Increment` with each installation's count.
        let applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
            .incrementBadge()
        let data = try encodedSendData(ParsePush(payload: applePayload))
        let badge = try XCTUnwrap(data["badge"] as? [String: Any])
        XCTAssertEqual(badge["__op"] as? String, "Increment")
        XCTAssertEqual(badge["amount"] as? Int, 1)
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertNil(aps["badge"])
        XCTAssertNotNil(aps["alert"])
    }

    func testSendCommandEncodesApsBeforeBadge() throws {
        // The adapter assigns `aps` and then copies `badge` into it, so `aps` must come first.
        let applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
            .setBadge(1)
        let body = try encodedSendBody(ParsePush(payload: applePayload))
        let apsIndex = try XCTUnwrap(body.range(of: "\"aps\"")?.lowerBound)
        let badgeIndex = try XCTUnwrap(body.range(of: "\"badge\"")?.lowerBound)
        XCTAssertLessThan(apsIndex, badgeIndex)
    }

    func testSendCommandWrapsApplePayloadWithDefaults() throws {
        let applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
        let push = ParsePush(payload: applePayload, expirationInterval: 7)
        XCTAssertEqual(try encodedSendBody(push),
                       // swiftlint:disable:next line_length
                       "{\"data\":{\"aps\":{\"alert\":{\"body\":\"Hello from ParseSwift!\"}},\"pushType\":\"alert\"},\"expiration_interval\":7}")
    }

    func testSendCommandWrapsAppleBroadcastHeaders() throws {
        let id = UUID()
        let requestId = UUID()
        var applePayload = ParsePushPayloadApple(body: "Hello from ParseSwift!")
        applePayload.id = id
        applePayload.requestId = requestId
        applePayload.channelId = "dHN0LXNyY2gtY2hubA=="
        let push = ParsePush(payload: applePayload)
        let data = try encodedSendData(push)
        XCTAssertEqual(data["id"] as? String, id.uuidString)
        XCTAssertEqual(data["requestId"] as? String, requestId.uuidString)
        XCTAssertEqual(data["channelId"] as? String, "dHN0LXNyY2gtY2hubA==")
        XCTAssertEqual(data["pushType"] as? String, "alert")
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertNil(aps["id"])
        XCTAssertNil(aps["requestId"])
        XCTAssertNil(aps["channelId"])
        XCTAssertNil(aps["pushType"])
    }

    func testSendCommandWrapsLiveActivityUpdate() throws {
        let contentState = PushTestContentState(score: 3, status: "halftime")
        var payload = ParsePushPayloadAppleLiveActivity()
            .setContentState(contentState)
        payload.event = .update
        payload.timestamp = 1685952000
        var push = ParsePush(payload: payload)
        push.channels = ["scores"]
        XCTAssertEqual(try encodedSendBody(push),
                       // swiftlint:disable:next line_length
                       "{\"channels\":[\"scores\"],\"data\":{\"aps\":{\"content-state\":{\"score\":3,\"status\":\"halftime\"},\"event\":\"update\",\"timestamp\":1685952000},\"priority\":5,\"pushType\":\"liveactivity\"}}")
    }

    func testSendCommandWrapsLiveActivityStart() throws {
        let attributes = PushTestContentState(score: 0, status: "kickoff")
        var payload = ParsePushPayloadAppleLiveActivity(body: "The game started")
            .setAttributes(attributes)
            .setContentState(attributes)
        payload.event = .start
        payload.attributesType = "GameAttributes"
        payload.timestamp = 1685952000
        payload.priority = 10
        let push = ParsePush(payload: payload)
        let data = try encodedSendData(push)
        XCTAssertEqual(data["pushType"] as? String, "liveactivity")
        XCTAssertEqual(data["priority"] as? Int, 10)
        XCTAssertNil(data["topic"])
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertEqual(aps["event"] as? String, "start")
        XCTAssertEqual(aps["attributes-type"] as? String, "GameAttributes")
        XCTAssertEqual(aps["timestamp"] as? Int, 1685952000)
        let encodedAttributes = try XCTUnwrap(aps["attributes"] as? [String: Any])
        XCTAssertEqual(encodedAttributes["status"] as? String, "kickoff")
        let encodedContentState = try XCTUnwrap(aps["content-state"] as? [String: Any])
        XCTAssertEqual(encodedContentState["score"] as? Int, 0)
        let alert = try XCTUnwrap(aps["alert"] as? [String: Any])
        XCTAssertEqual(alert["body"] as? String, "The game started")
        XCTAssertNil(aps["priority"])
        XCTAssertNil(aps["pushType"])
    }

    func testSendCommandWrapsLiveActivityEnd() throws {
        var payload = ParsePushPayloadAppleLiveActivity()
            .setContentState(PushTestContentState(score: 7, status: "final"))
        payload.event = .end
        payload.timestamp = 1685952000
        payload.dismissalDate = 1685959200
        let push = ParsePush(payload: payload)
        let data = try encodedSendData(push)
        XCTAssertEqual(data["pushType"] as? String, "liveactivity")
        XCTAssertEqual(data["priority"] as? Int, 5)
        let aps = try XCTUnwrap(data["aps"] as? [String: Any])
        XCTAssertEqual(aps["event"] as? String, "end")
        XCTAssertEqual(aps["dismissal-date"] as? Int, 1685959200)
        XCTAssertNotNil(aps["content-state"])
    }

    func testSendCommandDoesNotWrapFirebasePayload() throws {
        let fcmPayload = ParsePushPayloadFirebase(notification: .init(body: "Bye FCM"))
        let installationQuery = Installation.query(isNotNull(key: "objectId"))
        let push = ParsePush(payload: fcmPayload, query: installationQuery, expirationInterval: 7)
        XCTAssertEqual(try encodedSendBody(push),
                       // swiftlint:disable:next line_length
                       "{\"data\":{\"notification\":{\"body\":\"Bye FCM\"}},\"expiration_interval\":7,\"where\":{\"objectId\":{\"$ne\":null}}}")
    }

    func testSendCommandDoesNotWrapAnyPayload() throws {
        var anyPayload = ParsePushPayloadAny()
        anyPayload.alert = ParsePushAppleAlert(body: "hello world")
        anyPayload.pushType = .background
        anyPayload.filterCriteria = "myFocus"
        let push = ParsePush(payload: anyPayload)
        let data = try encodedSendData(push)
        XCTAssertNil(data["aps"])
        XCTAssertEqual(data["pushType"] as? String, "background")
        // Sent flat, as documented on `ParsePushPayloadAny`.
        XCTAssertEqual(data["filterCriteria"] as? String, "myFocus")
        let alert = try XCTUnwrap(data["alert"] as? [String: Any])
        XCTAssertEqual(alert["body"] as? String, "hello world")
    }

    func testSendCommandDoesNotWrapCustomApplePayloadable() throws {
        // Only `ParsePushApplePayload` types are nested under `aps`.
        var customPayload = PushTestCustomApplePayload(body: "hello world")
        customPayload.threadId = "yep"
        let data = try encodedSendData(ParsePush(payload: customPayload))
        XCTAssertNil(data["aps"])
        XCTAssertEqual(data["threadId"] as? String, "yep")
        let alert = try XCTUnwrap(data["alert"] as? [String: Any])
        XCTAssertEqual(alert["body"] as? String, "hello world")
    }
}
