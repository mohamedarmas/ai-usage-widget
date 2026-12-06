import SwiftUI
import AppKit

enum Logos {
    static func load(_ name: String) -> NSImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "svg") else { return nil }
        return NSImage(contentsOf: url)
    }
    static let claude = load("claude")
    static let openaiBlack = load("openai-black")
    static let openaiWhite = load("openai-white")
}

struct LogoView: View {
    let provider: Provider
    let size: CGFloat
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let img = provider == .claude ? Logos.claude : (scheme == .dark ? Logos.openaiWhite : Logos.openaiBlack)
        Group {
            if let img { Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit) }
            else { Text(provider == .claude ? "C" : "O").font(.system(size: size * 0.7, weight: .bold)) }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(provider == .claude ? "Claude logo" : "OpenAI Codex logo")
    }
}

/// What the widget should show for one provider right now.
struct Display {
    var window: LimitWindow?
    var percentText: String
    var fraction: Double?      // nil = unknown (never coerced to 0 or 1)
    var label: String
    var status: String?        // "Waiting for data", "Stale", ...
    var tooltip: String
}

@MainActor
func makeDisplay(_ state: ProviderState, settings: AppSettings, preview: Bool, now: Date) -> (Display, ProviderSnapshot?) {
    let p = state.provider
    let snap: ProviderSnapshot? = preview ? sampleSnapshot(p, now: now) : state.snapshot
    guard let snap, !snap.windows.isEmpty else {
        let issue = state.issue ?? .waiting
        return (Display(window: nil, percentText: "—", fraction: nil, label: issue.text, status: issue.text,
                        tooltip: "\(p.name): \(issue.text). \(issue.detail)"), nil)
    }
    let w = snap.windows.first { $0.id == settings.primaryID(p) } ?? snap.windows[0]
    let observed = "Observed \(relative(snap.observedAt, now: now)) (\(timeFmt.string(from: snap.observedAt)))."
    if !preview && state.needsFreshData(w, now: now) {
        return (Display(window: w, percentText: "—", fraction: nil, label: w.name, status: "Reset — awaiting fresh data",
                        tooltip: "\(p.name) \(w.name) window reset at \(timeFmt.string(from: w.resetsAt!)). Waiting for a new account snapshot before showing the refreshed allowance. Last \(observed.lowercased())"), snap)
    }
    var status: String? = preview ? "PREVIEW · sample data" : nil
    if !preview && state.isStale(now: now) { status = "Stale · \(relative(snap.observedAt, now: now))" }
    let reset = w.resetsAt.map { " Resets in \(countdown(to: $0, now: now)) (\(timeFmt.string(from: $0)))." } ?? " Reset time not reported."
    let tip = "\(p.name) — \(Int(w.remainingPercent.rounded()))% of your account's \(w.name) usage allowance remaining (100% = full allowance, 0% = exhausted).\(reset) \(observed)\(status.map { " [\($0)]" } ?? "")"
    return (Display(window: w, percentText: "\(Int(w.remainingPercent.rounded()))%", fraction: w.remainingPercent / 100,
                    label: "\(w.name) left", status: status, tooltip: tip), snap)
}

func sampleSnapshot(_ p: Provider, now: Date) -> ProviderSnapshot {
    p == .claude
        ? ProviderSnapshot(windows: [LimitWindow(id: "five_hour", name: "5-hour", usedPercent: 28, resetsAt: now + 7400),
                                    LimitWindow(id: "seven_day", name: "Weekly", usedPercent: 63, resetsAt: now + 260_000)],
                           observedAt: now, detail: "PREVIEW sample data")
        : ProviderSnapshot(windows: [LimitWindow(id: "codex.primary", name: "5-hour", usedPercent: 84, resetsAt: now + 3100),
                                    LimitWindow(id: "codex.secondary", name: "Weekly", usedPercent: 41, resetsAt: now + 400_000)],
                           observedAt: now, detail: "PREVIEW sample data")
}

