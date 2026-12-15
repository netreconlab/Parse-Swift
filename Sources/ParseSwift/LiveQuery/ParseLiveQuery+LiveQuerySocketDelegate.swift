//
//  ParseLiveQuery+LiveQuerySocketDelegate.swift
//  ParseSwift
//
//  Created by Corey Baker on 12/29/25.
//  Copyright © 2025 Network Reconnaissance Lab. All rights reserved.
//

#if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: Delegate
extension ParseLiveQuery: LiveQuerySocketDelegate {

    func status(_ status: LiveQuerySocket.Status,
                from task: URLSessionWebSocketTask,
                closeCode: URLSessionWebSocketTask.CloseCode? = nil,
                reason: Data? = nil) async {
        switch status {

        case .open:
            // Ignore a task that was replaced, e.g. by `reconnect()` while it was opening.
            guard self.setSocketStatus(.socketEstablished, ifCurrent: task) else {
                return
            }
            Task {
                try? await self.open(isUserWantsToConnect: false)
            }
        case .closed:
			self.receiveDelegate?.closedSocket(closeCode, reason: reason)
            // A replaced task closing says nothing about the current connection.
            guard self.task === task else {
                return
            }
            if self.isDisconnectedByUser {
                _ = self.setSocketStatus(.socketNotEstablished, ifCurrent: task)
                return
            }
            // Read the current run, so a user's `open()` or `reconnect()` that starts
            // while the new task is created is not charged for this failure.
            let run = self.run
            // Replace the closed task, which also sets `.socketNotEstablished`. A failed
            // receive on the same task does the same, so whichever runs first schedules
            // the one retry and the other does nothing. The swap is bound to the task
            // only: a user's `open()` that starts a run while this task is still current
            // does nothing, because the client still looks connected, so the dead task
            // must be replaced whatever the run.
            guard let installed = await self.installTask(expected: task) else {
                return
            }
            // Try to reconnect
            await self.reconnectAfterFailure(ofRun: run, installed: installed)
        }
    }

    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func received(_ data: Data, from task: URLSessionWebSocketTask) async {
        if let redirect = try? ParseCoding.jsonDecoder().decode(RedirectResponse.self, from: data) {
            if redirect.op == .redirect {
                // A redirect from a replaced task does not change the current connection.
                guard self.task === task else {
                    return
                }
                self.url = redirect.url
                if self.status == .connected {
                    // Move to the new URL without closing the client: `close()` would mark it
                    // closed by the user, and the new socket would then never send `connect`.
                    // A user's `close()` that is still running wins.
                    await self.reconnect(redirectedFrom: task)
                }
            }
            return
        }

        // Check if this is an error response
        if let error = try? ParseCoding.jsonDecoder().decode(ErrorResponse.self, from: data) {
            if !error.reconnect {
                // Treat this as a user disconnect because the server does not want to hear from us anymore.
                // A reply from a task that was replaced meanwhile does not close the new one.
                await self.close(ifCurrent: task)
            }
            guard let parseError = try? ParseCoding.jsonDecoder().decode(ParseError.self, from: data) else {
                // Turn LiveQuery error into ParseError
                let parseError = ParseError(code: .otherCause,
                                            // swiftlint:disable:next line_length
                                            message: "ParseLiveQuery Error: code: \(error.code), message: \(error.message)")
				self.receiveDelegate?.received(parseError)
                return
            }
			self.receiveDelegate?.received(parseError)
            return
        } else if self.status != .connected {
            // Check if this is a connected response
            guard let response = try? ParseCoding.jsonDecoder().decode(ConnectionResponse.self, from: data),
                  response.op == .connected else {
                // If not connected, should not receive anything other than a connection response
                guard let outOfOrderMessage = try? ParseCoding
                        .jsonDecoder()
                        .decode(AnyCodable.self, from: data) else {
                    let error = ParseError(code: .otherCause,
                                           // swiftlint:disable:next line_length
                                           message: "ParseLiveQuery Error: Received message out of order, but could not decode it")
					self.receiveDelegate?.received(error)
                    return
                }
                let error = ParseError(code: .otherCause,
                                       // swiftlint:disable:next line_length
                                       message: "ParseLiveQuery Error: Received message out of order: \(outOfOrderMessage)")
				self.receiveDelegate?.received(error)
                return
            }
            // A reply from a task that was replaced meanwhile does not connect the new one.
            await self.setConnected(clientId: response.clientId, from: task)
        } else {

            if let preliminaryMessage = try? ParseCoding.jsonDecoder()
                        .decode(PreliminaryMessageResponse.self,
                                from: data) {

                if preliminaryMessage.clientId != self.clientId {
                    let error = ParseError(code: .otherCause,
                                           // swiftlint:disable:next line_length
                                           message: "ParseLiveQuery Error: Received a message from a server who sent clientId \(preliminaryMessage.clientId) while it should be \(String(describing: self.clientId)). Not accepting message...")
					self.receiveDelegate?.received(error)
                    return
                }

                if let installationId = try? await BaseParseInstallation.current().installationId {
                    if installationId != preliminaryMessage.installationId {
                        let error = ParseError(code: .otherCause,
                                               // swiftlint:disable:next line_length
                                               message: "ParseLiveQuery Error: Received a message from a server who sent an installationId of \(String(describing: preliminaryMessage.installationId)) while it should be \(installationId). Not accepting message...")
						self.receiveDelegate?.received(error)
                        return
                    }
                }

                let subscriptions = await self.subscriptions.getCurrent()
                switch preliminaryMessage.op {
                case .subscribed:
                    // Promote in one step so a subscription forgotten meanwhile,
                    // e.g. by `closeAll()`, is not put back.
                    let requestId = RequestId(value: preliminaryMessage.requestId)
                    guard let promoted = await self.subscriptions.promotePending(requestId) else {
                        let error = ParseError(code: .otherCause,
                                               // swiftlint:disable:next line_length
                                               message: "ParseLiveQuery Error: Received a subscription with requestId: \(preliminaryMessage.requestId) from a server, but this is not a pending subscription.")
						self.receiveDelegate?.received(error)
                        return
                    }
                    self.notificationQueue.async {
                        promoted.record.subscribeHandlerClosure?(promoted.isNew)
                    }
                case .unsubscribed:
                    let requestId = RequestId(value: preliminaryMessage.requestId)
                    guard let subscription = subscriptions[requestId] else {
                        return
                    }
                    await self.subscriptions.removeCurrent([requestId])
                    await self.subscriptions.removePending([requestId])
                    self.notificationQueue.async {
                        subscription.unsubscribeHandlerClosure?()
                    }
                case .create, .update, .delete, .enter, .leave:
                    let requestId = RequestId(value: preliminaryMessage.requestId)
                    guard let subscription = subscriptions[requestId] else {
                        return
                    }
                    self.notificationQueue.async {
                        subscription.eventHandlerClosure?(data)
                    }
                default:
                    let error = ParseError(code: .otherCause,
                                           message: "ParseLiveQuery Error: Hit an undefined state.")
					self.receiveDelegate?.received(error)
                }

            } else {
                let error = ParseError(code: .otherCause,
                                       message: "ParseLiveQuery Error: Hit an undefined state.")
				self.receiveDelegate?.received(error)
            }
        }
    }

