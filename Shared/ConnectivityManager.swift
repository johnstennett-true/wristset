import Foundation
import WatchConnectivity

/// Thin WatchConnectivity wrapper. Callbacks are always delivered on the main queue.
final class ConnectivityManager: NSObject, WCSessionDelegate {
    static let shared = ConnectivityManager()

    var onContext: (([String: Any]) -> Void)?
    /// A copy of the live workout from the other device.
    var onWorkout: ((Data) -> Void)?
    /// The other device became available; time to send it the latest state.
    var onAvailable: (() -> Void)?

    /// The application context is replaced as a whole, so every value is kept here and sent together.
    private var context: [String: Any] = [:]

    private override init() { super.init() }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    private var isActive: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated
    }

    func updateContext(_ values: [String: Any]) {
        context.merge(values) { _, new in new }
        guard isActive else { return }
        try? WCSession.default.updateApplicationContext(context)
    }

    func sendWorkout(_ data: Data, ended: Bool) {
        updateContext(["live": data])
        guard isActive else { return }
        if WCSession.default.isReachable {
            WCSession.default.sendMessage(["live": data], replyHandler: nil, errorHandler: nil)
        }
        // Queued, guaranteed delivery, so a finished workout arrives even if the next one has started.
        if ended { WCSession.default.transferUserInfo(["live": data]) }
    }

    private func receive(_ message: [String: Any]) {
        guard let data = message["live"] as? Data else { return }
        DispatchQueue.main.async { self.onWorkout?(data) }
    }

    private func receiveContext(_ context: [String: Any]) {
        guard !context.isEmpty else { return }
        DispatchQueue.main.async { self.onContext?(context) }
        receive(context)
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        receiveContext(session.receivedApplicationContext)
        DispatchQueue.main.async { self.onAvailable?() }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        DispatchQueue.main.async { self.onAvailable?() }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        receiveContext(applicationContext)
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        receive(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        receive(userInfo)
    }

    #if os(iOS)
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
