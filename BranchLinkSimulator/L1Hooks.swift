import Foundation
import UIKit
import BranchSDK

/// Debug only, for the SDK repos' L1 wire tests, which drive this app with simctl and read
/// Documents/branchlogs.txt. The file holds the lines the SDK TestBed writes: each /v3/deeplink and
/// /v3/events/open request and its response, getLatestReferringParams after each response, and the
/// lifecycle markers the tests check a delivery against. Each launch starts a new file. The release
/// build does nothing.
enum L1Hooks {
#if DEBUG
    private static let lock = NSLock()
    private static var observers: [NSObjectProtocol] = []
    private static let logURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("branchlogs.txt")
#endif

    /// Starts a new log, has `config` trace each request into it, and applies the testAttributionLevel
    /// default, FULL, REDUCED, MINIMAL or NONE, from a launch argument or `defaults write`.
    static func configure(_ config: BranchConfiguration) {
#if DEBUG
        try? FileManager.default.removeItem(at: logURL)
        config.requestTracingCallback = { _, request, response, _, requestServiceURL in
            write("[BranchLog] Got \(requestServiceURL ?? "") Request: \(json(request ?? [:]))\n")
            if let response = response {
                write("[BranchLog] Got Response for request (\(requestServiceURL ?? "")): \((response as NSDictionary).description)\n")
                logLatestReferringParams()
            }
        }
        if let name = UserDefaults.standard.string(forKey: "testAttributionLevel")?.uppercased(),
           ["FULL", "REDUCED", "MINIMAL", "NONE"].contains(name) {
            config.attributionLevel = BranchAttributionLevel(rawValue: name)
        }
        let markers: [(Notification.Name, String)] = [
            (UIApplication.didBecomeActiveNotification, "applicationDidBecomeActive"),
            (UIApplication.willResignActiveNotification, "applicationWillResignActive"),
            (UIApplication.didEnterBackgroundNotification, "applicationDidEnterBackground"),
        ]
        observers = markers.map { name, marker in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                self.marker(marker)
                if name == UIApplication.didBecomeActiveNotification {
                    logLatestReferringParams()
                } else if name == UIApplication.didEnterBackgroundNotification {
                    // After every observer of the notification, the SDK's included, as the TestBed does.
                    DispatchQueue.main.async { DispatchQueue.main.async { logLatestReferringParams() } }
                }
            }
        }
#endif
    }

    /// Writes the lifecycle marker `name`, such as openURL.
    static func marker(_ name: String) {
#if DEBUG
        write("\n[TestBedLifecycle] \(name)\n")
#endif
    }

#if DEBUG
    private static func logLatestReferringParams() {
        let params = Branch.sharedInstance()?.getLatestReferringParams() ?? [:]
        write("\n[TestBedLifecycle] latestReferringParams \(json(params, options: .sortedKeys))\n")
    }

    private static func json(_ object: Any, options: JSONSerialization.WritingOptions = []) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: options) else { return "{}" }
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    private static func write(_ text: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let data = text.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile()
        } else {
            try? data.write(to: logURL)
        }
    }
#endif
}