	func receivedError(_ error: Error, from failedTask: URLSessionWebSocketTask) {
		Task {
			self.receiveDelegate?.received(error)
			// A ParseError means a message could not be read on a working socket.
			// Any other error means the socket itself failed, whatever its domain
			// or code, so reconnect unless the user closed the connection or
			// the failed task has already been replaced.
			guard !(error is ParseError),
				  !self.isDisconnectedByUser,
				  self.task === failedTask else {
				return
			}
			// Read the current run, so a user's `open()` or `reconnect()` that starts
			// while the new task is created is not charged for this failure.
			let run = self.run
			// Replace the failed task rather than waiting for it to report
			// `.completed`, so the reconnect never resumes it. The swap is bound to
			// the task only: a user's `open()` that starts a run while this task is
			// still current does nothing, because the client still looks connected,
			// so the dead task must be replaced whatever the run. Do nothing if
			// `close()` or `reconnect()` replaced it in the meantime.
			guard let installed = await self.installTask(expected: failedTask) else {
				return
			}
			await self.reconnectAfterFailure(ofRun: run, installed: installed)
		}
	}

	func receivedUnsupported(
		_ data: Data?,
		socketMessage: URLSessionWebSocketTask.Message?
	) {
		self.receiveDelegate?.receivedUnsupported(data, socketMessage: socketMessage)
	}

	func received(
		challenge: URLAuthenticationChallenge,

		completionHandler: @escaping @Sendable (
			URLSession.AuthChallengeDisposition,

			URLCredential?
		) -> Void
	) {
		if let delegate = self.authenticationDelegate {
			delegate.received(challenge, completionHandler: completionHandler)
		} else if let parseAuthentication = Parse.sessionDelegate.authentication {
			parseAuthentication(challenge, completionHandler)
		} else {
			completionHandler(.performDefaultHandling, nil)
		}
	}

#if !os(watchOS)
	func received(_ metrics: URLSessionTaskTransactionMetrics) {
		self.receiveDelegate?.received(metrics)
    }
    #endif
}
#endif
