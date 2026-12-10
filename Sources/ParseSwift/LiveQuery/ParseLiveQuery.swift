//
//  ParseLiveQuery.swift
//  ParseSwift
//
//  Created by Corey Baker on 1/2/21.
//  Copyright © 2021 Network Reconnaissance Lab. All rights reserved.
//
#if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/**
 The `ParseLiveQuery` class enables two-way communication to a Parse Live Query
 Server.
 
 In most cases, you should not call this class directly as a LiveQuery can be indirectly
 created from `Query` using:
 ```swift
 // If "Message" is a "ParseObject"
 let myQuery = Message.query("from" == "parse")
 guard let subscription = try await myQuery.subscribe() else {
     "Error subscribing..."
     return
 }
 subscription.handleSubscribe { subscribedQuery, isNew in

     //Handle the subscription however you like.
     if isNew {
         print("Successfully subscribed to new query \(subscribedQuery)")
     } else {
         print("Successfully updated subscription to new query \(subscribedQuery)")
     }
 }
 ```
 The above creates a `ParseLiveQuery` using either the `liveQueryServerURL` (if it has been set)
 or `serverURL` when using `ParseSwift.initialize`. All additional queries will be
 created in the same way. The times you will want to initialize a new `ParseLiveQuery` instance
 are:
 1. If you want to become a `ParseLiveQueryDelegate` to respond to authentification challenges
 and/or receive metrics and error messages for a `ParseLiveQuery`client.
 2. You have specific LiveQueries that need to subscribe to a server that have a different url than
 the default.
 3. You want to change the default url for all LiveQuery connections when the app is already
 running. Initializing new instances will create a new task/connection to the `ParseLiveQuery` server.
 When an instance is deinitialized it will automatically close it is connection gracefully.
 */
public class ParseLiveQuery: NSObject, @unchecked Sendable { // swiftlint:disable:this type_body_length

    /// Have all `ParseLiveQuery` authentication challenges delegated to you. There can only
    /// be one of these for all `ParseLiveQuery` connections. The default is to
    /// delegate to the `authentication` call block passed to `ParseSwift.initialize`
    /// or if there is not one, delegate to the OS. Conforms to `ParseLiveQueryDelegate`.
    public var authenticationDelegate: ParseLiveQueryDelegate? {
		get {
			authenticationLock.lock()
			defer { authenticationLock.unlock() }
			return _authenticationDelegate
		}
		set {
			authenticationLock.lock()
			defer { authenticationLock.unlock() }
			_authenticationDelegate = newValue
			if newValue != nil {
				URLSession.liveQuery.authenticationDelegate = self
			} else {
				if let delegate = URLSession.liveQuery.authenticationDelegate as? ParseLiveQuery {
					if delegate == self {
						URLSession.liveQuery.authenticationDelegate = nil
					}
				}
			}
		}
    }

    /// Have `ParseLiveQuery` connection metrics, errors, etc delegated to you. A delegate
    /// can be assigned to individual connections. Conforms to `ParseLiveQueryDelegate`.
	public var receiveDelegate: ParseLiveQueryDelegate? {
		get {
			receiveLock.lock()
			defer { receiveLock.unlock() }
			return _receiveDelegate
		}
		set {
			receiveLock.lock()
			defer { receiveLock.unlock() }
			_receiveDelegate = newValue
		}
	}

    /// The connection status of LiveQuery
    public enum ConnectionStatus: Comparable, Hashable, Sendable {
        /// The socket is not established.
        case socketNotEstablished
        /// The socket is established, but neither connecting or connected.
        case socketEstablished
        /// The socket is currently disconnected.
        case disconnected
        /// The socket is currently connecting.
        case connecting
        /// The socket is currently connected.
        case connected

        public static func < (lhs: Self, rhs: Self) -> Bool {
            lhs == .socketNotEstablished && rhs != .socketNotEstablished ||
            lhs == .socketEstablished && (rhs != .socketEstablished && rhs != .socketNotEstablished) ||
            // swiftlint:disable:next line_length
            lhs == .disconnected && (rhs != .disconnected && rhs != .socketEstablished && rhs != .socketNotEstablished) ||
            // swiftlint:disable:next line_length
            lhs == .connecting && (rhs != .connecting && rhs != .disconnected && rhs != .socketEstablished && rhs != .socketNotEstablished)
        }
    }

	/// The current status of the LiveQuery socket.
	public internal(set) var status: ConnectionStatus {
		get {
			statusLock.lock()
			defer { statusLock.unlock() }
			return _status
		}
		set {
			statusLock.lock()
			defer { statusLock.unlock() }
			_status = newValue
		}
	}
	/// Current LiveQuery client.
	public private(set) static var client: ParseLiveQuery? {
		get {
			clientLock.lock()
			defer { clientLock.unlock() }
			return _client
		}
		set {
			clientLock.lock()
			defer { clientLock.unlock() }
			_client = newValue
		}
	}

	private static var isConfiguring: Bool {
		get {
			configuringLock.lock()
			defer { configuringLock.unlock() }
			return _isConfiguring
		}
		set {
			configuringLock.lock()
			defer { configuringLock.unlock() }
			_isConfiguring = newValue
		}
	}

	private static let clientLock = NSLock()
	private static let configuringLock = NSLock()
	private let authenticationLock = NSLock()
	private let statusLock = NSLock()
	private let receiveLock = NSLock()
	private let taskLock = NSLock()
	private let otherLock = NSLock()

