//
//  ParsePushAsyncTests.swift
//  ParseSwift
//
//  Created by Corey Baker on 6/11/22.
//  Copyright © 2022 Network Reconnaissance Lab. All rights reserved.
//

// Currently can't takeover URLSession with MockURLProtocol
// on Linux, Windows, etc. so disabling networking tests on
// those platforms.
#if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import ParseSwift

// swiftlint:disable type_body_length

class ParsePushAsyncTests: XCTestCase, @unchecked Sendable {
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

    @MainActor
    func testSend() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")

        let headers = ["X-Parse-Push-Status-Id": objectId]
        let results = BooleanResponse(result: true)
        MockURLProtocol.mockRequests { _ in
            do {
                let encoded = try ParseCoding.jsonEncoder().encode(results)
                return MockURLResponse(data: encoded, statusCode: 200, headerFields: headers)
            } catch {
                return nil
            }
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        let pushStatus = try await push.send()
        XCTAssertEqual(pushStatus, objectId)
    }

    @MainActor
    func testSendErrorServerReturnedFalse() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")

        let headers = ["X-Parse-Push-Status-Id": objectId]
        let results = BooleanResponse(result: false)
        MockURLProtocol.mockRequests { _ in
            do {
                let encoded = try ParseCoding.jsonEncoder().encode(results)
                return MockURLResponse(data: encoded, statusCode: 200, headerFields: headers)
            } catch {
                return nil
            }
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        do {
            _ = try await push.send()
            XCTFail("Should have thrown error")
        } catch {
            guard let parseError = error as? ParseError else {
                XCTFail("Should have casted")
                return
            }
            XCTAssertTrue(parseError.message.contains("unsuccessful"))
        }
    }

    @MainActor
    func testSendErrorTimeAndIntervalSet() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")

        let headers = ["X-Parse-Push-Status-Id": objectId]
        let results = BooleanResponse(result: true)
        MockURLProtocol.mockRequests { _ in
            do {
                let encoded = try ParseCoding.jsonEncoder().encode(results)
                return MockURLResponse(data: encoded, statusCode: 200, headerFields: headers)
            } catch {
                return nil
            }
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        var push = ParsePush(payload: applePayload, expirationDate: Date())
        push.expirationInterval = 7
        do {
            _ = try await push.send()
            XCTFail("Should have thrown error")
        } catch {
            guard let parseError = error as? ParseError else {
                XCTFail("Should have casted")
                return
            }
            XCTAssertTrue(parseError.message.contains("expirationTime"))
        }
    }

    @MainActor
    func testSendErrorQueryAndChannelsSet() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")

        let headers = ["X-Parse-Push-Status-Id": objectId]
        let results = BooleanResponse(result: true)
        MockURLProtocol.mockRequests { _ in
            do {
                let encoded = try ParseCoding.jsonEncoder().encode(results)
                return MockURLResponse(data: encoded, statusCode: 200, headerFields: headers)
            } catch {
                return nil
            }
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let installationQuery = Installation.query(isNotNull(key: "objectId"))
        var push = ParsePush(payload: applePayload, query: installationQuery)
        push.channels = ["hello"]
        do {
            _ = try await push.send()
            XCTFail("Should have thrown error")
        } catch {
            guard let parseError = error as? ParseError else {
                XCTFail("Should have casted")
                return
            }
            XCTAssertTrue(parseError.message.contains("query"))
        }
    }

    @MainActor
    func testSendErrorServerReturnedWrongType() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")

        let headers = ["X-Parse-Push-Status-Id": objectId]
        let results = HealthResponse(status: ParseServer.Status.error)
        MockURLProtocol.mockRequests { _ in
            do {
                let encoded = try ParseCoding.jsonEncoder().encode(results)
                return MockURLResponse(data: encoded, statusCode: 200, headerFields: headers)
            } catch {
                return nil
            }
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        do {
            _ = try await push.send()
            XCTFail("Should have thrown error")
        } catch {
            guard let parseError = error as? ParseError else {
                XCTFail("Should have casted")
                return
            }
            XCTAssertTrue(parseError.message.contains("Boolean"))
        }
    }

