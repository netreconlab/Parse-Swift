//
//  LiveQuerySocketDelegate.swift
//  ParseSwift
//
//  Created by Corey Baker on 1/4/21.
//  Copyright © 2021 Network Reconnaissance Lab. All rights reserved.
//
#if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

protocol LiveQuerySocketDelegate: NSObjectProtocol, Sendable {
    func status(_ status: LiveQuerySocket.Status,
                from task: URLSessionWebSocketTask,
                closeCode: URLSessionWebSocketTask.CloseCode?,
                reason: Data?) async
    func close() async
    func removeAllSubscriptions() async
    func receivedError(_ error: Error, from task: URLSessionWebSocketTask)
    func receivedUnsupported(_ data: Data?, socketMessage: URLSessionWebSocketTask.Message?)
    func received(challenge: URLAuthenticationChallenge,
                  completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void)
    func received(_ data: Data, from task: URLSessionWebSocketTask) async
    #if !os(watchOS)
    func received(_ metrics: URLSessionTaskTransactionMetrics)
    #endif
}
#endif
