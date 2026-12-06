import Foundation
import SwiftUI

enum Provider: String, CaseIterable, Identifiable {
    case claude, codex
    var id: String { rawValue }
    var name: String { self == .claude ? "Claude" : "Codex" }
}

/// One provider-reported allowance window. Never averaged with others.
struct LimitWindow: Identifiable, Equatable {
    let id: String          // stable key, e.g. "five_hour", "codex.primary"
    let name: String        // "5-hour", "Weekly", ...
    let usedPercent: Double // as reported (0...100+)
    let resetsAt: Date?
    var remainingPercent: Double { max(0, min(100, 100 - usedPercent)) }
}

struct ProviderSnapshot: Equatable {
    var windows: [LimitWindow]
    var observedAt: Date
    var detail: String? = nil   // e.g. plan type
    var credits: [String] = []  // provider-reported credit/balance lines
}

enum ProviderIssue: Equatable {
    case waiting
    case unavailable(String)
    case signInRequired
    var text: String {
        switch self {
        case .waiting: return "Waiting for data"
        case .unavailable: return "Unavailable"
        case .signInRequired: return "Sign-in required"
        }
    }
    var detail: String {
        switch self {
        case .waiting: return "No account snapshot has been received yet."
        case .unavailable(let m): return m
        case .signInRequired: return "Sign in with the provider's CLI to see account usage."
        }
    }
}

@MainActor
final class ProviderState: ObservableObject {
    let provider: Provider
    @Published var snapshot: ProviderSnapshot?
    @Published var issue: ProviderIssue? = .waiting
    let staleAfter: TimeInterval
    init(_ p: Provider, staleAfter: TimeInterval) { provider = p; self.staleAfter = staleAfter }

    func isStale(now: Date = .now) -> Bool {
        guard let s = snapshot else { return false }
        return issue != nil || now.timeIntervalSince(s.observedAt) > staleAfter
    }
    /// A window whose reset time has passed but no newer observation exists yet.
    func needsFreshData(_ w: LimitWindow, now: Date = .now) -> Bool {
        guard let r = w.resetsAt, let s = snapshot else { return false }
        return now >= r && s.observedAt < r
    }
}

func windowName(minutes: Int?) -> String {
    guard let m = minutes else { return "Usage window" }
    switch m {
    case 300: return "5-hour"
    case 1440: return "Daily"
    case 10080: return "Weekly"
    case 43200...44640: return "Monthly"
    default:
        if m % 1440 == 0 { return "\(m / 1440)-day" }
        if m % 60 == 0 { return "\(m / 60)-hour" }
        return "\(m)-minute"
    }
}

func countdown(to date: Date, now: Date = .now) -> String {
    let s = Int(date.timeIntervalSince(now))
    if s <= 0 { return "now" }
    let d = s / 86400, h = (s % 86400) / 3600, m = (s % 3600) / 60
    if d > 0 { return "\(d)d \(h)h" }
    if h > 0 { return "\(h)h \(m)m" }
    return "\(max(m, 1))m"
}

func relative(_ date: Date, now: Date = .now) -> String {
    let s = Int(now.timeIntervalSince(date))
    if s < 60 { return "just now" }
    if s < 3600 { return "\(s / 60)m ago" }
    if s < 86400 { return "\(s / 3600)h ago" }
    return "\(s / 86400)d ago"
}

let timeFmt: DateFormatter = {
    let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short
    f.doesRelativeDateFormatting = true; return f
}()
