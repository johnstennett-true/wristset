import Foundation
import WatchConnectivity

/// Thin WatchConnectivity wrapper. Callbacks are always delivered on the main queue.
final class ConnectivityManager: NSObject, WCSessionDelegate {
    static let shared = ConnectivityManager()

    var onContext: (([String: Any]) -> Void)?
    var onSessionData: ((Data) -> Void)?
    var onActivated: (() -> Void)?

    private override init() { super.init() }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func pushContext(_ context: [String: Any]) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        try? WCSession.default.updateApplicationContext(context)
    }

    /// Queued, guaranteed delivery even if the other device is out of range right now.
    func sendSession(_ data: Data) {
        guard WCSession.isSupported() else { return }
        WCSession.default.transferUserInfo(["session": data])
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        DispatchQueue.main.async {
            self.onActivated?()
            if !session.receivedApplicationContext.isEmpty {
                self.onContext?(session.receivedApplicationContext)
            }
        }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        DispatchQueue.main.async { self.onContext?(applicationContext) }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo["session"] as? Data else { return }
        DispatchQueue.main.async { self.onSessionData?(data) }
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