	nonisolated(unsafe) private static var _client: ParseLiveQuery?
	nonisolated(unsafe) private static var _isConfiguring: Bool = false
	private var _task: URLSessionWebSocketTask!
	private var _status: ConnectionStatus = .socketNotEstablished
	private var _isDisconnectedByUser: Bool = false
	private var _url: URL?
	private var _clientId: String?
	private var _attempts: Int = 1
	/// Counts runs of connection attempts. A user's `open()` or `reconnect()` starts a new run.
	private var _run: Int = 0
	private weak var _authenticationDelegate: ParseLiveQueryDelegate?
	private weak var _receiveDelegate: ParseLiveQueryDelegate?

    let notificationQueue: DispatchQueue
	let subscriptions = Subscriptions()
	var task: URLSessionWebSocketTask! {
		get {
			taskLock.lock()
			defer { taskLock.unlock() }
			return _task
		}
		set {
			taskLock.lock()
			defer { taskLock.unlock() }
			_task = newValue
		}
	}
	var isDisconnectedByUser: Bool {
		get {
			otherLock.lock()
			defer { otherLock.unlock() }
			return _isDisconnectedByUser
		}
		set {
			otherLock.lock()
			defer { otherLock.unlock() }
			_isDisconnectedByUser = newValue
		}
	}

    var url: URL! {
		get {
			otherLock.lock()
			defer { otherLock.unlock() }
			return _url
		}
		set {
			otherLock.lock()
			defer { otherLock.unlock() }
			_url = newValue
		}
	}
    var clientId: String! {
		get {
			otherLock.lock()
			defer { otherLock.unlock() }
			return _clientId
		}
		set {
			otherLock.lock()
			defer { otherLock.unlock() }
			_clientId = newValue
		}
	}
    var attempts: Int {
		get {
			otherLock.lock()
			defer { otherLock.unlock() }
			return _attempts
		}
        set {
			updateAttempts { _ in newValue }
        }
    }

	/// Updates the count of attempts. If it passes `liveQueryMaxConnectionAttempts`,
	/// reports the error and closes the client, unless a new run has started by then.
	/// The delegate is called after the lock is released, so it may call back into the client.
	/// - parameter expectedRun: If it is given and a new run of attempts has started since,
	/// nothing is changed. The run is checked in the same locked step as the update.
	/// - returns: **true** if the limit is reached, or `nil` if `expectedRun` is no longer current.
	@discardableResult
	private func updateAttempts(ifRun expectedRun: Int? = nil, _ update: (Int) -> Int) -> Bool? {
		otherLock.lock()
		if let expectedRun,
		   _run != expectedRun {
			otherLock.unlock()
			return nil
		}
		_attempts = update(_attempts)
		let maxAttempts = Parse.configuration.liveQueryMaxConnectionAttempts
		// `>` rather than `>= maxAttempts + 1`, which would overflow for `Int.max`.
		let isLimitReached = _attempts > maxAttempts &&
			!Parse.configuration.isTestingLiveQueryDontCloseSocket
		let run = _run
		otherLock.unlock()
		guard isLimitReached else {
			return false
		}
		let error = ParseError(code: .otherCause,
							   message: """
ParseLiveQuery Error: Reached max attempts of
\(Parse.configuration.liveQueryMaxConnectionAttempts).
Not attempting to open ParseLiveQuery socket anymore
""")
		self.receiveDelegate?.received(error)
		Task {
			await close(ifRun: run) // Quit trying to reconnect
		}
		return true
	}

	/// Starts a new run of attempts for a user's `open()` or `reconnect()`, so a close
	/// queued by an earlier run that reached the limit does not close this one.
	///
	/// The task lock is held too, so a new run starts either before a close checks the run
	/// and swaps the task, or after it has finished, never in between.
	private func startNewRun() {
		taskLock.lock()
		defer { taskLock.unlock() }
		otherLock.lock()
		defer { otherLock.unlock() }
		_isDisconnectedByUser = false
		_attempts = 1
		_run += 1
	}

	/// Starts a new run like `startNewRun()`, but only if `task` is still the current task
	/// and the user has not closed the client. Both are checked in the same locked step, so a
	/// `close()` that has marked the client but not yet swapped the task is not undone.
	/// - returns: **true** if a new run started.
	private func startNewRun(ifCurrent task: URLSessionWebSocketTask) -> Bool {
		taskLock.lock()
		defer { taskLock.unlock() }
		otherLock.lock()
		defer { otherLock.unlock() }
		guard _task === task,
			  !_isDisconnectedByUser else {
			return false
		}
		_attempts = 1
		_run += 1
		return true
	}

	/// Marks the client as closed by the user if `task` is still the current task.
	/// - returns: The run that was closed, or `nil` if `task` was replaced.
	private func markDisconnected(ifCurrent task: URLSessionWebSocketTask) -> Int? {
		taskLock.lock()
		defer { taskLock.unlock() }
		guard _task === task else {
			return nil
		}
		otherLock.lock()
		defer { otherLock.unlock() }
		_isDisconnectedByUser = true
		return _run
	}

	/// Closes the client if `task` is still the current task, for a server reply that
	/// asks the client to stop. A reply from a task that a user's `reconnect()` has
	/// replaced does not close the new connection.
	func close(ifCurrent task: URLSessionWebSocketTask) async {
		guard let run = markDisconnected(ifCurrent: task) else {
			return
		}
		// A user's `open()` or `reconnect()` can start a new run while the new task is
		// created, so the task and the run are both checked in the step that swaps the task.
		await replaceTask(expected: task, ifRun: run)
	}

	/// The current run of attempts.
	var run: Int {
		otherLock.lock()
		defer { otherLock.unlock() }
		return _run
	}

	/// Whether no new run of attempts has started since `run`.
	private func isCurrentRun(_ run: Int) -> Bool {
		otherLock.lock()
		defer { otherLock.unlock() }
		return _run == run
	}

