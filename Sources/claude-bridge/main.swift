// claude-bridge: a Claude Code status-line command.
// Reads the status-line JSON from stdin, stores ONLY `rate_limits` (account-level
// allowance) plus an observation timestamp, then forwards stdin to the user's
// original status-line command (if any) so its output is unchanged.
import Foundation

let input = FileHandle.standardInput.readDataToEndOfFile()
let fm = FileManager.default
let dir = fm.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/AIUsageWidget", isDirectory: true)
try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

if let obj = try? JSONSerialization.jsonObject(with: input) as? [String: Any],
   let limits = obj["rate_limits"] as? [String: Any], !limits.isEmpty {
    var keep: [String: Any] = [:]
    for (k, v) in limits {
        guard let w = v as? [String: Any], let used = w["used_percentage"] as? NSNumber else { continue }
        var out: [String: Any] = ["used_percentage": used]
        if let r = w["resets_at"] as? NSNumber { out["resets_at"] = r }
        if let p = w["period"] as? String { out["period"] = p }
        for k in ["used_usd", "limit_usd"] { if let n = w[k] as? NSNumber { out[k] = n } }
        keep[k] = out
    }
    if !keep.isEmpty {
        let snap: [String: Any] = ["observed_at": Date().timeIntervalSince1970, "rate_limits": keep]
        if let data = try? JSONSerialization.data(withJSONObject: snap) {
            try? data.write(to: dir.appendingPathComponent("claude-rate-limits.json"), options: .atomic)
        }
    }
}

// Chain to the original status line, preserving its behaviour.
let origURL = dir.appendingPathComponent("original-statusline.json")
if let d = try? Data(contentsOf: origURL),
   let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
   let cmd = o["command"] as? String, !cmd.isEmpty {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/sh")
    p.arguments = ["-c", cmd]
    let inPipe = Pipe()
    p.standardInput = inPipe
    p.standardOutput = FileHandle.standardOutput
    p.standardError = FileHandle.standardError
    do {
        try p.run()
        inPipe.fileHandleForWriting.write(input)
        try? inPipe.fileHandleForWriting.close()
        p.waitUntilExit()
        exit(p.terminationStatus)
    } catch { exit(0) }
}
