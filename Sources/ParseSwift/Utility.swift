//
//  Utility.swift
//  ParseSwift
//
//  Created by Corey Baker on 1/14/23.
//  Copyright © 2023 Network Reconnaissance Lab. All rights reserved.
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct Utility {

    static func updateParseURLSession() {
        if !Parse.configuration.isTestingSDK {
            let configuration = URLSessionConfiguration.default
            configuration.urlCache = URLCache.parse
            configuration.requestCachePolicy = Parse.configuration.requestCachePolicy
            configuration.httpAdditionalHeaders = Parse.configuration.httpAdditionalHeaders
            URLSession.parse = URLSession(
				configuration: configuration,
				delegate: Parse.sessionDelegate,
				delegateQueue: nil
			)
        } else {
			#if !os(Linux) && !os(Android) && !os(Windows) && !os(WASI)
            let session = URLSession.shared
            session.configuration.urlCache = URLCache.parse
            session.configuration.requestCachePolicy = Parse.configuration.requestCachePolicy
            session.configuration.httpAdditionalHeaders = Parse.configuration.httpAdditionalHeaders
            URLSession.parse = session
			#else
			URLSession.parse = URLSession.shared
			#endif
        }
    }

    static func reconnectInterval(_ maxExponent: Int) -> Int {
        // 2^5 - 1 already passes the 30 second cap. A larger exponent only risks overflow:
        // past about 2^550, `Decimal` gives NaN, which turns into a delay of years.
        let exponent = Swift.min(maxExponent, 5)
        let min = NSDecimalNumber(decimal: Swift.min(30, pow(2, exponent) - 1))
        return Int.random(in: 0 ..< Int(truncating: min))
    }

    static func computeDelay(_ seconds: Int) -> TimeInterval? {
        Calendar.current.date(byAdding: .second,
                              value: seconds,
                              to: Date())?.timeIntervalSinceNow
    }

    static func computeDelay(_ delayString: String) -> TimeInterval? {

        guard let seconds = Int(delayString) else {
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "E, d MMM yyyy HH:mm:ss z"
            guard let delayUntil = dateFormatter.date(from: delayString) else {
                return nil
            }
            return delayUntil.timeIntervalSinceNow
        }
        return computeDelay(seconds)
    }

}
