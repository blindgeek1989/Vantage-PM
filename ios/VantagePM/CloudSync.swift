import Foundation
import Security
import Observation

/// Supabase project settings. Use the same values as docs/supabase.js
/// (supabase.com/dashboard/project/YOUR_PROJECT/settings/api). The anon key is a
/// public key; row-level security in worker/supabase-setup.sql protects the data.
/// For testing, both can be overridden at launch: -supabaseURL <url> -supabaseAnonKey <key>
enum SupabaseConfig {
    static let projectURL = "https://YOUR_PROJECT_ID.supabase.co"
    static let anonKey = "YOUR_ANON_KEY"

    static var url: URL? {
        let s = UserDefaults.standard.string(forKey: "supabaseURL") ?? projectURL
        return s.contains("YOUR_PROJECT_ID") ? nil : URL(string: s)
    }
    static var key: String? {
        let k = UserDefaults.standard.string(forKey: "supabaseAnonKey") ?? anonKey
        return k == "YOUR_ANON_KEY" ? nil : k
    }
    static var isConfigured: Bool { url != nil && key != nil }
}

/// Stores the signed-in session in the Keychain (never in plain files).
enum Keychain {
    private static let service = "org.blindtech.vantagepm.supabase"

    static func save(_ data: Data, account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(account: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
    }

    static func delete(account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

struct SupabaseSession: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userId: String
    var email: String
}

enum SyncError: LocalizedError {
    case notConfigured, notSignedIn, server(String), confirmEmail

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Cloud sync isn't set up for this copy of VantagePM."
        case .notSignedIn: "Sign in to sync."
        case .server(let m): m
        case .confirmEmail: "Account created. Check your email to confirm it, then sign in."
        }
    }
}

/// Signs in to the same Supabase account as VantagePM on the web and keeps
/// the user_data row in sync with this device. The data format is identical,
/// so changes made on the web show up here and the other way around.
@MainActor
@Observable
final class CloudSync {
    private(set) var session: SupabaseSession?
    private(set) var isBusy = false
    private(set) var lastSynced: Date?
    var lastError: String?
    /// Set on first sign-in when both this device and the cloud have data:
    /// the person chooses which copy to keep.
    var pendingChoice: AppData?

    private weak var store: AppStore?
    private var pushTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    private static let sessionAccount = "session"

    /// updated_at of the cloud row the last time this device matched it.
    private var syncedRemoteStamp: String? {
        get { defaults.string(forKey: "cloudSyncedStamp") }
        set { defaults.set(newValue, forKey: "cloudSyncedStamp") }
    }
    /// True when this device has changes the cloud hasn't received yet.
    private var hasPendingPush: Bool {
        get { defaults.bool(forKey: "cloudPendingPush") }
        set { defaults.set(newValue, forKey: "cloudPendingPush") }
    }

    var isConfigured: Bool { SupabaseConfig.isConfigured }
    var isSignedIn: Bool { session != nil }

    init() {
        if let raw = Keychain.load(account: Self.sessionAccount),
           let s = try? JSONDecoder().decode(SupabaseSession.self, from: raw) {
            session = s
        }
        if let t = defaults.object(forKey: "cloudLastSynced") as? Date { lastSynced = t }
    }

    func attach(_ store: AppStore) {
        self.store = store
        store.onLocalChange = { [weak self] in self?.localDataChanged() }
    }

    // MARK: Account

    func signIn(email: String, password: String) async {
        await run {
            let body = ["email": email, "password": password]
            let json = try await self.authRequest("token?grant_type=password", body: body)
            try self.storeSession(from: json)
            announce("Signed in as \(email).")
            try await self.firstSync()
        }
    }

    func signUp(email: String, password: String) async {
        await run {
            let json = try await self.authRequest("signup", body: ["email": email, "password": password])
            if json["access_token"] == nil { throw SyncError.confirmEmail }
            try self.storeSession(from: json)
            announce("Account created. Signed in as \(email).")
            try await self.firstSync()
        }
    }