	/// Marks the client as closed by the user and returns the current run.
	private func markDisconnected() -> Int {
		otherLock.lock()
		defer { otherLock.unlock() }
		_isDisconnectedByUser = true
		return _run
	}

	/// Marks the client as closed by the user if no new run has started since `run`.
	private func markDisconnected(ifRun run: Int) -> Bool {
		otherLock.lock()
		defer { otherLock.unlock() }
		guard _run == run else {
			return false
		}
		_isDisconnectedByUser = true
		return true
	}

	/// Closes the client for a run that reached the attempt limit, unless a new run has started.
	func close(ifRun run: Int) async {
		guard markDisconnected(ifRun: run) else {
			return
		}
		// A user's `open()` or `reconnect()` can start a new run while the new task is
		// created, so the run is checked again in the step that swaps the task.
		await replaceTask(ifRun: run)
	}

    /**
     - parameter serverURL: The URL of the `ParseLiveQuery` Server to connect to.
     Defaults to `nil` in which case, it will use the URL passed in
     `ParseSwift.initialize(...liveQueryServerURL: URL)`. If no URL was passed,
     this assumes the current Parse Server URL is also the LiveQuery server.
     - parameter isDefault: Set this `ParseLiveQuery` client as the default client for all LiveQuery connections.
     Defaults value of false.
     - parameter notificationQueue: The queue to return to for all delegate notifications. Default value of .main.
	 */
    public init(
		serverURL: URL? = nil,
		isDefault: Bool = false,
		notificationQueue: DispatchQueue = .main
	) async throws {
        self.notificationQueue = notificationQueue
		super.init()
        if let serverURL = serverURL {
            url = serverURL
        } else if let liveQueryConfigURL = Parse.configuration.liveQuerysServerURL {
            url = liveQueryConfigURL
        } else {
            url = Parse.configuration.serverURL
        }

        guard var components = URLComponents(url: url,
                                             resolvingAgainstBaseURL: false) else {
            let error = ParseError(code: .otherCause,
                                   message: "ParseLiveQuery Error: Could not create components from url: \(url!)")
			throw error
        }
        components.scheme = (components.scheme == "https" || components.scheme == "wss") ? "wss" : "ws"
        components.percentEncodedQuery = components.percentEncodedQuery?
            .replacingOccurrences(
                of: "+",
                with: "%2B"
            )
        url = components.url
        let newTask = await URLSession.liveQuery.createTask(
			self.url,
			taskDelegate: self
		)
		self.task = newTask
		if isDefault {
			Self.defaultClient = self
		}
		// Bound to this task and run: if `close()`, `open()` or `reconnect()` gets there
		// first, the first attempt is theirs and this resume does nothing.
		let resume = makeBackoffRetry()
		Task {
			await resume()
		}
    }

    /// Gracefully disconnects from the ParseLiveQuery Server.
    deinit {
		Task { [weak self] in
			await self?.close()
		}
        _authenticationDelegate = nil
        _receiveDelegate = nil
        if Self.client == self {
            Self.isConfiguring = false
        }
    }

    static func yieldIfNotConfigured() async {
        guard !isConfiguring else {
            await Task.yield()
            await yieldIfNotConfigured()
            return
        }
    }

    static func configure() async throws {
        guard Self.client == nil else {
            return
        }
        guard !isConfiguring else {
            await yieldIfNotConfigured()
            return
        }
        isConfiguring = true
        try await yieldIfNotInitialized()
		_ = try await ParseLiveQuery(isDefault: true)
		isConfiguring = false
    }

    static func client() async throws -> ParseLiveQuery {
        try await configure()
        guard let client = Self.client else {
            throw ParseError(code: .otherCause, message: "Missing LiveQuery client")
        }
        return client
    }

    func setStatus(_ status: ConnectionStatus) async {
        switch status {
        case .socketNotEstablished:
            clientId = nil
            self.status = .socketNotEstablished
        case .socketEstablished:
            self.status = .socketEstablished
        case .disconnected:
            clientId = nil
            if status >= self.status {
                self.status = status
            } else {
                self.status = .socketNotEstablished
            }
        case .connecting:
            if status >= self.status {
                self.status = status
            } else {
                self.status = .socketNotEstablished
            }
        case .connected:
            await setConnected()
        }
    }

    /// Marks the client connected on `task`, or on the current task when it is `nil`,
    /// and sends every subscription again. Nothing changes if `task` is not the current
    /// task, for example a reply from a task that `reconnect()` has just replaced.
    /// - parameter clientId: The client id the server sent with its connected reply.
    func setConnected(clientId newClientId: String? = nil,
                      from originTask: URLSessionWebSocketTask? = nil) async {
        guard let task = originTask ?? self.task,
              self.task === task,
              !self.isDisconnectedByUser else {
            return
        }
        // Resubscribe to all subscriptions by moving them in front of pending.
        // The task is checked on the subscriptions actor in the same step as the move,
        // so a reply from a task replaced meanwhile cannot move the subscriptions of
        // the task that replaced it, and subscriptions removed meanwhile
        // (e.g. by `closeAll()`) are not put back.
        guard let tempPendingSubscriptions = await self.subscriptions.moveCurrentToPending(
            if: ownsConnection(task)
        ) else {
            return
        }

        // The connection may have been closed or replaced meanwhile. If so, the
        // subscriptions stay pending and are sent when the next task connects.
        guard commitConnected(clientId: newClientId, ifCurrent: task) else {
            return
        }
        attempts = 1

        // Send all pending messages in order
        for tempPendingSubscription in tempPendingSubscriptions {
            let messageToSend = tempPendingSubscription
            Task {
                try? await URLSession.liveQuery.send(messageToSend.1.messageData, task: task)
            }
        }
    }