struct ProviderWidget: View {
    @ObservedObject var state: ProviderState
    @EnvironmentObject var settings: AppSettings
    @State private var expanded = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let (disp, snap) = makeDisplay(state, settings: settings, preview: settings.previewMode, now: ctx.date)
            let s = settings.scale
            let p = state.provider
            let color: Color = disp.fraction.map { settings.color(remaining: $0 * 100, provider: p) } ?? .secondary
            VStack(alignment: .leading, spacing: 6 * s) {
                main(disp, color: color, s: s)
                    .opacity(disp.status?.hasPrefix("Stale") == true ? 0.6 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() } }
                    .help(disp.tooltip)
                if expanded { details(snap, disp: disp, now: ctx.date, s: s) }
            }
        }
    }

    @ViewBuilder func main(_ d: Display, color: Color, s: CGFloat) -> some View {
        let p = state.provider
        switch settings.style(p) {
        case .circle:
            VStack(spacing: 4 * s) {
                if settings.showNames { Text(p.name).font(.system(size: 11 * s, weight: .semibold)) }
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.12), lineWidth: 7 * s)
                    if let f = d.fraction {
                        Circle().trim(from: 0, to: f).stroke(color, style: StrokeStyle(lineWidth: 7 * s, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    } else {
                        Circle().stroke(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 2 * s, dash: [3 * s, 4 * s]))
                    }
                    VStack(spacing: 1 * s) {
                        LogoView(provider: p, size: 18 * s)
                        Text(d.percentText).font(.system(size: 17 * s, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                }
                .frame(width: 78 * s, height: 78 * s)
                caption(d, s: s)
            }
            .frame(minWidth: 96 * s)
        case .bar:
            HStack(spacing: 8 * s) {
                LogoView(provider: p, size: 24 * s)
                VStack(alignment: .leading, spacing: 3 * s) {
                    if settings.showNames { Text(p.name).font(.system(size: 11 * s, weight: .semibold)) }
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.12))
                        if let f = d.fraction, f > 0 {
                            GeometryReader { g in Capsule().fill(color).frame(width: max(8 * s, g.size.width * f)) }
                        }
                    }
                    .frame(width: 120 * s, height: 8 * s)
                    caption(d, s: s)
                }
                Text(d.percentText).font(.system(size: 18 * s, weight: .bold, design: .rounded)).monospacedDigit()
                    .frame(minWidth: 48 * s, alignment: .trailing)
            }
        case .percent:
            HStack(spacing: 8 * s) {
                LogoView(provider: p, size: 26 * s)
                VStack(alignment: .leading, spacing: 0) {
                    if settings.showNames { Text(p.name).font(.system(size: 11 * s, weight: .semibold)) }
                    Text(d.percentText).font(.system(size: 30 * s, weight: .bold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(d.fraction == nil ? Color.secondary : color)
                    caption(d, s: s)
                }
            }
        }
    }

    @ViewBuilder func caption(_ d: Display, s: CGFloat) -> some View {
        if let st = d.status {
            Text(st).font(.system(size: 9.5 * s, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
        } else if settings.showLabels {
            Text(d.label).font(.system(size: 9.5 * s)).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    @ViewBuilder func details(_ snap: ProviderSnapshot?, disp: Display, now: Date, s: CGFloat) -> some View {
        let p = state.provider
        VStack(alignment: .leading, spacing: 5 * s) {
            Divider()
            if let snap {
                ForEach(snap.windows) { w in
                    let primary = w.id == disp.window?.id
                    let fresh = settings.previewMode || !state.needsFreshData(w, now: now)
                    HStack(spacing: 6 * s) {
                        Image(systemName: primary ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 10 * s)).foregroundStyle(primary ? settings.accent(p) : .secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("\(w.name): \(fresh ? "\(Int(w.remainingPercent.rounded()))% remaining" : "reset — awaiting fresh data")")
                                .font(.system(size: 10.5 * s, weight: .medium))
                            Text(w.resetsAt.map { "Resets in \(countdown(to: $0, now: now)) · \(timeFmt.string(from: $0))" } ?? "Reset time not reported")
                                .font(.system(size: 9.5 * s)).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { settings.setPrimary(p, w.id) }
                    .help("Click to make this the main percentage")
                }
                Text("Credits").font(.system(size: 10.5 * s, weight: .semibold)).padding(.top, 2 * s)
                if snap.credits.isEmpty {
                    Text("Not reported by \(p == .claude ? "Claude Code" : "Codex") for this account")
                        .font(.system(size: 9.5 * s)).foregroundStyle(.secondary)
                } else {
                    ForEach(snap.credits, id: \.self) { Text($0).font(.system(size: 10 * s)) }
                }
                Text("Observed \(timeFmt.string(from: snap.observedAt)) (\(relative(snap.observedAt, now: now)))\(state.isStale(now: now) && !settings.previewMode ? " · STALE" : "")")
                    .font(.system(size: 9 * s)).foregroundStyle(.secondary)
                if let d = snap.detail { Text("Source: \(d)").font(.system(size: 9 * s)).foregroundStyle(.secondary) }
            }
            if let issue = state.issue, !settings.previewMode {
                Text("\(issue.text): \(issue.detail)").font(.system(size: 9 * s)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Percent = account allowance remaining in that window (not a conversation's context).")
                .font(.system(size: 8.5 * s)).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 200 * s, alignment: .leading)
    }
}

struct WidgetRoot: View {
    @EnvironmentObject var settings: AppSettings
    let claude: ProviderState
    let codex: ProviderState
    var onHide: () -> Void = {}
    var onOpenSettings: () -> Void = {}
    @EnvironmentObject var license: LicenseManager
    @State private var hovering = false

    var body: some View {
        let s = settings.scale
        let items: [ProviderState] = settings.visibility == .both ? [claude, codex]
            : settings.visibility == .claude ? [claude] : [codex]
        let content = ForEach(items, id: \.provider) { ProviderWidget(state: $0) }
        Group {
            if !license.isUnlocked {
                LockedView(onOpenSettings: onOpenSettings)
            } else if settings.layout == .horizontal {
                HStack(alignment: .top, spacing: 16 * s) { content }
            } else {
                VStack(alignment: .leading, spacing: 12 * s) { content }
            }
        }
        .padding(12 * s)
        .background(
            RoundedRectangle(cornerRadius: 16 * s, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(settings.opacity))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16 * s, style: .continuous).strokeBorder(Color.primary.opacity(0.08))
        )
        .overlay(alignment: .topTrailing) {
            if case .trial(let days) = license.state, days <= 7 {
                Text("\(days) free day\(days == 1 ? "" : "s") left").font(.system(size: 8 * s, weight: .bold)).padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Capsule().fill(Color.accentColor.opacity(0.85))).foregroundStyle(.white).padding(5 * s)
                    .onTapGesture { onOpenSettings() }
            } else if settings.previewMode {
                Text("PREVIEW").font(.system(size: 8 * s, weight: .heavy)).padding(.horizontal, 4).padding(.vertical, 1)
                    .background(Capsule().fill(Color.yellow.opacity(0.85))).foregroundStyle(.black).padding(5 * s)
            }
        }
        .overlay(alignment: .topLeading) {
            if hovering {
                Button(action: onHide) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 13 * s))
                        .symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).padding(4 * s)
                .help("Hide widget (show again from the menu-bar icon, or by opening the app again)")
            }
        }
        .onHover { hovering = $0 }
        .fixedSize()
        .padding(6) // room for shadow
    }
}

struct LockedView: View {
    @EnvironmentObject var settings: AppSettings
    var onOpenSettings: () -> Void
    var body: some View {
        let s = settings.scale
        VStack(spacing: 8 * s) {
            HStack(spacing: 10 * s) { LogoView(provider: .claude, size: 22 * s); LogoView(provider: .codex, size: 22 * s) }
            Text("Thanks for trying AI Usage Widget!").font(.system(size: 12 * s, weight: .semibold))
            Text("Your \(LicenseConfig.trialDays) days of free use are over. It's made by an independent developer — pay what you want (from \(LicenseConfig.minimumPrice), once, no subscription) to keep using it.")
                .font(.system(size: 10 * s)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6 * s) {
                Button("Support & Unlock") { NSWorkspace.shared.open(LicenseConfig.checkoutURL) }.buttonStyle(.borderedProminent)
                Button("Enter Key…", action: onOpenSettings)
            }
            .controlSize(s < 0.9 ? .small : .regular)
        }
        .frame(width: 210 * s)
    }
}