    func signOut() async {
        if let s = session, let url = SupabaseConfig.url, let key = SupabaseConfig.key {
            var req = URLRequest(url: url.appendingPathComponent("auth/v1/logout"))
            req.httpMethod = "POST"
            req.setValue(key, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: req)
        }
        pushTask?.cancel()
        session = nil
        Keychain.delete(account: Self.sessionAccount)
        syncedRemoteStamp = nil
        hasPendingPush = false
        lastSynced = nil
        defaults.removeObject(forKey: "cloudLastSynced")
        lastError = nil
        announce("Signed out. Your data stays on this device.")
    }

    // MARK: Sync

    /// After signing in: decide whether to download, upload, or ask.
    private func firstSync() async throws {
        guard let store else { return }
        let row = try await fetchRow()
        if row.data.isEmpty {
            try await push()
        } else if store.data.isEmpty || store.data == row.data || store.isUntouchedSampleData {
            apply(row)
        } else {
            pendingChoice = row.data
            pendingStamp = row.stamp
            announce("Your account already has data. Choose which copy to keep.")
        }
    }

    private var pendingStamp: String?

    /// Answer to the first-sign-in question.
    func resolveChoice(useCloud: Bool) async {
        guard let cloud = pendingChoice else { return }
        pendingChoice = nil
        if useCloud {
            apply(RemoteRow(data: cloud, stamp: pendingStamp))
            announce("Using your cloud data.")
        } else {
            await run { try await self.push() }
            if lastError == nil { announce("Uploaded this device's data to your account.") }
        }
    }

    /// Called when the app opens or comes back to the foreground.
    func refresh() async {
        guard isSignedIn, pendingChoice == nil else { return }
        await run {
            if self.hasPendingPush { try await self.push(); return }
            let row = try await self.fetchRow()
            if row.stamp != self.syncedRemoteStamp, !row.data.isEmpty { self.apply(row) }
            else { self.markSynced(stamp: row.stamp) }
        }
    }

    func syncNow() async {
        guard isSignedIn else { return }
        if hasPendingPush { await run { try await self.push() } } else { await refresh() }
        if lastError == nil { announce("Sync complete.") }
    }