    /// A check, run where the subscriptions move, that `task` still owns the connection.
    func ownsConnection(_ task: URLSessionWebSocketTask) -> @Sendable () -> Bool {
        { [self] in self.isCurrentAndNotClosed(task) }
    }

    /// Whether `task` is the current task and the user has not closed the connection.
    private func isCurrentAndNotClosed(_ task: URLSessionWebSocketTask) -> Bool {
        taskLock.lock()
        defer { taskLock.unlock() }
        return _task === task && !isDisconnectedByUser
    }

    /// Sets the client id and the connected status only if `task` is still the current task
    /// and the user has not closed the connection, while holding the task lock.
    private func commitConnected(clientId newClientId: String?,
                                 ifCurrent task: URLSessionWebSocketTask) -> Bool {
        taskLock.lock()
        defer { taskLock.unlock() }
        guard _task === task,
              !isDisconnectedByUser else {
            return false
        }
        if let newClientId {
            clientId = newClientId
        }
        self.status = .connected
        return true
    }
}

// MARK: Client Intents
extension ParseLiveQuery {

    func resumeTask() async throws {
		try await resumeTask(isClosedChecked: false)
    }

	/// Resumes the current task unless the user closed the connection, which may have
	/// happened after the resume was scheduled (e.g. while waiting out a backoff).
	/// - parameter expected: If it is given and is no longer the current task, nothing is done.
	/// - parameter run: If it is given and a new run of attempts has started since, nothing is done.
	func resumeTaskIfNotClosed(
		expected: URLSessionWebSocketTask? = nil,
		ifRun run: Int? = nil
	) async {
		try? await self.resumeTask(isClosedChecked: true, expected: expected, run: run)
	}

	private func resumeTask(
		isClosedChecked: Bool,
		expected: URLSessionWebSocketTask? = nil,
		run: Int? = nil
	) async throws {
		guard let task else {
			throw ParseError(
				code: .other,
				message: "No task available to resume a live query connection"
			)
		}
		// A retry for a task or a run that has since been replaced does nothing.
		if let expected,
		   task !== expected {
			return
		}
		if let run,
		   !isCurrentRun(run) {
			return
		}
        switch task.state {
        case .suspended:
			// Do nothing if the task or the run was replaced, or the connection was closed, meanwhile.
			guard resumeIfCurrent(task, isClosedChecked: isClosedChecked, run: run) else {
				return
			}
            await URLSession.liveQuery.receive(task)
        case .completed, .canceling:
			// If another caller replaced the task first, that caller starts the new one.
			guard await replaceTask(expected: task, ifRun: run) else {
				return
			}
			try await resumeTask(isClosedChecked: isClosedChecked, run: run)
        case .running:
            // A retry bound to this task finds it already started. That start delivers
            // `.open`, which sends `connect`, and a failure reports through `receivedError`,
            // so the retry has nothing left to do. Going on would count an extra attempt
            // or send a second `connect`.
            guard expected == nil else {
                return
            }
            try await self.openAutomatically(ifRun: run)
        @unknown default:
            break
        }
    }

	/// Resumes `task` only if it is still the current task, no new run has started since
	/// `run` when it is given and, when `isClosedChecked` is **true**, the user has not closed
	/// the connection. All are checked and the task is resumed while holding the task lock,
	/// so `close()`, `open()` or `reconnect()` cannot swap in a new task or start a new run
	/// in between.
	private func resumeIfCurrent(
		_ task: URLSessionWebSocketTask,
		isClosedChecked: Bool,
		run: Int? = nil
	) -> Bool {
		taskLock.lock()
		defer { taskLock.unlock() }
		guard _task === task,
			  !isClosedChecked || !isDisconnectedByUser,
			  run.map(isCurrentRun) ?? true else {
			return false
		}
		task.resume()
		return true
	}

    func removePendingSubscription(_ requestId: Int) async {
        await subscriptions.removePending([RequestId(value: requestId)])
        await closeWebsocketIfNoSubscriptions()
    }

    func closeWebsocketIfNoSubscriptions() async {
        let isEmpty = await self.subscriptions.isEmpty()
        let isPendingEmpty = await self.subscriptions.isPendingEmpty()
        if isEmpty && isPendingEmpty {
            await self.close()
        }
    }

    /// The default `ParseLiveQuery` client for all LiveQuery connections.
	static public var defaultClient: ParseLiveQuery? {
        get {
            Self.client
        }
        set {
            Self.client = nil
            Self.client = newValue
        }
    }

    /// Check if a query has an active subscription on this `ParseLiveQuery` client.
    /// - parameter query: Query to verify.
    /// - returns: **true** if subscribed. **false** otherwise.
    /// - throws: An error of type `ParseError`.
    public func isSubscribed<T: ParseObject>(_ query: Query<T>) async throws -> Bool {
        let queryData = try ParseCoding.jsonEncoder().encode(query)
        let subscriptions = await self.subscriptions.getCurrent()
        return subscriptions.contains(where: { (_, value) -> Bool in
            if queryData == value.queryData {
                return true
            } else {
                return false
            }
        })
    }

    /// Check if a query has a pending subscription on this `ParseLiveQuery` client.
    /// - parameter query: Query to verify.
    /// - returns: **true** if query is a pending subscription. **false** otherwise.
    /// - throws: An error of type `ParseError`.
    public func isPendingSubscription<T: ParseObject>(_ query: Query<T>) async throws -> Bool {
        let queryData = try ParseCoding.jsonEncoder().encode(query)
        let pending = await self.subscriptions.getPending()
        return pending.contains(where: { (_, value) -> Bool in
            if queryData == value.queryData {
                return true
            } else {
                return false
            }
        })
    }

