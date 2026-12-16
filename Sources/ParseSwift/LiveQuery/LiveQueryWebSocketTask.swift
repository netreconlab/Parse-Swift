//
//  LiveQueryWebSocketTask.swift
//  ParseSwift
//
//  Created by Relay on 12/10/26.
//  Copyright © 2026 Network Reconnaissance Lab. All rights reserved.
//
#if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/**
 The subset of `URLSessionWebSocketTask` that LiveQuery uses.

 `ParseLiveQuery` and `LiveQuerySocket` talk to a socket only through this
 protocol, so tests can provide a task that does not open a network
 connection. `LiveQuerySocket.makeTask` creates the tasks; by default it
 returns a `URLSessionWebSocketTask`.
 */
protocol LiveQueryWebSocketTask: AnyObject, Sendable {
	/// The current state of the task.
	var state: URLSessionTask.State { get }

	/// Starts or resumes the task.
	func resume()

	/// Closes the socket with a close code and an optional reason.
	func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?)

	/// Sends a message over the socket.
	func send(_ message: URLSessionWebSocketTask.Message) async throws

	/// Waits for and returns the next message from the socket.
	func receive() async throws -> URLSessionWebSocketTask.Message

	/// Sends a ping and calls `pongReceiveHandler` when the pong arrives or the ping fails.
	func sendPing(pongReceiveHandler: @escaping @Sendable (Error?) -> Void)
}

extension URLSessionWebSocketTask: LiveQueryWebSocketTask {}
#endif