    private func localDataChanged() {
        guard isSignedIn, pendingChoice == nil else { return }
        hasPendingPush = true
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))   // same delay as the web app
            guard !Task.isCancelled, let self else { return }
            await self.run(quiet: true) { try await self.push() }
        }
    }

    private func apply(_ row: RemoteRow) {
        store?.applyRemote(row.data)
        hasPendingPush = false
        markSynced(stamp: row.stamp)
    }

    private func markSynced(stamp: String?) {
        syncedRemoteStamp = stamp
        lastSynced = Date()
        defaults.set(lastSynced, forKey: "cloudLastSynced")
    }

    // MARK: Network

    private struct RemoteRow { var data: AppData; var stamp: String? }

    private func fetchRow() async throws -> RemoteRow {
        let s = try await validSession()
        let (raw, _) = try await rest("user_data?id=eq.\(s.userId)&select=data,updated_at", method: "GET", body: nil, session: s)
        guard let rows = try JSONSerialization.jsonObject(with: raw) as? [[String: Any]], let row = rows.first else {
            throw SyncError.server("Your cloud account has no data row. Run worker/supabase-setup.sql in Supabase.")
        }
        let dataJSON = try JSONSerialization.data(withJSONObject: row["data"] ?? [:])
        let data = (try? JSONDecoder().decode(AppData.self, from: dataJSON)) ?? AppData()
        return RemoteRow(data: data, stamp: row["updated_at"] as? String)
    }

    private func push() async throws {
        guard let store else { return }
        let s = try await validSession()
        let dataObj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(store.data))
        let stamp = ISO.now()
        let body = try JSONSerialization.data(withJSONObject: ["data": dataObj, "updated_at": stamp])
        let (raw, _) = try await rest("user_data?id=eq.\(s.userId)&select=updated_at", method: "PATCH", body: body, session: s,
                                      extraHeaders: ["Prefer": "return=representation"])
        let rows = (try? JSONSerialization.jsonObject(with: raw)) as? [[String: Any]]
        guard let row = rows?.first else {
            throw SyncError.server("Your cloud account has no data row. Run worker/supabase-setup.sql in Supabase.")
        }
        hasPendingPush = false
        markSynced(stamp: row["updated_at"] as? String ?? stamp)
    }

    private func rest(_ path: String, method: String, body: Data?, session s: SupabaseSession,
                      extraHeaders: [String: String] = [:]) async throws -> (Data, HTTPURLResponse) {
        guard let base = SupabaseConfig.url, let key = SupabaseConfig.key else { throw SyncError.notConfigured }
        guard let url = URL(string: base.absoluteString + "/rest/v1/" + path) else { throw SyncError.server("Bad address.") }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.httpBody = body
        req.timeoutInterval = 20
        req.setValue(key, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(s.accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (k, v) in extraHeaders { req.setValue(v, forHTTPHeaderField: k) }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let http = resp as! HTTPURLResponse
        if http.statusCode == 401 {
            session = nil
            Keychain.delete(account: Self.sessionAccount)
            throw SyncError.server("Your sign-in expired. Please sign in again.")
        }
        guard (200..<300).contains(http.statusCode) else { throw SyncError.server(Self.message(from: data, status: http.statusCode)) }
        return (data, http)
    }

    private func authRequest(_ path: String, body: [String: String]) async throws -> [String: Any] {
        guard let base = SupabaseConfig.url, let key = SupabaseConfig.key else { throw SyncError.notConfigured }
        guard let url = URL(string: base.absoluteString + "/auth/v1/" + path) else { throw SyncError.server("Bad address.") }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 20
        req.setValue(key, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw SyncError.server(Self.message(from: data, status: status)) }
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    /// Returns a session whose access token is still valid, refreshing it if needed.
    private func validSession() async throws -> SupabaseSession {
        guard let s = session else { throw SyncError.notSignedIn }
        if s.expiresAt.timeIntervalSinceNow > 60 { return s }
        do {
            let json = try await authRequest("token?grant_type=refresh_token", body: ["refresh_token": s.refreshToken])
            try storeSession(from: json)
            return session!
        } catch {
            session = nil
            Keychain.delete(account: Self.sessionAccount)
            throw SyncError.server("Your sign-in expired. Please sign in again.")
        }
    }

    private func storeSession(from json: [String: Any]) throws {
        guard let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String,
              let user = json["user"] as? [String: Any],
              let id = user["id"] as? String else {
            throw SyncError.server("Unexpected sign-in response.")
        }
        let expires = (json["expires_in"] as? Double) ?? 3600
        let s = SupabaseSession(accessToken: access, refreshToken: refresh,
                                expiresAt: Date().addingTimeInterval(expires),
                                userId: id, email: user["email"] as? String ?? "")
        session = s
        if let raw = try? JSONEncoder().encode(s) { Keychain.save(raw, account: Self.sessionAccount) }
    }

    private static func message(from data: Data, status: Int) -> String {
        if let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for k in ["error_description", "msg", "message", "error"] {
                if let m = j[k] as? String, !m.isEmpty { return m }
            }
        }
        return "The server returned an error (\(status))."
    }

    private func run(quiet: Bool = false, _ work: @MainActor @escaping () async throws -> Void) async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await work()
            lastError = nil
        } catch {
            lastError = (error as? LocalizedError)?.errorDescription ?? "Couldn't reach the server. Check your connection."
            if !quiet { announce(lastError ?? "") }
        }
    }
}