    /// Remove a pending subscription on this `ParseLiveQuery` client.
    /// - parameter query: Query to remove.
    /// - throws: An error of type `ParseError`.
    public func removePendingSubscription<T: ParseObject>(_ query: Query<T>) async throws {
        let queryData = try ParseCoding.jsonEncoder().encode(query)
        let pending = await self.subscriptions.getPending()
        let pendingToRemove = pending.compactMap { (requestId, value) -> RequestId? in
            if queryData == value.queryData {
                return requestId
            } else {
                return nil
            }
        }
        await self.subscriptions.removePending(pendingToRemove)
        await self.closeWebsocketIfNoSubscriptions()
    }
}

// MARK: Connection
extension ParseLiveQuery {

    /// Manually establish a connection to the `ParseLiveQuery` Server.
    ///
    /// When called by the user, the count of connection attempts starts over, so this also
    /// reopens a client that closed after `liveQueryMaxConnectionAttempts` failed attempts.
    /// - parameter isUserWantsToConnect: Specifies if the user is calling this function. Defaults to **true**.
    /// - parameter completion: Returns `nil` if successful, an `Error` otherwise.
    public func open(isUserWantsToConnect: Bool = true,
                     completion: @escaping @Sendable (Error?) -> Void) {
        open(isUserWantsToConnect: isUserWantsToConnect, ifRun: nil, completion: completion)
    }

    /// Continues connecting for a retry bound to `run`. A retry from a run that has since
    /// been replaced by a user's `open()` or `reconnect()` does nothing.
    private func openAutomatically(ifRun run: Int?) async throws {
        let _: Void = try await withCheckedThrowingContinuation { continuation in
            self.open(isUserWantsToConnect: false, ifRun: run) { error in
                guard let error = error else {
                    continuation.resume(with: .success(()))
                    return
                }
                continuation.resume(with: .failure(error))
            }
        }
    }

    /// - parameter run: If it is given and a new run of attempts has started since,
    /// nothing is done. Only automatic retries pass a run.
    func open(isUserWantsToConnect: Bool,
              ifRun run: Int?,
              completion: @escaping @Sendable (Error?) -> Void) {
        if isUserWantsToConnect {
            // Start a fresh run of attempts so an earlier run that reached
            // `liveQueryMaxConnectionAttempts` does not close the client again.
            startNewRun()
        } else if let run,
                  !isCurrentRun(run) {
            // A retry from an older run leaves the new run alone.
            completion(nil)
            return
        }
        if self.status == .connected ||
            self.isDisconnectedByUser {
            completion(nil)
            return
        }
        if self.status == .connecting {
            completion(nil)
            return
        }

        if self.status == .socketEstablished {
            Task {
				guard let task else {
					let parseError = ParseError(
						code: .other,
						message: "No task available to open a live query connection"
					)
					completion(parseError)
					return
				}
                do {
                    try await URLSession.liveQuery.connect(task)
                    // The connection may have been closed or replaced while connecting.
                    guard self.task === task,
                          !self.isDisconnectedByUser else {
                        completion(nil)
                        return
                    }
                    await self.setStatus(.connecting)
                    completion(nil)
                } catch {
                    completion(error)
                }
                return
            }
        } else {
            resumeAfterBackoff(isUserWantsToConnect: isUserWantsToConnect,
                               ifRun: run,
                               completion: completion)
        }
    }

    /// Resumes the current task after the backoff for the next attempt. An automatic
    /// retry past `liveQueryMaxConnectionAttempts` is not made.
    private func resumeAfterBackoff(isUserWantsToConnect: Bool,
                                    ifRun run: Int?,
                                    completion: @escaping @Sendable (Error?) -> Void) {
        // A user-started run counts its first attempt as 1, set in `open()`.
        if !isUserWantsToConnect {
            switch updateAttempts(ifRun: run, { $0 + 1 }) {
            case nil:
                // A new run started meanwhile, so this retry stops.
                completion(nil)
                return
            case true?:
                // The budget is spent and the client is closing, so do not retry.
                let error = ParseError(code: .otherCause,
                                       // swiftlint:disable:next line_length
                                       message: "ParseLiveQuery Error: reached max attempts of \(Parse.configuration.liveQueryMaxConnectionAttempts)")
                completion(error)
                return
            case false?:
                break
            }
        }
        let retry = makeBackoffRetry(ifRun: run)
        Task {
            let nanoSeconds = UInt64(Utility.reconnectInterval(attempts) * 1_000_000_000)
            try await Task.sleep(nanoseconds: nanoSeconds)

            await retry()
            let error = ParseError(code: .otherCause,
                                   message: "ParseLiveQuery Error: attempted to open socket \(self.attempts) time(s)")
            completion(error)
        }
    }

    /// Makes the retry that runs after a backoff, bound to `run` (or the current run) and to
    /// the current task, so a retry still sleeping when a user's `open()` or `reconnect()`
    /// starts a new run, or when its task is replaced, does not act on the new connection.
    func makeBackoffRetry(ifRun run: Int? = nil) -> @Sendable () async -> Void {
        let run = run ?? self.run
        let scheduledTask = self.task
        return { [self] in
            await self.resumeTaskIfNotClosed(expected: scheduledTask, ifRun: run)
        }
    }

