import Foundation

let supportDir: URL = {
    let d = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/AIUsageWidget", isDirectory: true)
    try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}()

// MARK: - Claude (status-line rate_limits snapshot written by claude-bridge)

@MainActor
final class ClaudeSource {
    let state: ProviderState
    private var watcher: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private var timer: Timer?
    var snapshotURL: URL { supportDir.appendingPathComponent("claude-rate-limits.json") }

    init(state: ProviderState) { self.state = state }

    func start() {
        load()
        fd = open(supportDir.path, O_EVTONLY)
        if fd >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
            src.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.load() } }
            src.resume()
            watcher = src
        }
        // Cheap safety net (file events are primary).
        timer = Timer.scheduledTimer(withTimeInterval: 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.load() }
        }
    }

    func load() {
        guard let data = try? Data(contentsOf: snapshotURL) else {
            state.snapshot = nil
            state.issue = ClaudeBridge.isInstalled
                ? .waiting
                : .unavailable("Claude bridge not installed. Use Settings ▸ Data ▸ Install Claude bridge.")
            return
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ts = obj["observed_at"] as? Double,
              let limits = obj["rate_limits"] as? [String: Any] else {
            state.issue = .unavailable("Snapshot file is unreadable.")
            return
        }
        var windows: [LimitWindow] = []
        var credits: [String] = []
        if let sp = limits["spend_limit"] as? [String: Any], let used = (sp["used_usd"] as? NSNumber)?.doubleValue {
            let lim = (sp["limit_usd"] as? NSNumber).map { String(format: " of $%.2f", $0.doubleValue) } ?? ""
            credits.append(String(format: "Spend: $%.2f", used) + lim + ((sp["period"] as? String).map { " (\($0))" } ?? ""))
        }
        let order = ["five_hour", "seven_day", "seven_day_opus", "seven_day_sonnet", "spend_limit"]
        for key in limits.keys.sorted(by: { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }) {
            guard let w = limits[key] as? [String: Any], let used = (w["used_percentage"] as? NSNumber)?.doubleValue else { continue }
            let reset = (w["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            let name: String
            switch key {
            case "five_hour": name = "5-hour"
            case "seven_day": name = "Weekly"
            case "spend_limit": name = "Spend limit" + ((w["period"] as? String).map { " (\($0))" } ?? "")
            default: name = key.replacingOccurrences(of: "_", with: " ").capitalized
            }
            windows.append(LimitWindow(id: key, name: name, usedPercent: used, resetsAt: reset))
        }
        let snap = ProviderSnapshot(windows: windows, observedAt: Date(timeIntervalSince1970: ts),
                                    detail: "Claude Code status line", credits: credits)
        if snap != state.snapshot { state.snapshot = snap }
        state.issue = windows.isEmpty ? .unavailable("No rate-limit windows reported for this account.") : nil
    }
}

/// Installs/uninstalls the bridge into ~/.claude/settings.json, chaining any existing status line.
enum ClaudeBridge {
    static var settingsURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json") }
    static var bridgePath: String { supportDir.appendingPathComponent("claude-bridge").path }
    static var originalURL: URL { supportDir.appendingPathComponent("original-statusline.json") }

    static func readSettings() -> [String: Any] {
        guard let d = try? Data(contentsOf: settingsURL),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
        return o
    }
    static var isInstalled: Bool {
        ((readSettings()["statusLine"] as? [String: Any])?["command"] as? String)?.contains("AIUsageWidget/claude-bridge") == true
    }

    /// Copies the bundled bridge binary to Application Support so the path stays stable.
    static func deployBinary() {
        guard let src = Bundle.main.url(forAuxiliaryExecutable: "claude-bridge") else { return }
        let dst = URL(fileURLWithPath: bridgePath)
        try? FileManager.default.removeItem(at: dst)
        try? FileManager.default.copyItem(at: src, to: dst)
    }

    static func install() throws {
        deployBinary()
        var s = readSettings()
        if isInstalled { return }
        let backup = settingsURL.deletingLastPathComponent()
            .appendingPathComponent("settings.json.aiusagewidget-backup")
        if FileManager.default.fileExists(atPath: settingsURL.path) {
            try? FileManager.default.removeItem(at: backup)
            try FileManager.default.copyItem(at: settingsURL, to: backup)
        }
        var newLine: [String: Any] = ["type": "command", "command": "'\(bridgePath)'"]
        if let orig = s["statusLine"] as? [String: Any] {
            try JSONSerialization.data(withJSONObject: orig).write(to: originalURL, options: .atomic)
            for k in ["padding", "refreshInterval", "hideVimModeIndicator"] where orig[k] != nil { newLine[k] = orig[k] }
        } else {
            try? FileManager.default.removeItem(at: originalURL)
        }
        s["statusLine"] = newLine
        try JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: settingsURL, options: .atomic)
    }

    static func uninstall() throws {
        var s = readSettings()
        guard isInstalled else { return }
        if let d = try? Data(contentsOf: originalURL), let orig = try? JSONSerialization.jsonObject(with: d) {
            s["statusLine"] = orig
        } else {
            s.removeValue(forKey: "statusLine")
        }
        try JSONSerialization.data(withJSONObject: s, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            .write(to: settingsURL, options: .atomic)
        try? FileManager.default.removeItem(at: originalURL)
    }
}

// MARK: - Codex (codex app-server, account/rateLimits/read + account/rateLimits/updated)

@MainActor
final class CodexSource {
    let state: ProviderState
    private var process: Process?
    private var stdinPipe: Pipe?
    private var buffer = Data()
    private var nextID = 1
    private var initialized = false
    private var pollTimer: Timer?
    private var resetTimer: Timer?
    private var backoff: TimeInterval = 5
    private var restartScheduled = false
    /// Latest per-limit snapshots (sparse updates are merged into these).
    private var limits: [String: [String: Any]] = [:]
    private var planType: String?
    private var resetCreditsAvailable: Int?
    let pollInterval: TimeInterval = 300

    init(state: ProviderState) { self.state = state }

    static func findCodex() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = ["/opt/homebrew/bin/codex", "/usr/local/bin/codex", "\(home)/.local/bin/codex",
                          "\(home)/.npm-global/bin/codex", "\(home)/.volta/bin/codex"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func start() {
        guard process == nil else { return }
        guard let path = Self.findCodex() else {
            state.issue = .unavailable("Codex CLI not found.")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["app-server"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:" + (env["PATH"] ?? "")
        p.environment = env
        let inP = Pipe(), outP = Pipe()
        p.standardInput = inP
        p.standardOutput = outP
        p.standardError = FileHandle.nullDevice   // keep logs (and anything sensitive) out
        outP.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            Task { @MainActor in self?.receive(d) }
        }
        p.terminationHandler = { [weak self] _ in
            Task { @MainActor in self?.processExited() }
        }
        do { try p.run() } catch {
            state.issue = .unavailable("Could not start Codex app-server.")
            scheduleRestart(); return
        }
        process = p; stdinPipe = inP; initialized = false; buffer.removeAll()
        send(["method": "initialize", "id": 0,
              "params": ["clientInfo": ["name": "ai_usage_widget", "title": "AI Usage Widget", "version": "1.0"]]])
    }

    func stop() {
        pollTimer?.invalidate(); resetTimer?.invalidate()
        process?.terminationHandler = nil
        process?.terminate(); process = nil
    }

    func refresh() {
        if process == nil { backoff = 5; start(); return }
        if initialized { read() }
    }

    private func send(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj) else { return }
        try? stdinPipe?.fileHandleForWriting.write(contentsOf: data + Data([0x0A]))
    }

    private func read() {
        nextID += 1
        send(["method": "account/rateLimits/read", "id": nextID])
    }

    private func receive(_ d: Data) {
        if d.isEmpty { return }
        buffer.append(d)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let msg = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            handle(msg)
        }
    }

    private func handle(_ msg: [String: Any]) {
        if let id = msg["id"] as? Int, id == 0 {
            if msg["error"] != nil { state.issue = .unavailable("Codex app-server handshake failed."); return }
            send(["method": "initialized", "params": [:] as [String: Any]])
            initialized = true; backoff = 5
            read()
            pollTimer?.invalidate()
            pollTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            }
            return
        }
        if msg["id"] != nil {
            if let err = msg["error"] as? [String: Any] {
                let m = (err["message"] as? String ?? "").lowercased()
                if m.contains("auth") || m.contains("login") || m.contains("sign") || m.contains("api key") {
                    state.issue = .signInRequired
                } else {
                    state.issue = .unavailable("Codex reported an error reading rate limits.")
                }
                return
            }
            if let r = msg["result"] as? [String: Any] { applyRead(r) }
            return
        }
        switch msg["method"] as? String {
        case "account/rateLimits/updated":
            if let p = msg["params"] as? [String: Any], let rl = p["rateLimits"] as? [String: Any] { merge(rl); publish() }
        case "account/updated":
            if let p = msg["params"] as? [String: Any] {
                if p["authMode"] is NSNull { state.issue = .signInRequired }
                if let pt = p["planType"] as? String { planType = pt }
            }
        default: break
        }
    }

    private func applyRead(_ r: [String: Any]) {
        if let by = r["rateLimitsByLimitId"] as? [String: Any], !by.isEmpty {
            limits = [:]
            for (k, v) in by { if let s = v as? [String: Any] { limits[k] = s } }
        } else if let rl = r["rateLimits"] as? [String: Any] {
            limits = [(rl["limitId"] as? String ?? "codex"): rl]
        } else {
            limits = [:]
        }
        if let rc = r["rateLimitResetCredits"] as? [String: Any] { resetCreditsAvailable = (rc["availableCount"] as? NSNumber)?.intValue }
        for s in limits.values { if let pt = s["planType"] as? String { planType = pt } }
        publish()
    }

    /// Sparse update: non-null fields overwrite, nulls do not clear prior values.
    private func merge(_ rl: [String: Any]) {
        let key = rl["limitId"] as? String ?? "codex"
        var cur = limits[key] ?? [:]
        for (k, v) in rl where !(v is NSNull) { cur[k] = v }
        limits[key] = cur
    }

    private func publish() {
        var windows: [LimitWindow] = []
        let keys = limits.keys.sorted { ($0 == "codex" ? 0 : 1, $0) < ($1 == "codex" ? 0 : 1, $1) }
        for key in keys {
            let s = limits[key]!
            let label = (s["limitName"] as? String) ?? (key == "codex" ? nil : key)
            for slot in ["primary", "secondary"] {
                guard let w = s[slot] as? [String: Any], let used = (w["usedPercent"] as? NSNumber)?.doubleValue else { continue }
                let mins = (w["windowDurationMins"] as? NSNumber)?.intValue
                let reset = (w["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                var name = windowName(minutes: mins)
                if let label { name = "\(label) · \(name)" }
                windows.append(LimitWindow(id: "\(key).\(slot)", name: name, usedPercent: used, resetsAt: reset))
            }
        }
        var credits: [String] = []
        for key in keys {
            guard let c = limits[key]?["credits"] as? [String: Any] else { continue }
            let prefix = key == "codex" ? "" : "\(key): "
            if (c["unlimited"] as? Bool) == true { credits.append(prefix + "Credits: unlimited") }
            else if let b = c["balance"] as? String, let v = Double(b) {
                let f = NumberFormatter(); f.numberStyle = .decimal; f.maximumFractionDigits = 2
                credits.append(prefix + "Credits balance: " + (f.string(from: NSNumber(value: v)) ?? b))
            } else if (c["hasCredits"] as? Bool) == false { credits.append(prefix + "Credits: none") }
        }
        if let n = resetCreditsAvailable { credits.append("Rate-limit reset credits available: \(n)") }
        state.snapshot = ProviderSnapshot(windows: windows, observedAt: .now,
                                          detail: planType.map { "Codex app-server · \($0) plan" } ?? "Codex app-server",
                                          credits: credits)
        state.issue = windows.isEmpty ? .unavailable("No rate-limit windows reported for this account.") : nil
        scheduleResetCheck(windows)
    }

    /// Re-read right after the soonest reset so the widget verifies fresh data.
    private func scheduleResetCheck(_ ws: [LimitWindow]) {
        resetTimer?.invalidate()
        guard let next = ws.compactMap(\.resetsAt).filter({ $0 > .now }).min() else { return }
        resetTimer = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSinceNow + 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.read() }
        }
    }

    private func processExited() {
        process = nil; initialized = false; pollTimer?.invalidate()
        if state.snapshot == nil { state.issue = .unavailable("Codex app-server stopped. Retrying…") }
        else { state.issue = .unavailable("Connection lost. Showing last observed values.") }
        scheduleRestart()
    }

    private func scheduleRestart() {
        guard !restartScheduled else { return }
        restartScheduled = true
        let delay = backoff
        backoff = min(backoff * 2, 600)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated { self?.restartScheduled = false; self?.start() }
        }
    }
}
