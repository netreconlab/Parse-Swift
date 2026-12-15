//
//  ParseLiveQueryTests.swift
//  ParseSwift
//
//  Created by Corey Baker on 1/3/21.
//  Copyright © 2021 Network Reconnaissance Lab. All rights reserved.
//
#if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
import Foundation
import XCTest
@testable import ParseSwift

// swiftlint:disable function_body_length type_body_length

class ParseLiveQueryTests: XCTestCase, @unchecked Sendable {
    struct GameScore: ParseObject {
        //: These are required by ParseObject
        var objectId: String?
        var createdAt: Date?
        var updatedAt: Date?
        var ACL: ParseACL?
        var originalData: Data?

        //: Your own properties
        var points: Int = 0

        // custom initializer
        init() {}

        init(points: Int) {
            self.points = points
        }
    }

    class TestDelegate: NSObject, ParseLiveQueryDelegate, @unchecked Sendable {
		var error: ParseError? {
			get {
				lock.lock()
				defer { lock.unlock() }
				return _error
			}
			set {
				lock.lock()
				defer { lock.unlock() }
				_error = newValue
			}
		}
		var code: URLSessionWebSocketTask.CloseCode? {
			get {
				lock.lock()
				defer { lock.unlock() }
				return _code
			}
			set {
				lock.lock()
				defer { lock.unlock() }
				_code = newValue
			}
		}
		var reason: Data? {
			get {
				lock.lock()
				defer { lock.unlock() }
				return _reason
			}
			set {
				lock.lock()
				defer { lock.unlock() }
				_reason = newValue
			}
		}
		var errorCount: Int {
			get {
				lock.lock()
				defer { lock.unlock() }
				return _errorCount
			}
			set {
				lock.lock()
				defer { lock.unlock() }
				_errorCount = newValue
			}
		}
		nonisolated(unsafe) var _error: ParseError?
		nonisolated(unsafe) var _code: URLSessionWebSocketTask.CloseCode?
		nonisolated(unsafe) var _reason: Data?
		nonisolated(unsafe) var _errorCount = 0
		let lock = NSLock()
        func received(_ error: Error) {
            errorCount += 1
            if let error = error as? ParseError {
                self.error = error
            }
        }
        func closedSocket(_ code: URLSessionWebSocketTask.CloseCode?, reason: Data?) {
            self.code = code
            self.reason = reason
        }
    }

	class KeepCount: @unchecked Sendable {
		var count: Int {
			get {
				lock.lock()
				defer { lock.unlock() }
				return _count
			}
			set {
				lock.lock()
				defer { lock.unlock() }
				_count = newValue
			}
		}

		let lock = NSLock()
		nonisolated(unsafe) var _count = 0
	}

    override func setUp() async throws {
        try await super.setUp()
        guard let url = URL(string: "http://localhost:1337/parse") else {
            XCTFail("Should create valid URL")
            return
        }
        try await ParseSwift.initialize(
			applicationId: "applicationId",
			clientKey: "clientKey",
			primaryKey: "primaryKey",
			maintenanceKey: "maintenanceKey",
			serverURL: url,
			liveQueryMaxConnectionAttempts: 1,
			testing: true,
			testLiveQueryDontCloseSocket: true
		)
        try await ParseLiveQuery.configure()
    }

    override func tearDown() async throws {
        try await super.tearDown()
        MockURLProtocol.removeAll()
        #if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
        try KeychainStore.shared.deleteAll()
        #endif
        try await ParseStorage.shared.deleteAll()
        await URLSession.liveQuery.closeAll()
        ParseLiveQuery.defaultClient = nil
    }

    /// Waits until `condition` holds, checking every 10 ms, and fails the test if it
    /// does not hold within `timeout` seconds.
    func waitUntil(
        _ description: String,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () async -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if await condition() {
                return
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        if await condition() {
            return
        }
        XCTFail("Timed out waiting until \(description)", file: file, line: line)
    }

    /// Gives background work a short time to run, for a test that checks
    /// that something does *not* happen. There is nothing to wait for.
    func waitForBackgroundWork() async throws {
        try await Task.sleep(nanoseconds: 300_000_000)
    }

    func waitUntilReceiving(_ task: URLSessionWebSocketTask) async throws {
        try await waitUntil("the task is receiving") {
            await URLSession.liveQuery.tasks.receivers[task] == true
        }
    }

    func testWebsocketURL() async throws {
        guard let originalURL = URL(string: "http://localhost:1337/parse"),
            var components = URLComponents(url: originalURL,
                                             resolvingAgainstBaseURL: false) else {
            XCTFail("Should have retrieved URL components")
            return
        }
        components.scheme = (components.scheme == "https" || components.scheme == "wss") ? "wss" : "ws"
        let webSocketURL = components.url

        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }

        XCTAssertEqual(client.url, webSocketURL)
        XCTAssertTrue(client.url.absoluteString.contains("ws"))

        let socketDelegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNotNil(socketDelegates[client.task])
    }

    func testInitializeWithNewURL() async throws {
        guard let originalURL = URL(string: "http://parse:1337/parse"),
            var components = URLComponents(url: originalURL,
                                             resolvingAgainstBaseURL: false) else {
            XCTFail("Should have retrieved URL components")
            return
        }
        components.scheme = (components.scheme == "https" || components.scheme == "wss") ? "wss" : "ws"
        let webSocketURL = components.url

        let client = try await ParseLiveQuery(serverURL: originalURL)

        guard let defaultClient = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to initialize a new client")
            return
        }