    /// Starts `installed`, the task that replaced a failed one. If no new run has started since
    /// `run`, the failure counts as one of that run's attempts and the retry waits out the backoff.
    /// Otherwise a user's `open()` started a new run while the failed task was still current
    /// and did nothing, because the client still looked connected. `installed` is then
    /// started right away as that run's first attempt, and nothing is counted. It is started
    /// only while it is still current, so a later replacement keeps its own backoff.
    func reconnectAfterFailure(ofRun run: Int, installed: URLSessionWebSocketTask) async {
        guard isCurrentRun(run) else {
            await resumeTaskIfNotClosed(expected: installed)
            return
        }
        open(isUserWantsToConnect: false, ifRun: run) { _ in }
    }

    /// Manually disconnect from the `ParseLiveQuery` Server.
    ///
    /// The connection is closed whatever its current status, so a client that is
    /// stuck connecting on a dead socket can always be reset. Subscriptions are kept
    /// and are sent again the next time the client connects.
    public func close() async {
		let run = markDisconnected()
		// A user's `open()` or `reconnect()` that starts a new run while the new task is
		// created wins: the run is checked again in the step that swaps the task.
		await replaceTask(ifRun: run)
    }

    /**
     Drops the current connection, whatever its status, and connects again on a new socket.

     Use this when the connection may have died without the client noticing, for example
     when a ping fails or the app returns to the foreground. Unlike `open()`, which does
     nothing while the client is connected or connecting, it works in any status. It
     connects right away and the count of connection attempts starts over. Subscriptions
     are kept: every current and pending subscription is sent again once the new socket
     connects.
     */
    public func reconnect() async {
		startNewRun()
		await replaceTaskAndResume()
    }

	/// Moves to the URL a server redirect named, for the task that received it. Unlike
	/// `reconnect()`, it does nothing if that task was replaced or the user closed the client.
	func reconnect(redirectedFrom task: URLSessionWebSocketTask) async {
		guard startNewRun(ifCurrent: task) else {
			return
		}
		await replaceTaskAndResume()
	}

	private func replaceTaskAndResume() async {
		await replaceTask()
		// Bound to the task this call installed: it does nothing if that task was
		// already started or replaced, so a failure handler that started it first
		// is not followed by a second start that counts an attempt.
		let resume = makeBackoffRetry()
		Task {
			await resume()
		}
    }

	/**
	 Makes a fresh task that has not been resumed the current task, then drops the old one.

	 The new task becomes current before the old one is torn down, so a status change for
	 the old task that finishes meanwhile sees that it was replaced.
	 - parameter expected: The task to replace. If it is given and is no longer the current
	 task, because another caller replaced it first, nothing is changed.
	 - parameter run: If it is given and a new run of attempts has started since, nothing is changed.
	 - returns: **true** if the task was replaced.
	 */
	@discardableResult
	func replaceTask(expected: URLSessionWebSocketTask? = nil, ifRun run: Int? = nil) async -> Bool {
		await installTask(expected: expected, ifRun: run) != nil
	}

	/// Does what `replaceTask(expected:ifRun:)` does.
	/// - returns: The task that was made current, or `nil` if nothing was changed.
	func installTask(
		expected: URLSessionWebSocketTask? = nil,
		ifRun run: Int? = nil
	) async -> URLSessionWebSocketTask? {
		// Register the new task before it becomes current, so a caller
		// that replaces it in turn also unregisters it.
		let newTask = await URLSession.liveQuery.createTask(
			self.url,
			taskDelegate: self
		)
		let (isSwapped, oldTask) = swapTask(newTask, expected: expected, run: run)
		guard isSwapped else {
			await URLSession.liveQuery.removeTask(newTask)
			newTask.cancel()
			return nil
		}
		if let oldTask {
			// Unregister the task before cancelling it so the failing
			// receive of the cancelled task is not reported back to this client.
			await URLSession.liveQuery.removeTask(oldTask)
		}
		oldTask?.cancel(with: .goingAway, reason: nil)
		return newTask
	}

	/// Sets the socket status for `task` only if it is still the current task. The task is
	/// checked and the status written while holding the task lock, so `reconnect()` or
	/// `replaceTask()` cannot swap in a new task in between.
	/// - parameter status: Either `.socketEstablished` or `.socketNotEstablished`.
	/// - returns: **true** if the status was set, **false** if `task` was replaced.
	func setSocketStatus(
		_ status: ConnectionStatus,
		ifCurrent task: URLSessionWebSocketTask
	) -> Bool {
		assert(status == .socketEstablished || status == .socketNotEstablished)
		taskLock.lock()
		defer { taskLock.unlock() }
		guard _task === task else {
			return false
		}
		if status == .socketNotEstablished {
			clientId = nil
		}
		self.status = status
		return true
	}

	/// Makes `newTask` the current task in one step if the current task is `expected`,
	/// or whatever it is when `expected` is `nil`, resets the socket status, and returns
	/// the task it replaced. If `run` is given and a new run has started since, nothing is changed.
	private func swapTask(
		_ newTask: URLSessionWebSocketTask,
		expected: URLSessionWebSocketTask?,
		run: Int?
	) -> (isSwapped: Bool, oldTask: URLSessionWebSocketTask?) {
		taskLock.lock()
		defer { taskLock.unlock() }
		if let expected,
		   _task !== expected {
			return (false, nil)
		}
		if let run,
		   !isCurrentRun(run) {
			return (false, nil)
		}
		let oldTask = _task
		_task = newTask
		// Reset the status while holding the lock, so it happens before the
		// new task can report that it opened.
		clientId = nil
		self.status = .socketNotEstablished
		return (true, oldTask)
	}

    /**
     Manually disconnect all sessions and subscriptions from the `ParseLiveQuery` Server.

     Every client is closed and forgets its current and pending subscriptions, so they are
     not sent again on a later connection. This also happens when the current user logs out:
     each subscription carries the session token it was made with, so create new subscriptions
     after the next login.
     */
    public func closeAll() async {
        await URLSession.liveQuery.closeAll()
    }

