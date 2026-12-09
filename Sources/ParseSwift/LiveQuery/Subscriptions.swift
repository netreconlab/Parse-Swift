//
//  Subscriptions.swift
//  ParseSwift
//
//  Created by Corey Baker on 1/29/23.
//  Copyright © 2023 Network Reconnaissance Lab. All rights reserved.
//

#if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

actor Subscriptions {
	var currentRequestId = 0
    var current = [RequestId: ParseLiveQuery.SubscriptionRecord]()
    var pending = [(RequestId, ParseLiveQuery.SubscriptionRecord)]()

	func requestIdGenerator() -> RequestId {
		self.currentRequestId += 1
		return RequestId(value: self.currentRequestId)
	}
}

// MARK: RequestIdGenerator
extension Subscriptions {
    func getRequestId() -> RequestId {
        requestIdGenerator()
    }
}

// MARK: Subscriptions
extension Subscriptions {

    func isEmpty() -> Bool {
        current.isEmpty
    }

    func getCurrent() -> [RequestId: ParseLiveQuery.SubscriptionRecord] {
        current
    }

    func updateCurrent(_ current: [RequestId: ParseLiveQuery.SubscriptionRecord]) {
        for (url, function) in current {
            self.current[url] = function
        }
    }

    func removeCurrent(_ requestIds: [RequestId]) {
        for requestId in requestIds {
            self.current.removeValue(forKey: requestId)
        }
    }

    func removeAll() {
        self.current.removeAll()
    }

    /// Moves every current subscription in front of the pending ones, in one step, and
    /// returns the pending subscriptions in the order they should be sent.
    func moveCurrentToPending() -> [(RequestId, ParseLiveQuery.SubscriptionRecord)] {
        var moved = [(RequestId, ParseLiveQuery.SubscriptionRecord)]()
        current.forEach { (key, value) in
            moved.append((key, value))
        }
        current.removeAll()
        moved.append(contentsOf: pending)
        pending = moved
        return moved
    }

    /// Moves every current subscription in front of the pending ones if `isOwner` returns
    /// **true** when the move runs. The check and the move happen in one actor step.
    /// - returns: The pending subscriptions in send order, or `nil` if `isOwner` returned **false**.
    func moveCurrentToPending(
        if isOwner: @Sendable () -> Bool
    ) -> [(RequestId, ParseLiveQuery.SubscriptionRecord)]? {
        guard isOwner() else {
            return nil
        }
        return moveCurrentToPending()
    }
}

// MARK: PendingSubscriptions
extension Subscriptions {

    func isPendingEmpty() -> Bool {
        pending.isEmpty
    }

    func getPending() -> [(RequestId, ParseLiveQuery.SubscriptionRecord)] {
        pending
    }

    func updatePending(_ pending: [(RequestId, ParseLiveQuery.SubscriptionRecord)]) {
        self.pending.append(contentsOf: pending)
    }

    func removePending(_ requestIds: [RequestId]) {
        requestIds.forEach { pendingToRemove in
            pending.removeAll(where: { $0.0 == pendingToRemove })
        }
    }

    func removeAllPending() {
        self.pending.removeAll()
    }

    /// Forgets every current and pending subscription in one step.
    func removeAllCurrentAndPending() {
        current.removeAll()
        pending.removeAll()
    }

    /// Moves a pending subscription to the current ones in one step.
    /// - returns: The subscription and whether it is new, or `nil` if it is no longer pending.
    func promotePending(
        _ requestId: RequestId
    ) -> (record: ParseLiveQuery.SubscriptionRecord, isNew: Bool)? {
        guard let record = pending.first(where: { $0.0 == requestId })?.1 else {
            return nil
        }
        let isNew = current[requestId] == nil
        pending.removeAll(where: { $0.0 == requestId })
        current[requestId] = record
        return (record, isNew)
    }
}

#endif
