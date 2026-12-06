import Foundation
import Security

/// Store settings, read from the bundled `LicenseConfig.json` (copied from `Config/` at build time).
enum LicenseConfig {
    private static let json: [String: Any] = {
        guard let u = Bundle.main.url(forResource: "LicenseConfig", withExtension: "json"),
              let d = try? Data(contentsOf: u),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }()
    /// Lemon Squeezy store / product IDs. 0 = don't check (development only).
    static let storeID = (json["storeID"] as? Int) ?? 0
    static let productID = (json["productID"] as? Int) ?? 0
    static let checkoutURL = URL(string: (json["checkoutURL"] as? String) ?? "") ?? URL(string: "https://lemonsqueezy.com")!
    static let minimumPrice = (json["minimumPrice"] as? String) ?? "$4.99"
    /// Trial length in days the app is actually used (not calendar days).
    static let trialDays = (json["trialDays"] as? Int) ?? 30
    /// Re-validate a license online this often.
    static let revalidateEvery: TimeInterval = 7 * 86400
    /// Keep working offline this long after the last successful validation.
    static let offlineGrace: TimeInterval = 30 * 86400
}

/// Minimal Keychain storage so the trial start / license survive app reinstall and defaults reset.
enum Keychain {
    static let service = "local.aiusagewidget.license"
    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func set(_ key: String, _ value: String?) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
        guard let value else { return }
        var add = q; add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}

@MainActor
final class LicenseManager: ObservableObject {
    enum State: Equatable {
        case trial(daysLeft: Int)
        case trialExpired
        case licensed
    }
    @Published private(set) var state: State = .trialExpired
    @Published var busy = false
    @Published var message = ""

    private(set) var licenseKey: String? = Keychain.get("licenseKey")
    private var instanceID: String? = Keychain.get("instanceID")
    private var lastValidated: Date? = Keychain.get("lastValidated").flatMap(Double.init).map(Date.init(timeIntervalSince1970:))

    var isUnlocked: Bool { if case .trialExpired = state { return false }; return true }
    var maskedKey: String { licenseKey.map { "••••-" + String($0.suffix(6)) } ?? "" }

    init() {
        if Keychain.get("trialStart") == nil { Keychain.set("trialStart", String(Date().timeIntervalSince1970)) }
        recordUse()
        recompute()
        Task { await revalidateIfNeeded() }
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recordUse(); self?.recompute(); await self?.revalidateIfNeeded() }
        }
    }

    /// Number of distinct days the app has run during the trial.
    var usedDays: Int { Keychain.get("usedDays").flatMap(Int.init) ?? 0 }

    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    /// Counts today as a "day of use" the first time the app runs on that day.
    func recordUse() {
        guard licenseKey == nil else { return }
        let today = Self.dayFmt.string(from: .now)
        guard Keychain.get("lastUseDay") != today else { return }
        Keychain.set("lastUseDay", today)
        Keychain.set("usedDays", String(usedDays + 1))
    }

    func recompute() {
        if licenseKey != nil, instanceID != nil, let lv = lastValidated, Date().timeIntervalSince(lv) < LicenseConfig.offlineGrace {
            state = .licensed; return
        }
        // Today counts as used, so the trial ends after `trialDays` full days of use.
        let left = LicenseConfig.trialDays - usedDays + 1
        state = left > 0 ? .trial(daysLeft: min(left, LicenseConfig.trialDays)) : .trialExpired
    }

    // MARK: Lemon Squeezy License API (no secret API key needed)

    private func post(_ path: String, _ form: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: "https://api.lemonsqueezy.com/v1/licenses/\(path)")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        req.httpBody = form.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
            .joined(separator: "&").data(using: .utf8)
        req.timeoutInterval = 20
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    /// Ensures the key belongs to this product (stops keys from other Lemon Squeezy stores working).
    private func matchesProduct(_ r: [String: Any]) -> Bool {
        let meta = r["meta"] as? [String: Any] ?? [:]
        let store = (meta["store_id"] as? NSNumber)?.intValue, product = (meta["product_id"] as? NSNumber)?.intValue
        return (LicenseConfig.storeID == 0 || store == LicenseConfig.storeID)
            && (LicenseConfig.productID == 0 || product == LicenseConfig.productID)
    }

    func activate(_ rawKey: String) async {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        busy = true; defer { busy = false }
        do {
            let r = try await post("activate", ["license_key": key, "instance_name": Host.current().localizedName ?? "Mac"])
            guard (r["activated"] as? Bool) == true,
                  let inst = (r["instance"] as? [String: Any])?["id"] as? String else {
                message = (r["error"] as? String) ?? "Activation failed."
                return
            }
            guard matchesProduct(r) else {
                message = "This license key is not for AI Usage Widget."
                _ = try? await post("deactivate", ["license_key": key, "instance_id": inst])
                return
            }
            save(key: key, instance: inst, validated: .now)
            message = "Activated. Thank you for your support!"
        } catch {
            message = "Couldn't reach the license server. Check your connection and try again."
        }
    }

    func deactivate() async {
        guard let key = licenseKey, let inst = instanceID else { return }
        busy = true; defer { busy = false }
        _ = try? await post("deactivate", ["license_key": key, "instance_id": inst])
        save(key: nil, instance: nil, validated: nil)
        message = "License removed from this Mac. You can activate it on another Mac."
    }

    func revalidateIfNeeded(force: Bool = false) async {
        guard let key = licenseKey, let inst = instanceID else { return }
        if !force, let lv = lastValidated, Date().timeIntervalSince(lv) < LicenseConfig.revalidateEvery { return }
        guard let r = try? await post("validate", ["license_key": key, "instance_id": inst]) else {
            recompute(); return   // offline: grace period applies
        }
        let status = (r["license_key"] as? [String: Any])?["status"] as? String
        if (r["valid"] as? Bool) == true, matchesProduct(r), status != "expired", status != "disabled" {
            lastValidated = .now; Keychain.set("lastValidated", String(Date().timeIntervalSince1970))
        } else {
            save(key: nil, instance: nil, validated: nil)
            message = "Your license is no longer valid (\(status ?? (r["error"] as? String) ?? "unknown"))."
        }
        recompute()
    }

    private func save(key: String?, instance: String?, validated: Date?) {
        licenseKey = key; instanceID = instance; lastValidated = validated
        Keychain.set("licenseKey", key); Keychain.set("instanceID", instance)
        Keychain.set("lastValidated", validated.map { String($0.timeIntervalSince1970) })
        recompute()
    }
}