	/// Forgets every current and pending subscription without contacting the server.
	func removeAllSubscriptions() async {
		// One step, so a subscription promoted meanwhile is not left behind.
		await subscriptions.removeAllCurrentAndPending()
	}

    /**
     Sends a ping frame from the client side, with a closure to receive the pong from the server endpoint.
     - parameter pongReceiveHandler: A closure called by the task when it receives the pong
     from the server. The closure receives an  `Error` that indicates a lost connection or other problem,
     or nil if no error occurred.
     */
    public func sendPing(pongReceiveHandler: @escaping @Sendable (Error?) -> Void) {
		guard let task else {
			let parseError = ParseError(
				code: .other,
				message: "No task available to ping a live query connection"
			)
			pongReceiveHandler(parseError)
			return
		}
        if task.state == .running {
            URLSession.liveQuery.sendPing(task, pongReceiveHandler: pongReceiveHandler)
        } else {
            let error = ParseError(code: .otherCause,
                                   // swiftlint:disable:next line_length
                                   message: "ParseLiveQuery Error: socket status needs to be \"\(URLSessionTask.State.running.rawValue)\" before pinging server. Current status is \"\(task.state.rawValue)\". Try calling \"open()\" to change socket status.")
            pongReceiveHandler(error)
        }
    }

    func send(record: SubscriptionRecord, requestId: RequestId) async throws {
        await self.subscriptions.updatePending([(requestId, record)])
        Task {
            if self.status == .connected {
				guard let task else {
					throw ParseError(
						code: .other,
						message: "No task available to send data over a live query connection"
					)
				}
                try? await URLSession.liveQuery.send(record.messageData, task: task)
            } else {
                try await self.open()
            }
        }
    }
}

// MARK: SubscriptionRecord
extension ParseLiveQuery {
    struct SubscriptionRecord: Equatable, Sendable {

        var messageData: Data
        var queryData: Data
        var subscriptionHandler: AnyObject & Sendable
        var eventHandlerClosure: (@Sendable (Data) -> Void)?
        var subscribeHandlerClosure: (@Sendable (Bool) -> Void)?
        var unsubscribeHandlerClosure: (@Sendable () -> Void)?

        init?<T: QuerySubscribable>(query: Query<T.Object>, message: SubscribeMessage<T.Object>, handler: T) {
            guard let queryData = try? ParseCoding.jsonEncoder().encode(query),
                  let encoded = try? ParseCoding.jsonEncoder().encode(message) else {
                return nil
            }
            self.queryData = queryData
            self.messageData = encoded
            self.subscriptionHandler = handler

            eventHandlerClosure = { event in
                try? handler.didReceive(event)
            }

            subscribeHandlerClosure = { (new) in
                handler.didSubscribe(new)
            }

            unsubscribeHandlerClosure = { () in
                handler.didUnsubscribe()
            }
        }

        mutating func update<T: ParseObject>(query: Query<T>, message: SubscribeMessage<T>) throws {
            guard let queryData = try? ParseCoding.jsonEncoder().encode(query),
                  let encoded = try? ParseCoding.jsonEncoder().encode(message) else {
                throw ParseError(code: .otherCause, message: "ParseLiveQuery Error: Unable to update subscription.")
            }
            self.queryData = queryData
            self.messageData = encoded
        }

        static func == (lhs: SubscriptionRecord, rhs: SubscriptionRecord) -> Bool {
            lhs.messageData == rhs.messageData &&
            lhs.queryData == rhs.queryData
        }
    }
}

// MARK: Subscribing
extension ParseLiveQuery {

	@MainActor
	func subscribe<T>(_ query: Query<T>) async throws -> Subscription<T> {
        try await subscribe(Subscription(query: query))
    }

    func subscribe<T>(_ query: Query<T>) async throws -> SubscriptionCallback<T> {
        try await subscribe(SubscriptionCallback(query: query))
    }

    public func subscribe<T>(_ handler: T) async throws -> T where T: QuerySubscribable {

        let requestId = await subscriptions.getRequestId()
        let message = await SubscribeMessage<T.Object>(operation: .subscribe,
                                                       requestId: requestId,
                                                       query: handler.query)
        guard let subscriptionRecord = SubscriptionRecord(
            query: handler.query,
            message: message,
            handler: handler
        ) else {
            throw ParseError(code: .otherCause, message: "ParseLiveQuery Error: Could not create subscription.")
        }

        try? await self.send(record: subscriptionRecord, requestId: requestId)
        return handler
    }
}

// MARK: Unsubscribing
extension ParseLiveQuery {

	func unsubscribe<T>(_ query: Query<T>) async throws where T: ParseObject {
        let unsubscribeQuery = try ParseCoding.jsonEncoder().encode(query)
        try await unsubscribe { $0.queryData == unsubscribeQuery }
    }

	func unsubscribe<T>(_ handler: T) async throws where T: QuerySubscribable {
        let unsubscribeQuery = try ParseCoding.jsonEncoder().encode(handler.query)
        try await unsubscribe { $0.queryData == unsubscribeQuery && $0.subscriptionHandler === handler }
    }

	func unsubscribe(matching matcher: @escaping (SubscriptionRecord) -> Bool) async throws {
        let subscriptions = await self.subscriptions.getCurrent()
        for (key, value) in subscriptions {
            // swiftlint:disable:next for_where
            if matcher(value) {
                let encoded = try ParseCoding
                    .jsonEncoder()
                    .encode(await StandardMessage(operation: .unsubscribe,
                                                  requestId: key))
                var updatedRecord = value
                updatedRecord.messageData = encoded
                try await self.send(record: updatedRecord, requestId: key)
                break
            }
        }
    }
}