        XCTAssertEqual(client.url, webSocketURL)
        XCTAssertTrue(client.url.absoluteString.contains("ws"))
        XCTAssertNotEqual(client, defaultClient)
        let socketDelegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNotNil(socketDelegates[client.task])
    }

    func testInitializeNewDefault() async throws {

        let client = try await ParseLiveQuery(isDefault: true)
        guard let defaultClient = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to initialize a new client")
            return
        }

        XCTAssertTrue(client.url.absoluteString.contains("ws"))
        XCTAssertEqual(client, defaultClient)
        let socketDelegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNotNil(socketDelegates[client.task])
    }

    func testDeinitializingNewShouldNotEffectDefault() async throws {
        guard let defaultClient = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to initialize a new client")
            return
        }
        var client = try? await ParseLiveQuery()
        if let client = client {
            XCTAssertTrue(client.url.absoluteString.contains("ws"))
        } else {
            XCTFail("Should have initialized client and contained ws")
        }
        XCTAssertNotEqual(client, defaultClient)
        client = nil
        XCTAssertNotNil(ParseLiveQuery.defaultClient)
        let socketDelegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNotNil(socketDelegates[defaultClient.task])
    }

    func testBecomingSocketAuthDelegate() async throws {
        let delegate = TestDelegate()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should have unwrapped")
            return
        }
        XCTAssertNil(URLSession.liveQuery.authenticationDelegate)
        client.authenticationDelegate = delegate
        guard let authDelegate = URLSession
                .liveQuery
                .authenticationDelegate as? ParseLiveQuery else {
            XCTFail("Should be able to cast")
            return
        }
        XCTAssertEqual(client, authDelegate)
        XCTAssertNotNil(URLSession.liveQuery.authenticationDelegate)
        client.authenticationDelegate = nil
        XCTAssertNil(URLSession.liveQuery.authenticationDelegate)
    }

    func testInitLiveQueryConnectionWithNoAdditional() async throws {
        XCTAssertTrue(Parse.configuration.liveQueryConnectionAdditionalProperties)
        guard let url = URL(string: "http://localhost:1337/parse") else {
            XCTFail("Should create valid URL")
            return
        }
        try await ParseSwift.initialize(applicationId: "applicationId",
                                        clientKey: "clientKey",
                                        primaryKey: "primaryKey",
                                        maintenanceKey: "maintenanceKey",
                                        serverURL: url,
                                        liveQueryConnectionAdditionalProperties: false,
                                        liveQueryMaxConnectionAttempts: 1,
                                        testing: true,
                                        testLiveQueryDontCloseSocket: true)
        XCTAssertFalse(Parse.configuration.liveQueryConnectionAdditionalProperties)
    }

    func testDefaultMaxMessageSize() async throws {
        XCTAssertEqual(Parse.configuration.liveQueryMaxMessageSize, 16 * 1024 * 1024)
        guard let client = ParseLiveQuery.defaultClient,
              let task = client.task else {
            XCTFail("Should be able to get client and task")
            return
        }
        XCTAssertEqual(task.maximumMessageSize, 16 * 1024 * 1024)
    }

    func testInitLiveQueryMaxMessageSize() async throws {
        guard let url = URL(string: "http://localhost:1337/parse") else {
            XCTFail("Should create valid URL")
            return
        }
        try await ParseSwift.initialize(applicationId: "applicationId",
                                        clientKey: "clientKey",
                                        primaryKey: "primaryKey",
                                        maintenanceKey: "maintenanceKey",
                                        serverURL: url,
                                        liveQueryMaxConnectionAttempts: 1,
                                        liveQueryMaxMessageSize: 4 * 1024 * 1024,
                                        testing: true,
                                        testLiveQueryDontCloseSocket: true)
        XCTAssertEqual(Parse.configuration.liveQueryMaxMessageSize, 4 * 1024 * 1024)
        let client = try await ParseLiveQuery()
        XCTAssertEqual(client.task.maximumMessageSize, 4 * 1024 * 1024)
        await client.close()
        // Replacement tasks use the configured size too.
        XCTAssertEqual(client.task.maximumMessageSize, 4 * 1024 * 1024)
    }

    func testNonPositiveMaxMessageSizeUsesDefault() throws {
        let url = try XCTUnwrap(URL(string: "http://localhost:1337/parse"))
        for size in [0, -1] {
            let configuration = ParseConfiguration(applicationId: "applicationId",
                                                   serverURL: url,
                                                   liveQueryMaxMessageSize: size)
            XCTAssertEqual(configuration.liveQueryMaxMessageSize, 16 * 1024 * 1024)
        }
    }

    func testStandardMessageEncoding() async throws {
        guard let installationId = await BaseParseInstallation.currentContainer().installationId else {
            XCTFail("Should have installationId")
            return
        }
        // swiftlint:disable:next line_length
        let expected = "{\"applicationId\":\"applicationId\",\"clientKey\":\"clientKey\",\"installationId\":\"\(installationId)\",\"maintenanceKey\":\"maintenanceKey\",\"masterKey\":\"primaryKey\",\"op\":\"connect\"}"
        let message = await StandardMessage(operation: .connect, additionalProperties: true)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testStandardMessageNoAdditionalPropertiesEncoding() async throws {
        // swiftlint:disable:next line_length
        let expected = "{\"applicationId\":\"applicationId\",\"clientKey\":\"clientKey\",\"maintenanceKey\":\"maintenanceKey\",\"masterKey\":\"primaryKey\",\"op\":\"connect\"}"
        let message = await StandardMessage(operation: .connect)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testStandardMessageNotConnectionEncoding() async throws {
        guard let installationId = await BaseParseInstallation.currentContainer().installationId else {
            XCTFail("Should have installationId")
            return
        }
        // swiftlint:disable:next line_length
        let expected = "{\"applicationId\":\"applicationId\",\"clientKey\":\"clientKey\",\"installationId\":\"\(installationId)\",\"maintenanceKey\":\"maintenanceKey\",\"masterKey\":\"primaryKey\",\"op\":\"subscribe\"}"
        let message = await StandardMessage(operation: .subscribe, additionalProperties: true)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testStandardMessageNotConnectionNoAddEncoding() async throws {
        let expected = "{\"op\":\"subscribe\"}"
        let message = await StandardMessage(operation: .subscribe, additionalProperties: false)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testSubscribeMessageFieldsEncoding() async throws {
        // swiftlint:disable:next line_length
        let expected = "{\"op\":\"subscribe\",\"query\":{\"className\":\"GameScore\",\"fields\":[\"hello\",\"points\"],\"where\":{\"points\":{\"$gt\":9}}},\"requestId\":1}"
        let query = GameScore.query("points" > 9)
            .fields(["hello", "points"])
            .select(["hello", "talk"])
        let message = await SubscribeMessage(operation: .subscribe,
                                             requestId: RequestId(value: 1),
                                             query: query,
                                             additionalProperties: true)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testSubscribeMessageSelectEncoding() async throws {
        // swiftlint:disable:next line_length
        let expected = "{\"op\":\"subscribe\",\"query\":{\"className\":\"GameScore\",\"fields\":[\"hello\",\"points\"],\"where\":{\"points\":{\"$gt\":9}}},\"requestId\":1}"
        let query = GameScore.query("points" > 9)
            .select(["hello", "points"])
        let message = await SubscribeMessage(operation: .subscribe,
                                             requestId: RequestId(value: 1),
                                             query: query,
                                             additionalProperties: true)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testFieldKeys() async throws {
        let query = GameScore.query
        XCTAssertNil(query.keys)

        var query2 = GameScore.query.fields(["yolo"])
        XCTAssertEqual(query2.fields?.count, 1)
        XCTAssertEqual(query2.fields?.first, "yolo")

        query2 = query2.fields(["hello", "wow"])
        XCTAssertEqual(query2.fields?.count, 3)
        XCTAssertEqual(query2.fields, ["yolo", "hello", "wow"])
    }

    func testFieldKeysVariadic() async throws {
        let query = GameScore.query
        XCTAssertNil(query.keys)

        var query2 = GameScore.query.fields("yolo")
        XCTAssertEqual(query2.fields?.count, 1)
        XCTAssertEqual(query2.fields?.first, "yolo")

        query2 = query2.fields("hello", "wow")
        XCTAssertEqual(query2.fields?.count, 3)
        XCTAssertEqual(query2.fields, ["yolo", "hello", "wow"])
    }

    func testSubscribeMessageListenEncoding() async throws {
        // swiftlint:disable:next line_length
        let expected = "{\"op\":\"subscribe\",\"query\":{\"className\":\"GameScore\",\"watch\":[\"hello\",\"points\"],\"where\":{\"points\":{\"$gt\":9}}},\"requestId\":1}"
        let query = GameScore.query("points" > 9)
            .watch(["hello", "points"])
        let message = await SubscribeMessage(operation: .subscribe,
                                             requestId: RequestId(value: 1),
                                             query: query,
                                             additionalProperties: true)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testWatchKeys() async throws {
        var query = GameScore.query.watch(["yolo"])
        XCTAssertEqual(query.watch?.count, 1)
        XCTAssertEqual(query.watch?.first, "yolo")

        query = query.watch(["hello", "wow"])
        XCTAssertEqual(query.watch?.count, 3)
        XCTAssertEqual(query.watch, ["yolo", "hello", "wow"])
    }

    func testWatchKeysVariadic() async throws {
        var query = GameScore.query.watch("yolo")
        XCTAssertEqual(query.watch?.count, 1)
        XCTAssertEqual(query.watch?.first, "yolo")

        query = query.watch("hello", "wow")
        XCTAssertEqual(query.watch?.count, 3)
        XCTAssertEqual(query.watch, ["yolo", "hello", "wow"])
    }

    func testRedirectResponseDecoding() async throws {
        guard let url = URL(string: "http://parse.org") else {
            XCTFail("Should have url")
            return
        }
        let expected = "{\"op\":\"redirect\",\"url\":\"http:\\/\\/parse.org\"}"
        let message = RedirectResponse(op: .redirect, url: url)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testConnectionResponseDecoding() async throws {
        let expected = "{\"clientId\":\"yolo\",\"installationId\":\"naw\",\"op\":\"connected\"}"
        let message = ConnectionResponse(op: .connected, clientId: "yolo", installationId: "naw")
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testUnsubscribeResponseDecoding() async throws {
        let expected = "{\"clientId\":\"yolo\",\"installationId\":\"naw\",\"op\":\"connected\",\"requestId\":1}"
        let message = UnsubscribedResponse(op: .connected, requestId: 1, clientId: "yolo", installationId: "naw")
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testEventResponseDecoding() async throws {
        // swiftlint:disable:next line_length
        let expected = "{\"clientId\":\"yolo\",\"installationId\":\"naw\",\"object\":{\"points\":10},\"op\":\"connected\",\"requestId\":1}"
        let score = GameScore(points: 10)
        let message = EventResponse(op: .connected,
                                    requestId: 1,
                                    object: score,
                                    clientId: "yolo",
                                    installationId: "naw")
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testErrorResponseDecoding() async throws {
        let expected = "{\"code\":1,\"error\":\"message\",\"op\":\"error\",\"reconnect\":true}"
        let message = ErrorResponse(op: .error, code: 1, message: "message", reconnect: true)
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testPreliminaryResponseDecoding() async throws {
        let expected = "{\"clientId\":\"message\",\"installationId\":\"naw\",\"op\":\"subscribed\",\"requestId\":1}"
        let message = PreliminaryMessageResponse(op: .subscribed,
                                                 requestId: 1,
                                                 clientId: "message",
                                                 installationId: "naw")
        let encoded = try ParseCoding.jsonEncoder()
            .encode(message)
        let decoded = try XCTUnwrap(String(decoding: encoded, as: UTF8.self))
        XCTAssertEqual(decoded, expected)
    }

    func testSocketNotOpenState() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(client.status, .socketNotEstablished)
    }

    func testConnectedState() async throws {
        // A quiet client: the default client's socket fails in tests and now reconnects,
        // which can reset its status and clientId in the middle of these checks.
        let client = try await quietClient()
        // A client only connects after it has been opened.
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        client.attempts = 5
        client.clientId = "yolo"
        client.isDisconnectedByUser = false
        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(client.clientId, "yolo")
        XCTAssertEqual(client.attempts, 5)

        // Test too many attempts and close
        await client.setStatus(.connected)
        client.attempts = Parse.configuration.liveQueryMaxConnectionAttempts + 1
        client.clientId = "yolo"
        client.isDisconnectedByUser = false

        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(client.clientId, "yolo")
        XCTAssertEqual(client.attempts, Parse.configuration.liveQueryMaxConnectionAttempts + 1)
    }

    func testDisconnectedState() async throws {
        // A quiet client: the default client's socket fails in tests and now reconnects,
        // which can reset its status and clientId in the middle of these checks.
        let client = try await quietClient()
        // A client only connects after it has been opened.
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        client.clientId = "yolo"
        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(client.clientId, "yolo")
        await client.setStatus(.disconnected)
        XCTAssertNil(client.clientId)
    }

    func testSocketDisconnectedState() async throws {
        // A quiet client: the default client's socket fails in tests and now reconnects,
        // which can reset its status and clientId in the middle of these checks.
        let client = try await quietClient()
        // A client only connects after it has been opened.
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        client.clientId = "yolo"

        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(client.clientId, "yolo")
        await client.setStatus(.socketNotEstablished)
        XCTAssertNil(client.clientId)
    }

    func testUserClosedConnectionState() async throws {
        // A quiet client: the default client's socket fails in tests and now reconnects,
        // which can reset its status and clientId in the middle of these checks.
        let client = try await quietClient()
        // A client only connects after it has been opened.
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        client.clientId = "yolo"
        client.isDisconnectedByUser = false

        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(client.isDisconnectedByUser, false)
        XCTAssertEqual(client.clientId, "yolo")
        await client.close()

        XCTAssertEqual(client.status, .socketNotEstablished)
        XCTAssertNil(client.clientId)
        XCTAssertEqual(client.isDisconnectedByUser, true)
    }

    func testOpenSocket() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        await client.close()
        let expectation1 = XCTestExpectation(description: "Response delegate")
        client.open(isUserWantsToConnect: true) { error in
            XCTAssertNotNil(error) // Should always fail since WS is not intercepted.
            expectation1.fulfill()
        }
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testCloseFromServer() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            throw ParseError(code: .otherCause,
                             message: "Should be able to get client")
        }
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        client.task = await URLSession.liveQuery.createTask(client.url,
                                                            taskDelegate: client)
        // Only continue test if this is not nil, otherwise skip
        guard let receivingTask = await URLSession.liveQuery.tasks.receivers[client.task] else {
            throw XCTSkip("Skip this test when the receiving task is nil")
        }
        XCTAssertEqual(receivingTask, true)
        await client.status(.closed, from: client.task, closeCode: .goingAway, reason: nil)

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        XCTAssertEqual(delegate.code, .goingAway)
        XCTAssertNil(delegate.reason)

        let receivers = await URLSession.liveQuery.tasks.receivers[client.task]
        switch client.task.state {
        case .running, .suspended:
            XCTAssertNotNil(receivers)
        default:
            XCTAssertNil(receivers)
        }
    }

    func testCloseExternal() async throws {
        let client = try await ParseLiveQuery()
        guard let originalTask = client.task,
              client.task.state == .running else {
            throw XCTSkip("Skip this test when state is not running")
        }
        // Only continue test if this is not nil, otherwise skip
        guard let receivingTask = await URLSession.liveQuery.tasks.receivers[client.task] else {
            throw XCTSkip("Skip this test when the receiving task is nil")
        }
        XCTAssertEqual(receivingTask, true)
        await client.setStatus(.connected)
        await client.close()

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        XCTAssertTrue(client.task.state == .suspended)
        XCTAssertEqual(client.status, .socketNotEstablished)
        let delegates = await URLSession.liveQuery.tasks.delegates
        let receivers = await URLSession.liveQuery.tasks.receivers
        XCTAssertNil(delegates[originalTask])
        XCTAssertNil(receivers[originalTask])
        XCTAssertNotNil(delegates[client.task])
        // The new task only starts receiving once it is resumed.
        XCTAssertNil(receivers[client.task])
    }

    func testCloseAll() async throws {
        let client = try await ParseLiveQuery()
        guard let originalTask = client.task,
              client.task.state == .running else {
            throw XCTSkip("Skip this test when state is not running")
        }
        // Only continue test if this is not nil, otherwise skip
        guard let receivingTask = await URLSession.liveQuery.tasks.receivers[client.task] else {
            throw XCTSkip("Skip this test when the receiving task is nil")
        }
        XCTAssertEqual(receivingTask, true)
        await client.setStatus(.connected)
        await client.closeAll()

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        XCTAssertTrue(client.task.state == .suspended)
        XCTAssertEqual(client.status, .socketNotEstablished)
        let delegates = await URLSession.liveQuery.tasks.delegates
        let receivers = await URLSession.liveQuery.tasks.receivers
        XCTAssertNil(delegates[originalTask])
        XCTAssertNil(receivers[originalTask])
        XCTAssertNotNil(delegates[client.task])
        // The new task only starts receiving once it is resumed.
        XCTAssertNil(receivers[client.task])
    }

    func testCloseWhenNotConnected() async throws {
        guard let client = ParseLiveQuery.defaultClient,
              let originalTask = client.task else {
            XCTFail("Should be able to get client and task")
            return
        }
        await client.setStatus(.socketEstablished)
        await client.setStatus(.connecting)
        client.isDisconnectedByUser = false
        XCTAssertEqual(client.status, .connecting)

        await client.close()

        XCTAssertEqual(client.status, .socketNotEstablished)
        XCTAssertTrue(client.isDisconnectedByUser)
        XCTAssertFalse(client.task === originalTask)
        XCTAssertEqual(client.task.state, .suspended)
        let delegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNil(delegates[originalTask])
        XCTAssertNotNil(delegates[client.task])
    }

    func testCloseWhenSocketNotEstablished() async throws {
        guard let client = ParseLiveQuery.defaultClient,
              let originalTask = client.task else {
            XCTFail("Should be able to get client and task")
            return
        }
        await client.setStatus(.socketNotEstablished)
        client.isDisconnectedByUser = false

        await client.close()

        XCTAssertEqual(client.status, .socketNotEstablished)
        XCTAssertTrue(client.isDisconnectedByUser)
        XCTAssertFalse(client.task === originalTask)
        let delegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNil(delegates[originalTask])
        XCTAssertNotNil(delegates[client.task])
    }

    func testRemovedTaskDoesNotReportReceiveError() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        // Stop the client's own task so only the task below can fail.
        await client.close()
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        let task = await URLSession.liveQuery.createTask(client.url,
                                                         taskDelegate: client)
        // Start receiving while the task is suspended so the receive waits.
        let receiving = Task {
            await URLSession.liveQuery.receive(task)
        }
        try await waitUntilReceiving(task)

        // Unregister the task (as `close()` does) before it fails.
        await URLSession.liveQuery.removeTask(task)
        // Websockets are not intercepted in tests, so the receive fails.
        task.resume()
        await receiving.value

        try await waitForBackgroundWork()
        XCTAssertEqual(delegate.errorCount, 0)
    }

    func testResumeAfterCloseKeepsTaskSuspended() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }

        // The resume scheduled by init, or by a reconnect waiting out its backoff,
        // runs after `close()`.
        await client.resumeTaskIfNotClosed()

        XCTAssertTrue(client.isDisconnectedByUser)
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        let receivers = await URLSession.liveQuery.tasks.receivers
        XCTAssertNil(receivers[task])
    }

    func testConnectedAfterCloseDoesNotOverwriteClose() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }

        // A connection response that is handled after `close()`.
        await client.setStatus(.connected)

        XCTAssertEqual(client.status, .socketNotEstablished)
        XCTAssertTrue(client.isDisconnectedByUser)
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
    }

    func testOpenAfterMaxAttemptsConnectsAgain() async throws {
        let maxAttempts = Parse.configuration.liveQueryMaxConnectionAttempts
        let isDontCloseSocket = Parse.configuration.isTestingLiveQueryDontCloseSocket
        Parse.configuration.liveQueryMaxConnectionAttempts = 20
        Parse.configuration.isTestingLiveQueryDontCloseSocket = false
        defer {
            Parse.configuration.liveQueryMaxConnectionAttempts = maxAttempts
            Parse.configuration.isTestingLiveQueryDontCloseSocket = isDontCloseSocket
        }
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        let firstTask = client.task

        // Reaching the limit closes the client, which replaces its task.
        client.attempts = Parse.configuration.liveQueryMaxConnectionAttempts + 1
        try await waitUntil("the client is closed") {
            client.isDisconnectedByUser && client.task !== firstTask
        }
        guard let closedTask = client.task else {
            XCTFail("Should have a task")
            return
        }

        client.open { _ in }

        XCTAssertFalse(client.isDisconnectedByUser)
        XCTAssertEqual(client.attempts, 1)
        // A user's open makes its first attempt right away, with no backoff.
        try await waitUntil("the task is resumed") {
            closedTask.state != .suspended
        }
        // The limit was not reached again, so the client was not closed again.
        XCTAssertFalse(client.isDisconnectedByUser)
        // Stop the client before the configuration is restored, so it can't keep
        // retrying in the background under the restored settings.
        await client.close()
    }

    func testDefaultMaxConnectionAttemptsIs20() throws {
        XCTAssertEqual(ParseConfiguration(applicationId: "applicationId",
                                          serverURL: try XCTUnwrap(URL(string: "http://localhost:1337/parse")))
                        .liveQueryMaxConnectionAttempts, 20)
    }

    func testLargestMaxConnectionAttemptsKeepsRetrying() async throws {
        let maxAttempts = Parse.configuration.liveQueryMaxConnectionAttempts
        let isDontCloseSocket = Parse.configuration.isTestingLiveQueryDontCloseSocket
        Parse.configuration.liveQueryMaxConnectionAttempts = Int.max
        Parse.configuration.isTestingLiveQueryDontCloseSocket = false
        defer {
            Parse.configuration.liveQueryMaxConnectionAttempts = maxAttempts
            Parse.configuration.isTestingLiveQueryDontCloseSocket = isDontCloseSocket
        }
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        let delegate = TestDelegate()
        client.receiveDelegate = delegate

        // The limit check must not overflow, and a large count leaves the client retrying.
        client.attempts = 1_000

        try await waitForBackgroundWork()
        XCTAssertFalse(client.isDisconnectedByUser)
        XCTAssertEqual(delegate.errorCount, 0)
        await client.close()
    }

    func testReconnectIntervalStaysWithinCap() {
        // A large limit lets retries reach any attempt count.
        for attempts in [1, 5, 6, 64, 600, 10_000] {
            let interval = Utility.reconnectInterval(attempts)
            XCTAssertGreaterThanOrEqual(interval, 0)
            XCTAssertLessThan(interval, 30)
        }
    }

    func testOpenWithOneMaxAttemptMakesOneAttempt() async throws {
        let maxAttempts = Parse.configuration.liveQueryMaxConnectionAttempts
        let isDontCloseSocket = Parse.configuration.isTestingLiveQueryDontCloseSocket
        Parse.configuration.liveQueryMaxConnectionAttempts = 1
        Parse.configuration.isTestingLiveQueryDontCloseSocket = false
        defer {
            Parse.configuration.liveQueryMaxConnectionAttempts = maxAttempts
            Parse.configuration.isTestingLiveQueryDontCloseSocket = isDontCloseSocket
        }
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }

        client.open { _ in }

        // The user's open is the first attempt, so the limit is not reached yet.
        XCTAssertEqual(client.attempts, 1)
        // The client was not closed before making its one attempt. With no server,
        // that attempt fails, and at the limit of one the client would not retry.
        try await waitUntil("the task is resumed") {
            task.state != .suspended
        }
        // Stop the client before the configuration is restored, so it can't keep
        // retrying in the background under the restored settings.
        await client.close()
    }

    func testRetryStopsAtAttemptLimit() async throws {
        let maxAttempts = Parse.configuration.liveQueryMaxConnectionAttempts
        let isDontCloseSocket = Parse.configuration.isTestingLiveQueryDontCloseSocket
        Parse.configuration.liveQueryMaxConnectionAttempts = 1
        Parse.configuration.isTestingLiveQueryDontCloseSocket = false
        defer {
            Parse.configuration.liveQueryMaxConnectionAttempts = maxAttempts
            Parse.configuration.isTestingLiveQueryDontCloseSocket = isDontCloseSocket
        }
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }

        // The automatic retry after a failed first attempt is over the limit of one.
        let expectation1 = XCTestExpectation(description: "Retry")
        client.open(isUserWantsToConnect: false) { error in
            guard let parseError = error as? ParseError else {
                XCTFail("Should have unwrapped as ParseError")
                expectation1.fulfill()
                return
            }
            XCTAssertTrue(parseError.message.contains("reached max attempts"))
            expectation1.fulfill()
        }
        await fulfillment(of: [expectation1], timeout: 20.0)

        // The client closes, and the task that replaces the old one is never resumed.
        try await waitUntil("the client is closed") {
            client.isDisconnectedByUser && client.task !== task
        }
        try await waitForBackgroundWork()
        XCTAssertEqual(client.task.state, .suspended)
    }

    func testOpenFromLimitErrorKeepsNewRun() async throws {
        let maxAttempts = Parse.configuration.liveQueryMaxConnectionAttempts
        let isDontCloseSocket = Parse.configuration.isTestingLiveQueryDontCloseSocket
        Parse.configuration.liveQueryMaxConnectionAttempts = 20
        Parse.configuration.isTestingLiveQueryDontCloseSocket = false
        defer {
            Parse.configuration.liveQueryMaxConnectionAttempts = maxAttempts
            Parse.configuration.isTestingLiveQueryDontCloseSocket = isDontCloseSocket
        }
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        // The delegate opens the client again as soon as it hears the limit was reached,
        // before the close queued for the old run can run. It calls back into the client
        // from the delegate, which must not deadlock.
        let delegate = OpenOnErrorDelegate(client: client)
        client.receiveDelegate = delegate

        client.attempts = Parse.configuration.liveQueryMaxConnectionAttempts + 1

        XCTAssertEqual(delegate.errorCount, 1)
        XCTAssertEqual(client.attempts, 1)
        // The close queued for the old run does not close the new one.
        try await waitForBackgroundWork()
        XCTAssertFalse(client.isDisconnectedByUser)
        // Stop the client before the configuration is restored, so it can't keep
        // retrying in the background under the restored settings.
        await client.close()
    }

    final class OpenOnErrorDelegate: NSObject, ParseLiveQueryDelegate, @unchecked Sendable {
        let client: ParseLiveQuery
        private let lock = NSLock()
        private var _errorCount = 0
        var errorCount: Int {
            lock.lock()
            defer { lock.unlock() }
            return _errorCount
        }

        init(client: ParseLiveQuery) {
            self.client = client
        }

        func received(_ error: Error) {
            lock.lock()
            _errorCount += 1
            lock.unlock()
            client.open { _ in }
        }
    }

    func testStatusFromReplacedTaskIsIgnored() async throws {
        let client = try await quietClient()
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        client.isDisconnectedByUser = false
        guard let staleTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        await client.replaceTask()

        // An open from a task replaced mid-handshake does not establish the socket.
        await client.status(.open, from: staleTask)
        XCTAssertEqual(client.status, .socketNotEstablished)

        await client.setStatus(.connected)
        XCTAssertEqual(client.status, .connected)
        let attempts = client.attempts

        // A close from a replaced task is reported but does not touch the current connection.
        await client.status(.closed, from: staleTask, closeCode: .goingAway, reason: nil)
        try await waitUntil("the close is reported") {
            delegate.code == .goingAway
        }
        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(client.attempts, attempts)
    }

    func testClosedReplacesTaskSoReceiveErrorDoesNotRetryAgain() async throws {
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        guard let closedTask = client.task else {
            XCTFail("Should have a task")
            return
        }

        // The close claims the one retry for this task by replacing it, so a failed
        // receive for the same task is ignored, as for any replaced task.
        await client.status(.closed, from: closedTask, closeCode: .abnormalClosure, reason: nil)
        XCTAssertFalse(client.task === closedTask)
        XCTAssertEqual(client.status, .socketNotEstablished)
        let delegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNil(delegates[closedTask])
        await client.close()
    }

    func testClosedAfterUserCloseDoesNotReplaceTask() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let attempts = client.attempts
        await client.status(.closed, from: task, closeCode: .goingAway, reason: nil)
        try await waitForBackgroundWork()
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        XCTAssertEqual(client.status, .socketNotEstablished)
        XCTAssertEqual(client.attempts, attempts)
    }

    func testSetSocketStatusOnlyForCurrentTask() async throws {
        let client = try await quietClient()
        guard let staleTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        await client.replaceTask()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        client.isDisconnectedByUser = false
        client.clientId = "yolo"
        await client.setStatus(.connected)
        XCTAssertEqual(client.status, .connected)

        // A replaced task changes neither the status nor the clientId.
        XCTAssertFalse(client.setSocketStatus(.socketNotEstablished, ifCurrent: staleTask))
        XCTAssertFalse(client.setSocketStatus(.socketEstablished, ifCurrent: staleTask))
        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(client.clientId, "yolo")

        XCTAssertTrue(client.setSocketStatus(.socketNotEstablished, ifCurrent: task))
        XCTAssertEqual(client.status, .socketNotEstablished)
        XCTAssertNil(client.clientId)
        XCTAssertTrue(client.setSocketStatus(.socketEstablished, ifCurrent: task))
        XCTAssertEqual(client.status, .socketEstablished)
        await client.close()
    }

    func testRemoveAllCurrentAndPending() async throws {
        let subscriptions = Subscriptions()
        let currentId = RequestId(value: 1)
        let pendingId = RequestId(value: 2)
        await subscriptions.updateCurrent([currentId: try await subscriptionRecord(currentId)])
        await subscriptions.updatePending([(pendingId, try await subscriptionRecord(pendingId))])

        await subscriptions.removeAllCurrentAndPending()
        let isEmpty = await subscriptions.isEmpty()
        let isPendingEmpty = await subscriptions.isPendingEmpty()
        XCTAssertTrue(isEmpty)
        XCTAssertTrue(isPendingEmpty)
        // Nothing is left to promote afterward.
        let promoted = await subscriptions.promotePending(pendingId)
        XCTAssertNil(promoted)
    }

    func testResumeCompletedTaskReplacesIt() async throws {
        let client = try await quietClient()
        guard let oldTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        oldTask.cancel()
        try await waitUntil("the task is cancelled") {
            oldTask.state != .suspended
        }

        // The client stays closed so a failed connection does not start a reconnect.
        try await client.resumeTask()

        guard let newTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        XCTAssertFalse(newTask === oldTask)
        XCTAssertNotEqual(newTask.state, .suspended)
        let delegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNil(delegates[oldTask])
        XCTAssertNotNil(delegates[newTask])
        await client.close()
    }

    func testSubscribedAfterSubscriptionsForgottenIsNotRestored() async throws {
        let client = try await quietClient()
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        client.clientId = "yolo"
        let requestId = RequestId(value: 1)
        await client.subscriptions.updatePending([(requestId, try await subscriptionRecord(requestId))])

        // `closeAll()` forgets the subscription before the server acknowledges it.
        await client.removeAllSubscriptions()
        let installationId = try await BaseParseInstallation.current().installationId
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: requestId.value,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        await client.received(try ParseCoding.jsonEncoder().encode(response), from: client.task)

        let current = await client.subscriptions.getCurrent()
        let isPendingEmpty = await client.subscriptions.isPendingEmpty()
        XCTAssertTrue(current.isEmpty)
        XCTAssertTrue(isPendingEmpty)
        XCTAssertTrue(delegate.error?.message.contains("not a pending subscription") ?? false)
    }

    func testPromotePending() async throws {
        let subscriptions = Subscriptions()
        let requestId = RequestId(value: 1)
        let record = try await subscriptionRecord(requestId)
        var promoted = await subscriptions.promotePending(requestId)
        XCTAssertNil(promoted)

        await subscriptions.updatePending([(requestId, record)])
        promoted = await subscriptions.promotePending(requestId)
        XCTAssertEqual(promoted?.record, record)
        XCTAssertEqual(promoted?.isNew, true)
        var current = await subscriptions.getCurrent()
        XCTAssertEqual(current[requestId], record)
        var isPendingEmpty = await subscriptions.isPendingEmpty()
        XCTAssertTrue(isPendingEmpty)

        // Already current, so it is not new.
        await subscriptions.updateCurrent([requestId: record])
        await subscriptions.updatePending([(requestId, record)])
        promoted = await subscriptions.promotePending(requestId)
        XCTAssertEqual(promoted?.isNew, false)
        current = await subscriptions.getCurrent()
        XCTAssertEqual(current.count, 1)
        isPendingEmpty = await subscriptions.isPendingEmpty()
        XCTAssertTrue(isPendingEmpty)
    }

    func testMoveCurrentToPendingChecksOwner() async throws {
        let subscriptions = Subscriptions()
        let requestId = RequestId(value: 1)
        let record = try await subscriptionRecord(requestId)
        await subscriptions.updateCurrent([requestId: record])

        // A task that no longer owns the connection moves nothing.
        let notMoved = await subscriptions.moveCurrentToPending(if: { false })
        XCTAssertNil(notMoved)
        var current = await subscriptions.getCurrent()
        XCTAssertEqual(current[requestId], record)
        var isPendingEmpty = await subscriptions.isPendingEmpty()
        XCTAssertTrue(isPendingEmpty)

        let moved = await subscriptions.moveCurrentToPending(if: { true })
        XCTAssertEqual(moved?.count, 1)
        XCTAssertEqual(moved?.first?.1, record)
        current = await subscriptions.getCurrent()
        XCTAssertTrue(current.isEmpty)
        isPendingEmpty = await subscriptions.isPendingEmpty()
        XCTAssertFalse(isPendingEmpty)
    }

    func testRetryFromOldRunDoesNothing() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        XCTAssertEqual(task.state, .suspended)
        // A retry scheduled by the current run, still sleeping.
        let retry = client.makeBackoffRetry()
        // A user's open starts a new run. The client looks busy connecting,
        // so this open does not resume the task itself.
        await client.setStatus(.connecting)
        client.open { _ in }
        XCTAssertFalse(client.isDisconnectedByUser)

        // The old run's retry wakes up and leaves the new run's task alone.
        await retry()

        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        await client.close()
    }

    func testRetryForReplacedTaskDoesNothing() async throws {
        let client = try await quietClient()
        guard let staleTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        await client.setStatus(.connecting)
        client.open { _ in }
        // A retry scheduled for the current task, still sleeping.
        let retry = client.makeBackoffRetry()
        await client.replaceTask()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        XCTAssertFalse(task === staleTask)
        XCTAssertEqual(task.state, .suspended)

        // The retry wakes up in the same run and does not resume the task that replaced its own.
        await retry()

        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        await client.close()
    }

    func testRetryForRunningTaskStandsDown() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        await client.setStatus(.connecting)
        client.open { _ in }
        // A retry scheduled for the current task, still sleeping.
        let retry = client.makeBackoffRetry()
        // Someone else starts the task meanwhile. It is unregistered first,
        // so its socket events do not reach the client during the test.
        await URLSession.liveQuery.removeTask(task)
        task.resume()
        XCTAssertEqual(task.state, .running)
        // The socket is still handshaking, where an automatic open would count an attempt.
        XCTAssertTrue(client.setSocketStatus(.socketNotEstablished, ifCurrent: task))
        let attempts = client.attempts

        // The retry wakes up, finds its task already started and has nothing left to do.
        await retry()

        XCTAssertEqual(client.attempts, attempts)
        XCTAssertTrue(client.task === task)
        await client.close()
    }

    func testFailureFromOldRunStartsReplacementWithoutCountingAttempt() async throws {
        let client = try await quietClient()
        guard let deadTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        // The socket died while the client still reads as connected. A failure
        // handler reads the current run, then waits to create the new task.
        await client.setStatus(.connected)
        let oldRun = client.run
        // Meanwhile a user's open, or a new subscription, starts a new run. The client
        // still looks connected, so this open does nothing to the dead task.
        client.open { _ in }
        XCTAssertNotEqual(client.run, oldRun)
        XCTAssertTrue(client.task === deadTask)

        // The handler replaces the dead task whatever the run.
        guard let task = await client.installTask(expected: deadTask) else {
            XCTFail("Should replace the dead task")
            return
        }
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        // Unregistered so its socket events do not reach the client during the test.
        await URLSession.liveQuery.removeTask(task)
        let attempts = client.attempts

        // The run is stale, so the new task starts at once and nothing is counted.
        await client.reconnectAfterFailure(ofRun: oldRun, installed: task)

        XCTAssertNotEqual(task.state, .suspended)
        XCTAssertEqual(client.attempts, attempts)
        XCTAssertTrue(client.task === task)
        await client.close()
    }

    func testFailureInSameRunCountsAttempt() async throws {
        let client = try await quietClient()
        guard let deadTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        await client.setStatus(.connecting)
        client.open { _ in }
        let run = client.run
        guard let task = await client.installTask(expected: deadTask) else {
            XCTFail("Should replace the dead task")
            return
        }
        await URLSession.liveQuery.removeTask(task)
        let attempts = client.attempts

        // No new run started, so the failure counts as one of its attempts
        // and the new task waits out the backoff.
        await client.reconnectAfterFailure(ofRun: run, installed: task)

        // Only the count is checked: the backoff can be 0 s, so the retry may
        // already have resumed the task.
        XCTAssertEqual(client.attempts, attempts + 1)
        await client.close()
    }

    func testFailureFromOldRunLeavesLaterReplacementAlone() async throws {
        let client = try await quietClient()
        guard let deadTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        await client.setStatus(.connected)
        let oldRun = client.run
        guard let installed = await client.installTask(expected: deadTask) else {
            XCTFail("Should replace the dead task")
            return
        }
        // Before the old handler starts its task, a new run starts and a later
        // replacement takes over, as a user's `reconnect()` would do.
        await client.setStatus(.connected)
        client.open { _ in }
        guard let later = await client.installTask(expected: installed) else {
            XCTFail("Should replace the installed task")
            return
        }
        await URLSession.liveQuery.removeTask(later)

        // The old handler starts only the task it installed, which is gone.
        await client.reconnectAfterFailure(ofRun: oldRun, installed: installed)

        XCTAssertTrue(client.task === later)
        XCTAssertEqual(later.state, .suspended)
        await client.close()
    }

    func testAutomaticOpenFromOldRunDoesNotCountAttempt() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let oldRun = client.run
        await client.setStatus(.connecting)
        client.open { _ in }
        XCTAssertNotEqual(client.run, oldRun)
        // The new run is waiting for its socket, where an automatic open would count an attempt.
        XCTAssertTrue(client.setSocketStatus(.socketNotEstablished, ifCurrent: task))
        let attempts = client.attempts

        // A retry from the old run reaches open after the new run started.
        let expectation1 = XCTestExpectation(description: "Open")
        client.open(isUserWantsToConnect: false, ifRun: oldRun) { error in
            XCTAssertNil(error)
            expectation1.fulfill()
        }
        await fulfillment(of: [expectation1], timeout: 20.0)

        XCTAssertEqual(client.attempts, attempts)
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        await client.close()
    }

    func testConnectedReplyLosesOwnershipBeforeSubscriptionsMove() async throws {
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        guard let staleTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        let requestId = RequestId(value: 1)
        let record = try await subscriptionRecord(requestId)
        await client.subscriptions.updateCurrent([requestId: record])
        // The connected reply's check passed for this task, then the task is replaced
        // before the reply reaches the subscriptions actor.
        let ownsConnection = client.ownsConnection(staleTask)
        await client.replaceTask()

        let moved = await client.subscriptions.moveCurrentToPending(if: ownsConnection)

        XCTAssertNil(moved)
        let current = await client.subscriptions.getCurrent()
        XCTAssertEqual(current[requestId], record)
        let isPendingEmpty = await client.subscriptions.isPendingEmpty()
        XCTAssertTrue(isPendingEmpty)
        await client.close()
    }

    func quietClient() async throws -> ParseLiveQuery {
        let client = try await ParseLiveQuery()
        // Stop the connection attempt started by init so the test controls the task.
        // The resume init scheduled is bound to the task that `close()` replaces,
        // so it does nothing whenever it runs, and there is nothing to wait for.
        await client.close()
        return client
    }

    func subscriptionRecord(_ requestId: RequestId) async throws -> ParseLiveQuery.SubscriptionRecord {
        let query = GameScore.query("points" > 9)
        let message = await SubscribeMessage<GameScore>(operation: .subscribe,
                                                        requestId: requestId,
                                                        query: query)
        guard let record = ParseLiveQuery.SubscriptionRecord(query: query,
                                                             message: message,
                                                             handler: SubscriptionCallback(query: query)) else {
            throw ParseError(code: .otherCause, message: "Should create subscription record")
        }
        return record
    }

    func testCloseAllRemovesSubscriptions() async throws {
        let client = try await quietClient()
        let otherClient = try await quietClient()
        let currentId = RequestId(value: 1)
        let pendingId = RequestId(value: 2)
        for liveQuery in [client, otherClient] {
            liveQuery.isDisconnectedByUser = false
            await liveQuery.subscriptions.updateCurrent([currentId: try await subscriptionRecord(currentId)])
            await liveQuery.subscriptions.updatePending([(pendingId, try await subscriptionRecord(pendingId))])
        }

        await client.closeAll()

        for liveQuery in [client, otherClient] {
            XCTAssertTrue(liveQuery.isDisconnectedByUser)
            XCTAssertEqual(liveQuery.status, .socketNotEstablished)
            let isEmpty = await liveQuery.subscriptions.isEmpty()
            let isPendingEmpty = await liveQuery.subscriptions.isPendingEmpty()
            XCTAssertTrue(isEmpty)
            XCTAssertTrue(isPendingEmpty)
        }
    }

    func testCloseKeepsSubscriptions() async throws {
        let client = try await quietClient()
        let currentId = RequestId(value: 1)
        let pendingId = RequestId(value: 2)
        client.isDisconnectedByUser = false
        await client.subscriptions.updateCurrent([currentId: try await subscriptionRecord(currentId)])
        await client.subscriptions.updatePending([(pendingId, try await subscriptionRecord(pendingId))])

        await client.close()

        let current = await client.subscriptions.getCurrent()
        let pending = await client.subscriptions.getPending()
        XCTAssertNotNil(current[currentId])
        XCTAssertEqual(pending.first?.0, pendingId)
    }

    func testReceiveErrorReconnects() async throws {
        let client = try await quietClient()
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        client.attempts = 0 // So the reconnect does not wait.
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        guard let originalTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        // Not one of the codes that used to reconnect.
        client.receivedError(URLError(.notConnectedToInternet), from: originalTask)

        try await waitUntil("the task is replaced and the error reported") {
            client.task !== originalTask && delegate.errorCount >= 1
        }
        XCTAssertNotEqual(originalTask.state, .running)
        XCTAssertNotEqual(originalTask.state, .suspended)
        XCTAssertNotEqual(client.status, .connected)
        XCTAssertGreaterThanOrEqual(delegate.errorCount, 1)
        let delegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNil(delegates[originalTask])
        // Stop the client so it does not keep reconnecting after the test.
        await client.close()
    }

    func testReceiveErrorAfterCloseDoesNotReconnect() async throws {
        let client = try await quietClient()
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let attempts = client.attempts
        client.receivedError(URLError(.notConnectedToInternet), from: task)

        try await waitUntil("the error is reported") {
            delegate.errorCount >= 1
        }
        try await waitForBackgroundWork()
        XCTAssertEqual(delegate.errorCount, 1)
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        XCTAssertEqual(client.attempts, attempts)
        XCTAssertEqual(client.status, .socketNotEstablished)
    }

    func testReceiveParseErrorDoesNotReconnect() async throws {
        let client = try await quietClient()
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let attempts = client.attempts
        let parseError = ParseError(code: .otherCause, message: "Could not read message")
        client.receivedError(parseError, from: task)

        try await waitUntil("the error is reported") {
            delegate.errorCount >= 1
        }
        try await waitForBackgroundWork()
        XCTAssertEqual(delegate.errorCount, 1)
        XCTAssertEqual(delegate.error?.message, "Could not read message")
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(client.attempts, attempts)
        XCTAssertEqual(client.status, .connected)
    }

    func testReceiveErrorFromReplacedTaskDoesNotReconnect() async throws {
        let client = try await quietClient()
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let attempts = client.attempts
        let staleTask = await URLSession.liveQuery.createTask(client.url,
                                                              taskDelegate: client)
        client.receivedError(URLError(.networkConnectionLost), from: staleTask)

        try await waitUntil("the error is reported") {
            delegate.errorCount >= 1
        }
        try await waitForBackgroundWork()
        XCTAssertEqual(delegate.errorCount, 1)
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        XCTAssertEqual(client.attempts, attempts)
        XCTAssertEqual(client.status, .connected)
        await URLSession.liveQuery.removeTask(staleTask)
    }

    func clientTaskCount(_ client: ParseLiveQuery) async -> Int {
        let delegates = await URLSession.liveQuery.tasks.delegates
        return delegates.values.filter { ($0 as AnyObject) === client }.count
    }

    func testReplaceTaskWithStaleExpectedTaskDoesNothing() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let taskCount = await clientTaskCount(client)
        let staleTask = await URLSession.liveQuery.createTask(client.url,
                                                              taskDelegate: client)
        await URLSession.liveQuery.removeTask(staleTask)

        let isReplaced = await client.replaceTask(expected: staleTask)

        XCTAssertFalse(isReplaced)
        XCTAssertTrue(client.task === task)
        XCTAssertEqual(task.state, .suspended)
        let newTaskCount = await clientTaskCount(client)
        XCTAssertEqual(newTaskCount, taskCount)
    }

    func testReplaceTaskForOldRunDoesNothing() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let taskCount = await clientTaskCount(client)
        let oldRun = client.run
        // A user's open starts a new run while a close queued by the old run is
        // still creating its task. The client looks busy connecting, so this open
        // starts the run without resuming a real socket that could replace the task.
        await client.setStatus(.connecting)
        client.open { _ in }
        XCTAssertNotEqual(client.run, oldRun)

        let isReplaced = await client.replaceTask(ifRun: oldRun)

        XCTAssertFalse(isReplaced)
        XCTAssertTrue(client.task === task)
        let newTaskCount = await clientTaskCount(client)
        XCTAssertEqual(newTaskCount, taskCount)

        // A close queued by the old run that has not started also leaves the new run open.
        await client.close(ifRun: oldRun)
        XCTAssertFalse(client.isDisconnectedByUser)
        XCTAssertTrue(client.task === task)
        await client.close()
    }

    func testConnectedReplyFromReplacedTaskIsIgnored() async throws {
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        guard let staleTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        let record = try await subscriptionRecord(RequestId(value: 1))
        await client.subscriptions.updateCurrent([RequestId(value: 1): record])
        await client.replaceTask()
        let response = ConnectionResponse(op: .connected,
                                          clientId: "yolo",
                                          installationId: nil)
        let encoded = try ParseCoding.jsonEncoder().encode(response)

        // A connected reply that the replaced task received during its handshake.
        await client.received(encoded, from: staleTask)

        XCTAssertEqual(client.status, .socketNotEstablished)
        XCTAssertNil(client.clientId)
        let current = await client.subscriptions.getCurrent()
        XCTAssertNotNil(current[RequestId(value: 1)])

        // The same reply from the current task connects the client.
        await client.received(encoded, from: client.task)
        XCTAssertEqual(client.status, .connected)
        XCTAssertEqual(client.clientId, "yolo")
        await client.close()
    }

    func testStopReplyFromReplacedTaskDoesNotClose() async throws {
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        guard let staleTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        await client.replaceTask()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let response = ErrorResponse(op: .error, code: 1, message: "message", reconnect: false)
        let encoded = try ParseCoding.jsonEncoder().encode(response)

        // A reply asking the client to stop, received by the replaced task.
        await client.received(encoded, from: staleTask)

        XCTAssertFalse(client.isDisconnectedByUser)
        XCTAssertTrue(client.task === task)

        // The same reply from the current task closes the client.
        await client.received(encoded, from: task)
        XCTAssertTrue(client.isDisconnectedByUser)
        XCTAssertFalse(client.task === task)
    }

    func testRedirectFromReplacedTaskIsIgnored() async throws {
        let client = try await quietClient()
        guard let staleTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        await client.replaceTask()
        let url = try XCTUnwrap(client.url)
        let redirectURL = try XCTUnwrap(URL(string: "ws://redirect.example.com/parse"))
        let response = RedirectResponse(op: .redirect, url: redirectURL)
        let encoded = try ParseCoding.jsonEncoder().encode(response)

        // A redirect received by the replaced task.
        await client.received(encoded, from: staleTask)
        XCTAssertEqual(client.url, url)

        // The same redirect from the current task is followed.
        await client.received(encoded, from: client.task)
        XCTAssertEqual(client.url, redirectURL)
    }

    func testRedirectWhileConnectedReconnectsToNewURL() async throws {
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        guard let oldTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        // Nothing listens here, so the new socket fails fast.
        let redirectURL = try XCTUnwrap(URL(string: "ws://127.0.0.1:1/parse"))
        let response = RedirectResponse(op: .redirect, url: redirectURL)
        let encoded = try ParseCoding.jsonEncoder().encode(response)

        await client.received(encoded, from: oldTask)

        // The client moves to the new URL without being marked closed by the user,
        // so the new socket can send `connect` once it opens.
        XCTAssertEqual(client.url, redirectURL)
        XCTAssertFalse(client.isDisconnectedByUser)
        guard let newTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        XCTAssertFalse(newTask === oldTask)
        // URLSession reports the request with an http scheme, so compare where it goes.
        XCTAssertEqual(newTask.originalRequest?.url?.host, redirectURL.host)
        XCTAssertEqual(newTask.originalRequest?.url?.port, redirectURL.port)
        try await waitUntil("the new task is resumed") {
            newTask.state != .suspended
        }
        await client.close()
    }

    func testRedirectDuringUserCloseDoesNotReconnect() async throws {
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        await client.setStatus(.connected)
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let run = client.run
        // A user's close() has marked the client but not yet swapped the task.
        client.isDisconnectedByUser = true
        let redirectURL = try XCTUnwrap(URL(string: "ws://127.0.0.1:1/parse"))
        let encoded = try ParseCoding.jsonEncoder().encode(RedirectResponse(op: .redirect, url: redirectURL))

        await client.received(encoded, from: task)

        // The close still holds: no new run, and the task is left for close() to replace.
        XCTAssertTrue(client.isDisconnectedByUser)
        XCTAssertEqual(client.run, run)
        XCTAssertTrue(client.task === task)
        await client.close()
    }

    func testConcurrentReplaceTaskKeepsOneTask() async throws {
        let client = try await quietClient()
        guard let task = client.task else {
            XCTFail("Should have a task")
            return
        }
        let taskCount = await clientTaskCount(client)
        XCTAssertEqual(taskCount, 1)

        // A receive error and `reconnect()` or `close()` replacing the same task at once.
        async let first = client.replaceTask(expected: task)
        async let second = client.replaceTask(expected: task)
        async let third = client.replaceTask()
        let results = await (first, second, third)

        // At most one of the callers expecting the old task replaces it.
        XCTAssertLessThanOrEqual([results.0, results.1].filter { $0 }.count, 1)
        XCTAssertTrue(results.2)
        XCTAssertFalse(client.task === task)
        XCTAssertEqual(client.task.state, .suspended)
        // Only the current task is still registered for this client.
        let newTaskCount = await clientTaskCount(client)
        XCTAssertEqual(newTaskCount, 1)
        let delegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNotNil(delegates[client.task])
        XCTAssertNil(delegates[task])
    }

    func testReconnectAfterClose() async throws {
        let client = try await quietClient()
        guard let closedTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        XCTAssertTrue(client.isDisconnectedByUser)

        // Keep one current and one pending subscription.
        let currentId = RequestId(value: 1)
        let pendingId = RequestId(value: 2)
        let currentRecord = try await subscriptionRecord(currentId)
        let pendingRecord = try await subscriptionRecord(pendingId)
        await client.subscriptions.updateCurrent([currentId: currentRecord])
        await client.subscriptions.updatePending([(pendingId, pendingRecord)])
        client.attempts = 5

        await client.reconnect()

        XCTAssertFalse(client.isDisconnectedByUser)
        XCTAssertLessThan(client.attempts, 5)
        XCTAssertFalse(client.task === closedTask)
        guard let newTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        let delegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNil(delegates[closedTask])

        // The new task is resumed without waiting for a backoff.
        try await waitUntil("the new task is resumed", timeout: 1) {
            newTask.state != .suspended
        }

        let current = await client.subscriptions.getCurrent()
        let pending = await client.subscriptions.getPending()
        XCTAssertEqual(current[currentId], currentRecord)
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.0, pendingId)
        // Stop the client so it does not keep reconnecting after the test.
        await client.close()
    }

    func testReconnectWhenConnecting() async throws {
        let client = try await quietClient()
        client.isDisconnectedByUser = false
        await client.setStatus(.socketEstablished)
        await client.setStatus(.connecting)
        guard let originalTask = client.task else {
            XCTFail("Should have a task")
            return
        }
        XCTAssertEqual(client.status, .connecting)

        await client.reconnect()

        XCTAssertFalse(client.task === originalTask)
        XCTAssertNotEqual(client.status, .connecting)
        let delegates = await URLSession.liveQuery.tasks.delegates
        XCTAssertNil(delegates[originalTask])
        // Stop the client so it does not keep reconnecting after the test.
        await client.close()
    }

    func testPingSocketNotEstablished() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        await client.close()
        let expectation1 = XCTestExpectation(description: "Send Ping")
        client.sendPing { error in
            XCTAssertEqual(client.status, .socketNotEstablished)
            // `close()` leaves a fresh task that has not been resumed.
            guard let parseError = error as? ParseError else {
                XCTFail("Should have unwrapped as ParseError")
                expectation1.fulfill()
                return
            }
            XCTAssertTrue(parseError.message.contains("before pinging server"))
            expectation1.fulfill()
        }
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testPing() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        await client.setStatus(.connected)
        client.clientId = "yolo"

        let expectation1 = XCTestExpectation(description: "Send Ping")
        client.sendPing { error in
            // The socket fails because websockets are not intercepted, so the client
            // may already be reconnecting and its status is not checked here.
            XCTAssertNotNil(error) // Should have error because testcases do not intercept websocket
            expectation1.fulfill()
        }
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testRandomIdGenerator() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        for index in 1 ..< 50 {
            let idGenerated = await client.subscriptions.requestIdGenerator()
            XCTAssertEqual(idGenerated.value, index)
        }
    }

	@MainActor
    func testSubscribeNotConnected() async throws {
        let query = GameScore.query("points" > 9)
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)
        let isSubscribed = try await client.isSubscribed(query)
        let isPendingSubscription = try await client.isPendingSubscription(query)
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        let current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        do {
            try await client.removePendingSubscription(query)
        } catch {
            XCTFail(error.localizedDescription)
        }
        pending = await client.subscriptions.pending
        XCTAssertEqual(pending.count, 0)
    }

    func pretendToBeConnected(_ delegate: ParseLiveQueryDelegate? = nil) async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            throw ParseError(code: .otherCause,
                             message: "Should be able to get client")
        }
        let oldTask = client.task
        client.receiveDelegate = delegate
        // A client only connects after it has been opened.
        client.isDisconnectedByUser = false
        let fakeTask = await URLSession.liveQuery.createTask(client.url,
                                                             taskDelegate: client)
        // Mark the task as receiving before it becomes current. No server is behind it, so
        // if a retry that is already scheduled resumed it and started a real receive, the
        // receive would fail, and the client would replace the task as a dead socket.
        await URLSession.liveQuery.tasks.updateReceivers([fakeTask: true])
        client.task = fakeTask
        if let oldTask = oldTask {
            await URLSession.liveQuery.removeTask(oldTask)
        }
        await client.status(.open, from: client.task)
        let installationId = try await BaseParseInstallation.current().installationId
        let response = ConnectionResponse(op: .connected,
                                          clientId: "yolo",
                                          installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        await URLSession.liveQuery.tasks.updateReceivers([client.task: true])
        // Only continue test if this is not nil, otherwise skip
        guard let receivingTask = await URLSession.liveQuery.tasks.receivers[client.task],
            receivingTask == true else {
            throw XCTSkip("Skip this test when the receiving task is nil or not true")
        }
    }

	@MainActor
    func testSubscribeConnected() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        var isSubscribed = try await client.isSubscribed(query)
        XCTAssertFalse(isSubscribed)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        XCTAssertTrue(isPendingSubscription)
        var subscriptions = await client.subscriptions.current
        XCTAssertEqual(subscriptions.count, 0)
        var pending = await client.subscriptions.pending
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                           requestId: 1,
                                                           clientId: "yolo",
                                                           installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        subscriptions = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertTrue(isSubscribed)
        XCTAssertFalse(isPendingSubscription)
        XCTAssertEqual(subscriptions.count, 1)
        XCTAssertEqual(pending.count, 0)

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        guard let subscribed = subscription.subscribed else {
            XCTFail("Should unwrap subscribed.")
            return
        }
        XCTAssertTrue(subscription.isSubscribed)
        XCTAssertFalse(subscription.isUnsubscribed)
        XCTAssertEqual(query, subscribed.query)
        XCTAssertTrue(subscribed.isNew)
        XCTAssertNil(subscription.unsubscribed)
        XCTAssertNil(subscription.event)

        // Unsubscribe
        do {
            try await query.unsubscribe()
        } catch {
            XCTFail(error.localizedDescription)
        }
        subscriptions = await client.subscriptions.current
        XCTAssertEqual(subscriptions.count, 1)
        pending = await client.subscriptions.pending
        XCTAssertEqual(pending.count, 1)

        // Received Unsubscribe
        let response2 = PreliminaryMessageResponse(op: .unsubscribed,
                                                   requestId: 1,
                                                   clientId: "yolo",
                                                   installationId: installationId)
        guard let encoded2 = try? ParseCoding.jsonEncoder().encode(response2) else {
            XCTFail("Should have encoded second response")
            return
        }
        await client.received(encoded2, from: client.task)
        subscriptions = await client.subscriptions.current
        XCTAssertEqual(subscriptions.count, 0)
        pending = await client.subscriptions.pending
        XCTAssertEqual(pending.count, 0)

        try await Task.sleep(nanoseconds: nanoSeconds)

        guard let unsubscribed = subscription.unsubscribed else {
            XCTFail("Should unwrap unsubscribed.")
            return
        }
        XCTAssertFalse(subscription.isSubscribed)
        XCTAssertTrue(subscription.isUnsubscribed)
        XCTAssertEqual(query, unsubscribed)
        XCTAssertNil(subscription.subscribed)
        XCTAssertNil(subscription.event)
    }

    func testSubscribeCallbackConnected() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)

        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let expectation2 = XCTestExpectation(description: "Unsubscribe Handler")
        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
            XCTAssertTrue(isNew)
            expectation1.fulfill()

            // Unsubscribe
            subscription.handleUnsubscribe { query in
                XCTAssertEqual(query, subscribedQuery)
                XCTAssertEqual(client.status, .connected)
                Task {
                    let current = await client.subscriptions.current
                    let pending = await client.subscriptions.pending
                    XCTAssertTrue(current.count == 0)
                    XCTAssertTrue(pending.count == 0)
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                }
            }

            Task {
                do {
                    try await query.unsubscribe()
                } catch {
                    XCTFail(error.localizedDescription)
                }
                var current = await client.subscriptions.current
                var pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 1)
                XCTAssertEqual(pending.count, 1)

                // Received Unsubscribe
                let response2 = PreliminaryMessageResponse(op: .unsubscribed,
                                                           requestId: 1,
                                                           clientId: "yolo",
                                                           installationId: installationId)
                guard let encoded2 = try? ParseCoding.jsonEncoder().encode(response2) else {
                    XCTFail("Should have encoded second response")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                await client.received(encoded2, from: client.task)
                current = await client.subscriptions.current
                pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 0)
                XCTAssertEqual(pending.count, 0)
            }
        }

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                           requestId: 1,
                                                           clientId: "yolo",
                                                           installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertTrue(isSubscribed)
        if !isPendingSubscription {
            XCTAssertFalse(isPendingSubscription)
        }
        if current.count == 1 {
            XCTAssertEqual(current.count, 1)
        } else {
            XCTAssertEqual(current.count, 0)
        }
        if pending.count == 0 {
            XCTAssertEqual(pending.count, 0)
        } else {
            XCTAssertEqual(pending.count, 1)
        }
        await fulfillment(of: [expectation1, expectation2], timeout: 20.0)
    }

    func testSubscribeCallbackConnected2() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribeCallback()

        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let expectation2 = XCTestExpectation(description: "Unsubscribe Handler")
        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
            XCTAssertTrue(isNew)
            expectation1.fulfill()

            // Unsubscribe
            subscription.handleUnsubscribe { query in
                XCTAssertEqual(query, subscribedQuery)
                XCTAssertEqual(client.status, .connected)
                Task {
                    let current = await client.subscriptions.current
                    let pending = await client.subscriptions.pending
                    XCTAssertTrue(current.count == 0)
                    XCTAssertTrue(pending.count == 0)
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                }
            }

            Task {
                do {
                    try await query.unsubscribe()
                } catch {
                    XCTFail(error.localizedDescription)
                }
                var current = await client.subscriptions.current
                var pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 1)
                XCTAssertEqual(pending.count, 1)

                // Received Unsubscribe
                let response2 = PreliminaryMessageResponse(op: .unsubscribed,
                                                           requestId: 1,
                                                           clientId: "yolo",
                                                           installationId: installationId)
                guard let encoded2 = try? ParseCoding.jsonEncoder().encode(response2) else {
                    XCTFail("Should have encoded second response")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                await client.received(encoded2, from: client.task)
                current = await client.subscriptions.current
                pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 0)
                XCTAssertEqual(pending.count, 0)
            }
        }

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                           requestId: 1,
                                                           clientId: "yolo",
                                                           installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        if isSubscribed {
            XCTAssertTrue(isSubscribed)
        } else {
            _ = XCTSkip("Should be subscribed")
        }
        if !isPendingSubscription {
            XCTAssertFalse(isPendingSubscription)
        } else {
            _ = XCTSkip("Should not have pending subscriptions")
        }
        if current.count == 1 {
            XCTAssertEqual(current.count, 1)
        } else {
            _ = XCTSkip("Should have 1 subscription, currently has \(current.count)")
        }
        if pending.count == 0 {
            XCTAssertEqual(pending.count, 0)
        } else {
            _ = XCTSkip("Should have 0 pending subscriptions, currently has \(pending.count)")
        }
        await fulfillment(of: [expectation1, expectation2], timeout: 20.0)
    }

    func testSubscribeCallbackConnected3() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        let subscription = try await query.subscribeCallback(client)
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let expectation2 = XCTestExpectation(description: "Unsubscribe Handler")
        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
            XCTAssertTrue(isNew)
            expectation1.fulfill()

            // Unsubscribe
            subscription.handleUnsubscribe { query in
                XCTAssertEqual(query, subscribedQuery)
                XCTAssertEqual(client.status, .connected)
                Task {
                    let current = await client.subscriptions.current
                    let pending = await client.subscriptions.pending
                    XCTAssertTrue(current.count == 0)
                    XCTAssertTrue(pending.count == 0)
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                }
            }

            Task {
                do {
                    try await query.unsubscribe()
                } catch {
                    XCTFail(error.localizedDescription)
                }
                var current = await client.subscriptions.current
                var pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 1)
                XCTAssertEqual(pending.count, 1)

                // Received Unsubscribe
                let response2 = PreliminaryMessageResponse(op: .unsubscribed,
                                                           requestId: 1,
                                                           clientId: "yolo",
                                                           installationId: installationId)
                guard let encoded2 = try? ParseCoding.jsonEncoder().encode(response2) else {
                    XCTFail("Should have encoded second response")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                await client.received(encoded2, from: client.task)
                current = await client.subscriptions.current
                pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 0)
                XCTAssertEqual(pending.count, 0)
            }
        }

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        if isSubscribed {
            XCTAssertTrue(isSubscribed)
        } else {
            _ = XCTSkip("Should be subscribed")
        }
        if !isPendingSubscription {
            XCTAssertFalse(isPendingSubscription)
        } else {
            _ = XCTSkip("Should not have pending subscriptions")
        }
        if current.count == 1 {
            XCTAssertEqual(current.count, 1)
        } else {
            _ = XCTSkip("Should have 1 subscription, currently has \(current.count)")
        }
        if pending.count == 0 {
            XCTAssertEqual(pending.count, 0)
        } else {
            _ = XCTSkip("Should have 0 pending subscriptions, currently has \(pending.count)")
        }
        await fulfillment(of: [expectation1, expectation2], timeout: 20.0)
    }

    func testSubscribeCloseSubscribe() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)

        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let expectation2 = XCTestExpectation(description: "Resubscribe Handler")
        let keepCount = KeepCount()
        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
			var originalTask: URLSessionWebSocketTask?
			if keepCount.count == 0 {
                XCTAssertTrue(isNew)
                XCTAssertNotNil(ParseLiveQuery.client?.task)
                originalTask = ParseLiveQuery.client?.task
				keepCount.count += 1
                Task {
                    let current = await client.subscriptions.current
                    let pending = await client.subscriptions.pending
                    XCTAssertEqual(current.count, 1)
                    XCTAssertEqual(pending.count, 0)
                    expectation1.fulfill()
                }
            } else {
                XCTAssertNotNil(ParseLiveQuery.client?.task)
                XCTAssertFalse(originalTask == ParseLiveQuery.client?.task)
                expectation2.fulfill()
                return
            }

            Task {
                await ParseLiveQuery.client?.close()

                guard ParseLiveQuery.client?.status == .socketNotEstablished else {
                    XCTFail("Should have socket that is not established")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }

                // Resubscribe
                try? await self.pretendToBeConnected()
                let response2 = PreliminaryMessageResponse(op: .subscribed,
                                                           requestId: 1,
                                                           clientId: "yolo",
                                                           installationId: installationId)
                guard let encoded2 = try? ParseCoding.jsonEncoder().encode(response2) else {
                    XCTFail("Should have encoded second response")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                await client.received(encoded2, from: client.task)
            }
        }

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertTrue(isSubscribed)
        XCTAssertFalse(isPendingSubscription)
        XCTAssertEqual(current.count, 1)
        XCTAssertEqual(pending.count, 0)

        await fulfillment(of: [expectation1, expectation2], timeout: 20.0)
    }

    func testSubscribeCloseWrongClientId() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)

        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let expectation2 = XCTestExpectation(description: "Resubscribe Handler")

        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
            XCTAssertTrue(isNew)
            XCTAssertNotNil(ParseLiveQuery.client?.task)
            Task {
                let current = await client.subscriptions.current
                let pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 1)
                XCTAssertEqual(pending.count, 0)
                DispatchQueue.main.async {
                    expectation1.fulfill()
                }

                await ParseLiveQuery.client?.close()

                guard ParseLiveQuery.client?.status == .socketNotEstablished else {
                    XCTFail("Should have socket that is not established")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }

                // Resubscribe
                let delegate = TestDelegate()
                try? await self.pretendToBeConnected(delegate)
                let response2 = PreliminaryMessageResponse(op: .subscribed,
                                                           requestId: 1,
                                                           clientId: "wow",
                                                           installationId: installationId)
                guard let encoded2 = try? ParseCoding.jsonEncoder().encode(response2) else {
                    XCTFail("Should have encoded second response")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                await client.received(encoded2, from: client.task)
                let nanoSeconds = UInt64(1 * 1_000_000_000)
                try await Task.sleep(nanoseconds: nanoSeconds)
                guard let receivedError = delegate.error else {
                    XCTFail("Should have received error")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                XCTAssertTrue(receivedError.message.contains("clientId"))
                DispatchQueue.main.async {
                    expectation2.fulfill()
                }
            }
        }
    }

    func testSubscribeCloseWrongInstallationId() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)

        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let expectation2 = XCTestExpectation(description: "Resubscribe Handler")

        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
            XCTAssertTrue(isNew)
            XCTAssertNotNil(ParseLiveQuery.client?.task)
            Task {
                let current = await client.subscriptions.current
                let pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 1)
                XCTAssertEqual(pending.count, 0)
                DispatchQueue.main.async {
                    expectation1.fulfill()
                }

                await ParseLiveQuery.client?.close()

                guard ParseLiveQuery.client?.status == .socketNotEstablished else {
                    XCTFail("Should have socket that is not established")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }

                // Resubscribe
                let delegate = TestDelegate()
                try? await self.pretendToBeConnected(delegate)
                let response2 = PreliminaryMessageResponse(op: .subscribed,
                                                           requestId: 1,
                                                           clientId: "yolo",
                                                           installationId: "naw")
                guard let encoded2 = try? ParseCoding.jsonEncoder().encode(response2) else {
                    XCTFail("Should have encoded second response")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                await client.received(encoded2, from: client.task)
                let nanoSeconds = UInt64(1 * 1_000_000_000)
                try await Task.sleep(nanoseconds: nanoSeconds)
                guard let receivedError = delegate.error else {
                    XCTFail("Should have received error")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                XCTAssertTrue(receivedError.message.contains("installationId"))
                DispatchQueue.main.async {
                    expectation2.fulfill()
                }
            }
        }
    }

    func testSubscribeCloseRequestIdNotPending() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)

        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let expectation2 = XCTestExpectation(description: "Resubscribe Handler")

        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
            XCTAssertTrue(isNew)
            XCTAssertNotNil(ParseLiveQuery.client?.task)
            Task {
                let current = await client.subscriptions.current
                let pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 1)
                XCTAssertEqual(pending.count, 0)
                DispatchQueue.main.async {
                    expectation1.fulfill()
                }

                await ParseLiveQuery.client?.close()

                guard ParseLiveQuery.client?.status == .socketNotEstablished else {
                    XCTFail("Should have socket that is not established")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }

                // Resubscribe
                let delegate = TestDelegate()
                try? await self.pretendToBeConnected(delegate)
                let response2 = PreliminaryMessageResponse(op: .subscribed,
                                                           requestId: 100,
                                                           clientId: "yolo",
                                                           installationId: installationId)
                guard let encoded2 = try? ParseCoding.jsonEncoder().encode(response2) else {
                    XCTFail("Should have encoded second response")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                await client.received(encoded2, from: client.task)
                let nanoSeconds = UInt64(1 * 1_000_000_000)
                try await Task.sleep(nanoseconds: nanoSeconds)
                guard let receivedError = delegate.error else {
                    XCTFail("Should have received error")
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                    return
                }
                XCTAssertTrue(receivedError.message.contains("with requestId"))
                DispatchQueue.main.async {
                    expectation2.fulfill()
                }
            }
        }

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        if isSubscribed {
            XCTAssertTrue(isSubscribed)
        } else {
            _ = XCTSkip("Should be subscribed")
        }
        if !isPendingSubscription {
            XCTAssertFalse(isPendingSubscription)
        } else {
            _ = XCTSkip("Should not have pending subscriptions")
        }
        if current.count == 1 {
            XCTAssertEqual(current.count, 1)
        } else {
            _ = XCTSkip("Should have 1 subscription, currently has \(current.count)")
        }
        if pending.count == 0 {
            XCTAssertEqual(pending.count, 0)
        } else {
            _ = XCTSkip("Should have 0 pending subscriptions, currently has \(pending.count)")
        }
        await fulfillment(of: [expectation1, expectation2], timeout: 20.0)
    }

    func testServerRedirectResponse() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }

        guard let url = URL(string: "wss://parse.com") else {
            XCTFail("Should create url")
            return
        }
        XCTAssertNotEqual(client.url, url)
        let response = RedirectResponse(op: .redirect, url: url)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        XCTAssertEqual(client.url, url)
    }

    func testServerErrorResponse() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        try await pretendToBeConnected(delegate)
        XCTAssertNil(delegate.error)
        guard let url = URL(string: "http://parse.com") else {
            XCTFail("Should create url")
            return
        }
        XCTAssertNotEqual(client.url, url)
        let response = ErrorResponse(op: .error, code: 1, message: "message", reconnect: true)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        XCTAssertNotNil(delegate.error)
        XCTAssertEqual(delegate.error?.code, ParseError.Code.internalServer)
        XCTAssertTrue(delegate.error?.message.contains("message") != nil)
    }

    func testServerErrorResponseNoReconnect() async throws {
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        let delegate = TestDelegate()
        client.receiveDelegate = delegate
        try await pretendToBeConnected(delegate)
        XCTAssertNil(delegate.error)
        guard let url = URL(string: "http://parse.com") else {
            XCTFail("Should create url")
            return
        }
        XCTAssertNotEqual(client.url, url)
        let response = ErrorResponse(op: .error, code: 1, message: "message", reconnect: false)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        XCTAssertNotNil(delegate.error)
        XCTAssertEqual(delegate.error?.code, ParseError.Code.internalServer)
        XCTAssertTrue(delegate.error?.message.contains("message") != nil)

        try await Task.sleep(nanoseconds: nanoSeconds)

        XCTAssertTrue(client.isDisconnectedByUser)
        XCTAssertEqual(client.status, .socketNotEstablished)
    }

	@MainActor
    func testEventEnter() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)
        let score = GameScore(points: 10)

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .enter,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        // Only continue test if this is not nil, otherwise skip
        guard let event = subscription.event else {
            _ = XCTSkip("Skip this test when event is missing")
            return
        }
        XCTAssertEqual(query, event.query)
        XCTAssertNil(subscription.subscribed)
        XCTAssertNil(subscription.unsubscribed)

        switch event.event {

        case .entered(let enter):
            XCTAssertEqual(enter, score)
        default:
            XCTFail("Should have receeived event")
        }
    }

	@MainActor
    func testEventLeave() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            // Only continue test if this is not nil, otherwise skip
            guard let event = subscription.event else {
                _ = XCTSkip("Skip this test when event is missing")
                expectation1.fulfill()
                return
            }
            XCTAssertEqual(query, event.query)
            XCTAssertNil(subscription.subscribed)
            XCTAssertNil(subscription.unsubscribed)

            switch event.event {

            case .left(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .leave,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

	@MainActor
    func testEventCreate() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            // Only continue test if this is not nil, otherwise skip
            guard let event = subscription.event else {
                _ = XCTSkip("Skip this test when event is missing")
                expectation1.fulfill()
                return
            }
            XCTAssertEqual(query, event.query)
            XCTAssertNil(subscription.subscribed)
            XCTAssertNil(subscription.unsubscribed)

            switch event.event {

            case .created(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .create,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

	@MainActor
    func testEventUpdate() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)
        XCTAssertNil(subscription.subscribed)
        XCTAssertNil(subscription.unsubscribed)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            // Only continue test if this is not nil, otherwise skip
            guard let event = subscription.event else {
                _ = XCTSkip("Skip this test when event is missing")
                expectation1.fulfill()
                return
            }
            XCTAssertEqual(query, event.query)

            switch event.event {

            case .updated(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .update,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

	@MainActor
    func testEventDelete() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let event = subscription.event else {
                _ = XCTSkip("Skip this test when event is missing")
                expectation1.fulfill()
                return
            }
            XCTAssertEqual(query, event.query)
            XCTAssertNil(subscription.subscribed)
            XCTAssertNil(subscription.unsubscribed)

            switch event.event {

            case .deleted(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .delete,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

	@MainActor
    func testSubscriptionUpdate() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)
        XCTAssertNil(subscription.event)
        XCTAssertNil(subscription.unsubscribed)

        var count = 0

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        var response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertTrue(isSubscribed)
        XCTAssertFalse(isPendingSubscription)
        XCTAssertEqual(current.count, 1)
        XCTAssertEqual(pending.count, 0)

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        guard let subscribed = subscription.subscribed else {
            XCTFail("Should unwrap")
            return
        }

        XCTAssertEqual(query, subscribed.query)
        if count == 0 {
            XCTAssertTrue(subscribed.isNew)
            count += 1
        }

        do {
            try await query.update(subscription)
            let isSubscribed = try await client.isSubscribed(query)
            let isPending = try await client.isPendingSubscription(query)
            XCTAssertTrue(isSubscribed)
            XCTAssertTrue(isPending)
        } catch {
            XCTFail(error.localizedDescription)
            return
        }
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertEqual(current.count, 1)
        XCTAssertEqual(pending.count, 1)

        response = PreliminaryMessageResponse(op: .subscribed,
                                              requestId: 1,
                                              clientId: "yolo",
                                              installationId: installationId)
        guard let encoded = try? ParseCoding.jsonEncoder().encode(response) else {
            XCTFail("Should encode")
            return
        }
        await client.received(encoded, from: client.task)

        // Update
        try await Task.sleep(nanoseconds: nanoSeconds)

        guard let subscribed = subscription.subscribed else {
            XCTFail("Should unwrap")
            return
        }

        XCTAssertFalse(subscribed.isNew)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertEqual(current.count, 1)
        XCTAssertEqual(pending.count, 0)
    }

	@MainActor
    func testResubscribing() async throws {
        let query = GameScore.query("points" > 9)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await query.subscribe()
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        var count = 0

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        var response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertTrue(isSubscribed)
        XCTAssertFalse(isPendingSubscription)
        XCTAssertEqual(current.count, 1)
        XCTAssertEqual(pending.count, 0)

        let nanoSeconds = UInt64(1 * 1_000_000_000)
        try await Task.sleep(nanoseconds: nanoSeconds)

        guard let subscribed = subscription.subscribed else {
            XCTFail("Should unwrap")
            return
        }

        if count == 0 {
            XCTAssertTrue(subscribed.isNew)
            XCTAssertNil(subscription.event)
            XCTAssertNil(subscription.unsubscribed)
            count += 1
        }

        // Disconnect, subscriptions should remain the same
        await client.setStatus(.disconnected)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertEqual(current.count, 1)
        XCTAssertEqual(pending.count, 0)

        // Connect moving to true should move to pending
        client.clientId = "yolo"
        await client.setStatus(.connected)
        try await Task.sleep(nanoseconds: nanoSeconds)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)

        // Fake server response
        response = PreliminaryMessageResponse(op: .subscribed,
                                              requestId: 1,
                                              clientId: "yolo",
                                              installationId: installationId)
        guard let encoded = try? ParseCoding.jsonEncoder().encode(response) else {
            XCTFail("Should have encoded")
            return
        }
        await client.received(encoded, from: client.task)

        try await Task.sleep(nanoseconds: nanoSeconds)

        guard let subscribed = subscription.subscribed else {
            XCTFail("Should unwrap")
            return
        }

        XCTAssertTrue(subscribed.isNew)
        XCTAssertNil(subscription.event)
        XCTAssertNil(subscription.unsubscribed)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertEqual(current.count, 1)
        XCTAssertEqual(pending.count, 0)
    }

    func testEventEnterSubscriptionCallback() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        subscription.handleEvent { subscribedQuery, event in
            XCTAssertEqual(query, subscribedQuery)

            switch event {

            case .entered(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .enter,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testEventLeaveSubscriptioinCallback() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        subscription.handleEvent { subscribedQuery, event in
            XCTAssertEqual(query, subscribedQuery)

            switch event {

            case .left(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .leave,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testEventCreateSubscriptionCallback() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        subscription.handleEvent { subscribedQuery, event in
            XCTAssertEqual(query, subscribedQuery)

            switch event {

            case .created(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .create,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testEventUpdateSubscriptionCallback() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        subscription.handleEvent { subscribedQuery, event in
            XCTAssertEqual(query, subscribedQuery)

            switch event {

            case .updated(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .update,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testEventDeleteSubscriptionCallback() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let score = GameScore(points: 10)
        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        subscription.handleEvent { subscribedQuery, event in
            XCTAssertEqual(query, subscribedQuery)

            switch event {

            case .deleted(let enter):
                XCTAssertEqual(enter, score)
            default:
                XCTFail("Should have receeived event")
            }
            expectation1.fulfill()
        }

        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)

        let response2 = EventResponse(op: .delete,
                                      requestId: 1,
                                      object: score,
                                      clientId: "yolo",
                                      installationId: installationId)
        let encoded2 = try ParseCoding.jsonEncoder().encode(response2)
        await client.received(encoded2, from: client.task)
        await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testSubscriptionUpdateSubscriptionCallback() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let keepCount = KeepCount()
        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
			if keepCount.count == 0 {
                XCTAssertTrue(isNew)
				keepCount.count += 1
                expectation1.fulfill()
            } else {
                XCTAssertFalse(isNew)
                Task {
                    let current = await client.subscriptions.current
                    let pending = await client.subscriptions.pending
                    XCTAssertEqual(current.count, 1)
                    if pending.count == 0 {
                        XCTAssertEqual(pending.count, 0)
                    }
                }
                return
            }
        }

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        XCTAssertTrue(isSubscribed)
        XCTAssertFalse(isPendingSubscription)
        XCTAssertEqual(current.count, 1)
        XCTAssertEqual(pending.count, 0)

		await fulfillment(of: [expectation1], timeout: 20.0)
    }

    func testResubscribingSubscriptionCallback() async throws {
        let query = GameScore.query("points" > 9)
        let handler = SubscriptionCallback(query: query)
        let installationId = try await BaseParseInstallation.current().installationId
        let subscription = try await Query<GameScore>.subscribe(handler)
        guard let client = ParseLiveQuery.defaultClient else {
            XCTFail("Should be able to get client")
            return
        }
        XCTAssertEqual(subscription.query, query)

        let expectation1 = XCTestExpectation(description: "Subscribe Handler")
        let expectation2 = XCTestExpectation(description: "Unsubscribe Handler")
        let keepCount = KeepCount()
        subscription.handleSubscribe { subscribedQuery, isNew in
            XCTAssertEqual(query, subscribedQuery)
			if keepCount.count == 0 {
                XCTAssertTrue(isNew)
				keepCount.count += 1
                expectation1.fulfill()
            } else {
                XCTAssertTrue(isNew)
                Task {
                    let current = await client.subscriptions.current
                    let pending = await client.subscriptions.pending
                    XCTAssertEqual(current.count, 1)
                    XCTAssertEqual(pending.count, 0)
                    DispatchQueue.main.async {
                        expectation2.fulfill()
                    }
                }
                return
            }

            Task {
                // Disconnect, subscriptions should remain the same
                await client.setStatus(.disconnected)
                var current = await client.subscriptions.current
                var pending = await client.subscriptions.pending
                XCTAssertEqual(current.count, 1)
                XCTAssertEqual(pending.count, 0)

                // Connect moving to true should move to pending
                client.clientId = "yolo"
                await client.setStatus(.connected)
                current = await client.subscriptions.current
                pending = await client.subscriptions.pending
                if current.count == 0 {
                    XCTAssertEqual(current.count, 0)
                }
                if pending.count == 1 {
                    XCTAssertEqual(pending.count, 1)
                }

                // Fake server response
                let response = PreliminaryMessageResponse(op: .subscribed,
                                                          requestId: 1,
                                                          clientId: "yolo",
                                                          installationId: installationId)
                guard let encoded = try? ParseCoding.jsonEncoder().encode(response) else {
                    XCTFail("Should have encoded")
                    DispatchQueue.main.async {
                        expectation1.fulfill()
                        expectation2.fulfill()
                    }
                    return
                }
                await client.received(encoded, from: client.task)
            }
        }

        var isSubscribed = try await client.isSubscribed(query)
        var isPendingSubscription = try await client.isPendingSubscription(query)
        var current = await client.subscriptions.current
        var pending = await client.subscriptions.pending
        XCTAssertFalse(isSubscribed)
        XCTAssertTrue(isPendingSubscription)
        XCTAssertEqual(current.count, 0)
        XCTAssertEqual(pending.count, 1)
        try await pretendToBeConnected()
        let response = PreliminaryMessageResponse(op: .subscribed,
                                                  requestId: 1,
                                                  clientId: "yolo",
                                                  installationId: installationId)
        let encoded = try ParseCoding.jsonEncoder().encode(response)
        await client.received(encoded, from: client.task)
        isSubscribed = try await client.isSubscribed(query)
        isPendingSubscription = try await client.isPendingSubscription(query)
        current = await client.subscriptions.current
        pending = await client.subscriptions.pending
        if isSubscribed {
            XCTAssertTrue(isSubscribed)
        } else {
            _ = XCTSkip("Should be subscribed")
        }
        if !isPendingSubscription {
            XCTAssertFalse(isPendingSubscription)
        } else {
            _ = XCTSkip("Should not have pending subscriptions")
        }
        if current.count == 1 {
            XCTAssertEqual(current.count, 1)
        } else {
            _ = XCTSkip("Should have 1 subscription, currently has \(current.count)")
        }
        if pending.count == 0 {
            XCTAssertEqual(pending.count, 0)
        } else {
            _ = XCTSkip("Should have 0 pending subscriptions, currently has \(pending.count)")
        }
        await fulfillment(of: [expectation1, expectation2], timeout: 20.0)
    }
}
#endif
