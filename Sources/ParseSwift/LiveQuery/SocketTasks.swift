//
//  SocketTasks.swift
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

actor SocketTasks {
    var delegates = [ObjectIdentifier: LiveQuerySocketDelegate]()
    var receivers = [ObjectIdentifier: Bool]()
    /// Keeps each task that has a delegate alive, so its `ObjectIdentifier`
    /// cannot be reused by another task while its entries remain.
    private var retainedTasks = [ObjectIdentifier: any LiveQueryWebSocketTask]()
}

// MARK: Delegates
extension SocketTasks {
    func getDelegates() -> [ObjectIdentifier: LiveQuerySocketDelegate] {
        delegates
    }

    func updateDelegate(_ delegate: LiveQuerySocketDelegate,
                        for webSocketTask: any LiveQueryWebSocketTask) {
        let taskId = ObjectIdentifier(webSocketTask)
        self.retainedTasks[taskId] = webSocketTask
        self.delegates[taskId] = delegate
    }

    func removeDelegates(_ webSocketTasks: [any LiveQueryWebSocketTask]) {
        for webSocketTask in webSocketTasks {
            let taskId = ObjectIdentifier(webSocketTask)
            self.delegates.removeValue(forKey: taskId)
            self.retainedTasks.removeValue(forKey: taskId)
        }
    }

    func removeAllDelegates() {
        self.delegates.removeAll()
        self.retainedTasks.removeAll()
    }
}

// MARK: Receivers
extension SocketTasks {

    func getReceivers() -> [ObjectIdentifier: Bool] {
        receivers
    }

    func updateReceivers(_ receivers: [ObjectIdentifier: Bool]) {
        for (taskId, receiver) in receivers {
            self.receivers[taskId] = receiver
        }
    }

    func removeReceivers(_ webSocketTasks: [any LiveQueryWebSocketTask]) {
        for webSocketTask in webSocketTasks {
            self.receivers.removeValue(forKey: ObjectIdentifier(webSocketTask))
        }
    }

    func removeAllReceivers() {
        self.receivers.removeAll()
    }
}

#endif