// MARK: Updating
extension ParseLiveQuery {

	func update<T>(_ handler: T) async throws where T: QuerySubscribable {
        let subscriptions = await self.subscriptions.getCurrent()
        for (key, value) in subscriptions {
            // swiftlint:disable:next for_where
            if value.subscriptionHandler === handler {
                let message = await SubscribeMessage<T.Object>(operation: .update,
                                                               requestId: key,
                                                               query: handler.query)
                var updatedRecord = value
                try updatedRecord.update(query: handler.query, message: message)
                try await self.send(record: updatedRecord, requestId: key)
                break
            }
        }
    }
}

// MARK: ParseLiveQuery - Subscribe
public extension Query {

    #if canImport(Combine)

    /**
     Registers the query for live updates, using the default subscription handler,
     and the default `ParseLiveQuery` client. Suitable for `ObjectObserved`
     as the subscription can be used as a SwiftUI publisher. Meaning it can serve
     indepedently as a ViewModel in MVVM.
     - returns: The subscription that has just been registered.
     - throws: An error of type `ParseError`.
     */
	func subscribe() async throws -> Subscription<ResultType> {
        try await ParseLiveQuery.client().subscribe(self)
    }

    /**
     Registers the query for live updates, using the default subscription handler,
     and a specific `ParseLiveQuery` client. Suitable for `ObjectObserved`
     as the subscription can be used as a SwiftUI publisher. Meaning it can serve
     indepedently as a ViewModel in MVVM.
     - parameter client: A specific client.
     - returns: The subscription that has just been registered.
     - throws: An error of type `ParseError`.
     */
	@MainActor
    func subscribe(_ client: ParseLiveQuery) async throws -> Subscription<ResultType> {
        try await client.subscribe(Subscription(query: self))
    }
    #endif

    /**
     Registers a query for live updates, using a custom subscription handler.
     - parameter handler: A custom subscription handler. 
     - returns: Your subscription handler, for easy chaining.
     - throws: An error of type `ParseError`.
    */
    static func subscribe<V: QuerySubscribable>(_ handler: V) async throws -> V {
        try await ParseLiveQuery.client().subscribe(handler)
    }

    /**
     Registers a query for live updates, using a custom subscription handler.
     - parameter handler: A custom subscription handler.
     - parameter client: A specific client.
     - returns: Your subscription handler, for easy chaining.
     - throws: An error of type `ParseError`.
    */
    static func subscribe<V: QuerySubscribable>(_ handler: V, client: ParseLiveQuery) async throws -> V {
        try await ParseLiveQuery.client().subscribe(handler)
    }

    /**
     Registers the query for live updates, using the default subscription handler
     and the default `ParseLiveQuery` client.
     - returns: The subscription that has just been registered.
     - throws: An error of type `ParseError`.
     */
    func subscribeCallback() async throws -> SubscriptionCallback<ResultType> {
        try await ParseLiveQuery.client().subscribe(SubscriptionCallback(query: self))
    }

    /**
     Registers the query for live updates, using the default subscription handler
     and a specific `ParseLiveQuery` client.
     - parameter client: A specific client.
     - returns: The subscription that has just been registered.
     - throws: An error of type `ParseError`.
     */
    func subscribeCallback(_ client: ParseLiveQuery) async throws -> SubscriptionCallback<ResultType> {
        try await client.subscribe(SubscriptionCallback(query: self))
    }
}

// MARK: ParseLiveQuery - Unsubscribe
public extension Query {
    /**
     Unsubscribes all current subscriptions for a given query on the default
     `ParseLiveQuery` client.
     - throws: An error of type `ParseError`.
     */
    func unsubscribe() async throws {
        try await ParseLiveQuery.client().unsubscribe(self)
    }

    /**
     Unsubscribes all current subscriptions for a given query on a specific
     `ParseLiveQuery` client.
     - parameter client: A specific client.
     - throws: An error of type `ParseError`.
     */
    func unsubscribe(client: ParseLiveQuery) async throws {
        try await client.unsubscribe(self)
    }

    /**
     Unsubscribes from a specific query-handler on the default
     `ParseLiveQuery` client.
     - parameter handler: The specific handler to unsubscribe from.
     - throws: An error of type `ParseError`.
     */
	func unsubscribe<V: QuerySubscribable>(_ handler: V) async throws {
        try await ParseLiveQuery.client().unsubscribe(handler)
    }

    /**
     Unsubscribes from a specific query-handler on a specific
     `ParseLiveQuery` client.
     - parameter handler: The specific handler to unsubscribe from.
     - parameter client: A specific client.
     - throws: An error of type `ParseError`.
     */
	func unsubscribe<V: QuerySubscribable>(_ handler: V, client: ParseLiveQuery) async throws {
        try await client.unsubscribe(handler)
    }
}

// MARK: ParseLiveQuery - Update
public extension Query {
    /**
     Updates an existing subscription with a new query on the default `ParseLiveQuery` client.
     Upon completing the registration, the subscribe handler will be called with the new query.
     - parameter handler: The specific handler to update.
     - throws: An error of type `ParseError`.
     */
	func update<V: QuerySubscribable>(_ handler: V) async throws {
        try await ParseLiveQuery.client().update(handler)
    }

    /**
     Updates an existing subscription with a new query on a specific `ParseLiveQuery` client.
     Upon completing the registration, the subscribe handler will be called with the new query.
     - parameter handler: The specific handler to update.
     - parameter client: A specific client.
     - throws: An error of type `ParseError`.
     */
	func update<V: QuerySubscribable>(_ handler: V, client: ParseLiveQuery) async throws {
        try await client.update(handler)
    }
}
#endif