    @MainActor
    func testSendErrorServerMissingHeader() async throws {
        let appleAlert = ParsePushAppleAlert(body: "hello world")

        let results = BooleanResponse(result: true)
        let encoded = try ParseCoding.jsonEncoder().encode(results)
        MockURLProtocol.mockRequests { _ in
			MockURLResponse(data: encoded, statusCode: 200)
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        do {
            _ = try await push.send()
            XCTFail("Should have thrown error")
        } catch {
            guard let parseError = error as? ParseError else {
                XCTFail("Should have casted")
                return
            }
            XCTAssertTrue(parseError.message.contains("X-Parse-Push-Status-Id"))
        }
    }

    @MainActor
    func testSendErrorServerMissingHeaderBodyFalse() async throws {
        let appleAlert = ParsePushAppleAlert(body: "hello world")

        let results = BooleanResponse(result: false)
        let encoded = try ParseCoding.jsonEncoder().encode(results)
        MockURLProtocol.mockRequests { _ in
			MockURLResponse(data: encoded, statusCode: 200)
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        do {
            _ = try await push.send()
            XCTFail("Should have thrown error")
        } catch {
            guard let parseError = error as? ParseError else {
                XCTFail("Should have casted")
                return
            }
            XCTAssertTrue(parseError.message.contains("X-Parse-Push-Status-Id"))
        }
    }

    @MainActor
    func testFetch() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")
        var anyPayload = ParsePushPayloadAny()
        anyPayload.alert = appleAlert
        anyPayload.pushType = .alert
        var statusOnServer = ParsePushStatus<ParsePushPayloadAny>()
        statusOnServer.payload = anyPayload
        statusOnServer.objectId = objectId
        statusOnServer.createdAt = Date()
        statusOnServer.updatedAt = statusOnServer.createdAt

        let results = QueryResponse<ParsePushStatus<ParsePushPayloadAny>>(results: [statusOnServer], count: 1)
        let encoded = try ParseCoding.jsonEncoder().encode(results)
        MockURLProtocol.mockRequests { _ in
			MockURLResponse(data: encoded, statusCode: 200)
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        let found = try await push.fetchStatus(objectId)
        XCTAssert(found.hasSameObjectId(as: statusOnServer))
        XCTAssertEqual(found.payload, anyPayload.convertToApple())
    }

    @MainActor
    func testFetchBrokenServerResponse() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")
        var anyPayload = ParsePushPayloadAny()
        anyPayload.alert = appleAlert
        anyPayload.pushType = .alert
        let query = Installation.query("peace" == "out")
        var statusOnServer = try ParsePushStatusResponse()
            .setPayload(anyPayload)
            .setQueryWhere(query.where)
        statusOnServer.objectId = objectId
        statusOnServer.createdAt = Date()
        statusOnServer.updatedAt = statusOnServer.createdAt

        let results = QueryResponse<ParsePushStatusResponse>(results: [statusOnServer], count: 1)
        let encoded = try ParseCoding.jsonEncoder().encode(results)
        MockURLProtocol.mockRequests { _ in
			MockURLResponse(data: encoded, statusCode: 200)
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        let found = try await push.fetchStatus(objectId)
        XCTAssertEqual(found.objectId, objectId)
        XCTAssertEqual(found.payload, anyPayload.convertToApple())
        XCTAssertEqual(found.query, query.where)
    }

    @MainActor
    func testFetchApsPayload() async throws {
        let objectId = "yolo"
        var applePayload = ParsePushPayloadApple(body: "hello world")
            .setBadge(1)
        applePayload.pushType = .background
        applePayload.collapseId = "nope"
        applePayload.priority = 5
        let query = Installation.query("peace" == "out")
        // Parse Server stores the `data` that `ParsePush` sends, which wraps Apple payloads in `aps`.
        var statusOnServer = try ParsePushStatusResponse()
            .setPayload(ParsePushAppleNotification(payload: applePayload))
            .setQueryWhere(query.where)
        statusOnServer.objectId = objectId
        statusOnServer.createdAt = Date()
        statusOnServer.updatedAt = statusOnServer.createdAt

        let results = QueryResponse<ParsePushStatusResponse>(results: [statusOnServer], count: 1)
        let encoded = try ParseCoding.jsonEncoder().encode(results)
        MockURLProtocol.mockRequests { _ in
            MockURLResponse(data: encoded, statusCode: 200)
        }

        let push = ParsePush(payload: applePayload)
        let found = try await push.fetchStatus(objectId)
        XCTAssertEqual(found.objectId, objectId)
        XCTAssertEqual(found.payload, applePayload)
        XCTAssertEqual(found.query, query.where)
    }

    @MainActor
    func testFetchApsPayloadAsAny() async throws {
        let objectId = "yolo"
        var applePayload = ParsePushPayloadApple(body: "hello world")
        applePayload.pushType = .background
        var statusOnServer = ParsePushStatus<ParsePushAppleNotification<ParsePushPayloadApple>>()
        statusOnServer.payload = ParsePushAppleNotification(payload: applePayload)
        statusOnServer.objectId = objectId
        statusOnServer.createdAt = Date()
        statusOnServer.updatedAt = statusOnServer.createdAt

        let results = QueryResponse<ParsePushStatus<ParsePushAppleNotification<ParsePushPayloadApple>>>(
            results: [statusOnServer],
            count: 1
        )
        let encoded = try ParseCoding.jsonEncoder().encode(results)
        MockURLProtocol.mockRequests { _ in
            MockURLResponse(data: encoded, statusCode: 200)
        }

        let push = ParsePush(payload: ParsePushPayloadAny())
        let found = try await push.fetchStatus(objectId)
        XCTAssertEqual(found.objectId, objectId)
        let foundPayload = try XCTUnwrap(found.payload)
        XCTAssertEqual(foundPayload.alert, applePayload.alert)
        XCTAssertEqual(foundPayload.pushType, .background)
        XCTAssertEqual(foundPayload.convertToApple(), applePayload)
    }

    @MainActor
    func testFetchBrokenServerResponseWrongPayload() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")
        var anyPayload = ParsePushPayloadAny()
        anyPayload.alert = appleAlert
        let query = Installation.query("peace" == "out")
        var statusOnServer = try ParsePushStatusResponse()
            .setQueryWhere(query.where)
        statusOnServer.payload = "this is wrong"
        statusOnServer.objectId = objectId
        statusOnServer.createdAt = Date()
        statusOnServer.updatedAt = statusOnServer.createdAt

        let results = QueryResponse<ParsePushStatusResponse>(results: [statusOnServer], count: 1)
        let encoded = try ParseCoding.jsonEncoder().encode(results)
        MockURLProtocol.mockRequests { _ in
			MockURLResponse(data: encoded, statusCode: 200)
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        do {
            _ = try await push.fetchStatus(objectId)
        } catch {
            XCTAssertTrue(error.equalsTo(.otherCause))
        }
    }

    @MainActor
    func testFetchBrokenServerResponseWrongQuery() async throws {
        let objectId = "yolo"
        let appleAlert = ParsePushAppleAlert(body: "hello world")
        var anyPayload = ParsePushPayloadAny()
        anyPayload.alert = appleAlert
        var statusOnServer = try ParsePushStatusResponse()
            .setPayload(anyPayload)
        statusOnServer.query = "this is wrong"
        statusOnServer.objectId = objectId
        statusOnServer.createdAt = Date()
        statusOnServer.updatedAt = statusOnServer.createdAt

        let results = QueryResponse<ParsePushStatusResponse>(results: [statusOnServer], count: 1)
        let encoded = try ParseCoding.jsonEncoder().encode(results)
        MockURLProtocol.mockRequests { _ in
			MockURLResponse(data: encoded, statusCode: 200)
        }

        let applePayload = ParsePushPayloadApple(alert: appleAlert)
        let push = ParsePush(payload: applePayload)
        do {
            _ = try await push.fetchStatus(objectId)
        } catch {
            XCTAssertTrue(error.equalsTo(.otherCause))
        }
    }
}
#endif
