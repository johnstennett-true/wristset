import Foundation
import Security
import UIKit

/// Shares a copy of the user's data with AI agents through the Wristset server (see server/README.md).
///
/// Off until the user turns it on. The server knows this phone only by a random token kept in the keychain,
/// and turning sharing off deletes everything it holds.
@MainActor
final class AgentAccess: ObservableObject {
    struct Code: Equatable {
        /// Typed on the server's sign-in page to connect one agent.
        var value: String
        var expires: Date
    }

    /// Nil when this build has no server, which hides the feature.
    nonisolated static let host: String? = {
        let host = Bundle.main.object(forInfoDictionaryKey: "AgentServerHost") as? String ?? ""
        return host.isEmpty ? nil : host
    }()

    /// The address to add in Claude or another agent.
    nonisolated static var serverURL: String { "https://\(host ?? "")/mcp" }

    @Published private(set) var isOn: Bool
    @Published private(set) var isBusy = false
    @Published private(set) var code: Code?
    @Published private(set) var lastSent: Date?
    @Published private(set) var problem: String?
    /// Food and body weight stay out unless the user adds them.
    @Published var sharesFood: Bool {
        didSet {
            guard sharesFood != oldValue else { return }
            UserDefaults.standard.set(sharesFood, forKey: Self.foodKey)
            Task { await update() }
        }
    }

    private static let onKey = "agentAccessOn"
    private static let foodKey = "agentAccessSharesFood"

    private let makeExport: @MainActor (_ sharesFood: Bool) -> AgentExport
    private var sent: AgentExport?
    private var isSending = false
    private var changedWhileSending = false
    private var background = UIBackgroundTaskIdentifier.invalid

    init(makeExport: @escaping @MainActor (_ sharesFood: Bool) -> AgentExport) {
        self.makeExport = makeExport
        isOn = UserDefaults.standard.bool(forKey: Self.onKey) && Keychain.token != nil
        sharesFood = UserDefaults.standard.bool(forKey: Self.foodKey)
    }

    // MARK: On and off

    func turnOn() async {
        isBusy = true
        defer { isBusy = false }
        problem = nil
        do {
            // A copy left from before has to go first, or it would be out of reach.
            try await deleteServerCopy()
            let reply = try await request("POST", "phone", token: nil)
            guard reply.status == 201,
                  let token = try JSONDecoder().decode([String: String].self, from: reply.body)["token"]
            else { throw URLError(.badServerResponse) }
            guard Keychain.save(token) else {
                problem = "Couldn't save the key for sharing on this iPhone."
                return
            }
            setOn(true)
        } catch {
            problem = "Couldn't reach the server. Check your connection and try again."
            return
        }
        await update()
    }

    func turnOff() async {
        isBusy = true
        defer { isBusy = false }
        setOn(false)
        do {
            try await deleteServerCopy()
            problem = nil
        } catch {
            problem = "Sharing is off, but the server couldn't be reached to delete its copy. Wristset will try again when you open it."
        }
    }

    private func setOn(_ on: Bool) {
        isOn = on
        UserDefaults.standard.set(on, forKey: Self.onKey)
        code = nil
        sent = nil
        lastSent = nil
    }

    /// The token is kept until the server confirms, so this can be tried again.
    private func deleteServerCopy() async throws {
        guard let token = Keychain.token else { return }
        let reply = try await request("DELETE", "phone", token: token)
        // 401 means the server has already forgotten this phone.
        guard [204, 401].contains(reply.status) else { throw URLError(.badServerResponse) }
        // Sharing may have been turned on again while this was waiting.
        if Keychain.token == token { Keychain.save(nil) }
    }

    // MARK: Sending

    /// Sends a new copy if something changed. Called after every change and when the app opens or closes.
    func update() async {
        guard Self.host != nil else { return }
        guard !isSending else {
            changedWhileSending = true
            return
        }
        isSending = true
        // Lets the upload finish if the user leaves the app right after logging something.
        background = UIApplication.shared.beginBackgroundTask { [weak self] in self?.endBackgroundTask() }
        defer {
            isSending = false
            endBackgroundTask()
        }
        repeat {
            changedWhileSending = false
            if isOn {
                await send()
            } else if !isBusy, Keychain.token != nil, (try? await deleteServerCopy()) != nil {
                // Finishes turning off after a failed try, or after the app was deleted and installed again.
                problem = nil
            }
        } while changedWhileSending
    }

    private func endBackgroundTask() {
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    private func send() async {
        guard let token = Keychain.token else { return }
        var export = makeExport(sharesFood)
        let now = export.exportedAt
        // Compare without the time, so opening the app doesn't send the same thing again within the hour.
        export.exportedAt = .distantPast
        if export == sent, let lastSent, now.timeIntervalSince(lastSent) < 3600 { return }
        let content = export
        export.exportedAt = now
        do {
            let reply = try await request("PUT", "phone/data", token: token, body: try export.encoded())
            // Sharing may have been turned off, or off and on again, in the meantime.
            guard isOn, token == Keychain.token else { return }
            switch reply.status {
            case 204:
                sent = content
                lastSent = now
                problem = nil
            case 401:
                Keychain.save(nil)
                setOn(false)
                problem = "The server no longer has your data, so sharing is off. Turn it on and connect your agents again."
            default:
                throw URLError(.badServerResponse)
            }
        } catch {
            problem = "The latest changes haven't been sent. Wristset will try again."
        }
    }

    // MARK: Connecting an agent

    func getCode() async {
        guard let token = Keychain.token else { return }
        struct Reply: Decodable {
            var code: String
            var expiresInSeconds: Double
        }
        isBusy = true
        defer { isBusy = false }
        do {
            let reply = try await request("POST", "phone/code", token: token)
            guard reply.status == 200 else { throw URLError(.badServerResponse) }
            let new = try JSONDecoder().decode(Reply.self, from: reply.body)
            guard isOn else { return }
            code = Code(value: "\(new.code.prefix(4))-\(new.code.dropFirst(4))",
                        expires: Date(timeIntervalSinceNow: new.expiresInSeconds))
            problem = nil
        } catch {
            problem = "Couldn't get a code. Check your connection and try again."
        }
    }

    private func request(_ method: String, _ path: String, token: String?,
                         body: Data? = nil) async throws -> (status: Int, body: Data) {
        guard let host = Self.host, let url = URL(string: "https://\(host)/\(path)") else { throw URLError(.badURL) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        request.httpBody = body
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}

/// This phone's token for the server. Moves to a new iPhone with an encrypted backup, but never through iCloud Keychain.
private enum Keychain {
    private static let item: [CFString: Any] = [
        kSecClass: kSecClassGenericPassword,
        kSecAttrService: "net.truelabsllc.wristset.agents",
        kSecAttrAccount: "phone",
    ]

    static var token: String? {
        var query = item
        query[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Nil removes it.
    @discardableResult
    static func save(_ token: String?) -> Bool {
        SecItemDelete(item as CFDictionary)
        guard let token else { return true }
        var query = item
        query[kSecValueData] = Data(token.utf8)
        // Readable while locked, because a workout finished on the Watch can wake the app in the background.
        query[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }
}
