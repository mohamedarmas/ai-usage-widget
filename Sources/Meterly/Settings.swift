import SwiftUI
import AppKit
import ServiceManagement

enum WidgetStyle: String, CaseIterable, Identifiable {
    case circle, bar, percent
    var id: String { rawValue }
    var label: String { ["circle": "Circle", "bar": "Progress bar", "percent": "Percentage only"][rawValue]! }
}
enum Theme: String, CaseIterable, Identifiable { case system, light, dark; var id: String { rawValue } }
enum SizeOption: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var scale: CGFloat { self == .small ? 0.8 : self == .medium ? 1.0 : 1.3 }
}
enum Layout: String, CaseIterable, Identifiable { case horizontal, vertical; var id: String { rawValue } }
enum Visibility: String, CaseIterable, Identifiable {
    case both, claude, codex
    var id: String { rawValue }
    var label: String { self == .both ? "Both" : self == .claude ? "Claude only" : "Codex only" }
}

/// All preferences, persisted to UserDefaults on every change.
@MainActor
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard
    private func str(_ k: String, _ def: String) -> String { d.string(forKey: k) ?? def }

    @Published var sameStyle: Bool { didSet { d.set(sameStyle, forKey: "sameStyle") } }
    @Published var styleClaude: WidgetStyle { didSet { d.set(styleClaude.rawValue, forKey: "styleClaude") } }
    @Published var styleCodex: WidgetStyle { didSet { d.set(styleCodex.rawValue, forKey: "styleCodex") } }
    @Published var theme: Theme { didSet { d.set(theme.rawValue, forKey: "theme"); applyTheme() } }
    @Published var size: SizeOption { didSet { d.set(size.rawValue, forKey: "size") } }
    @Published var fineScale: Double { didSet { d.set(fineScale, forKey: "fineScale") } }
    @Published var opacity: Double { didSet { d.set(opacity, forKey: "opacity") } }
    @Published var accentClaude: Color { didSet { d.set(accentClaude.hex, forKey: "accentClaude") } }
    @Published var accentCodex: Color { didSet { d.set(accentCodex.hex, forKey: "accentCodex") } }
    @Published var warnColor: Color { didSet { d.set(warnColor.hex, forKey: "warnColor") } }
    @Published var criticalColor: Color { didSet { d.set(criticalColor.hex, forKey: "criticalColor") } }
    @Published var warnThreshold: Double { didSet { d.set(warnThreshold, forKey: "warnThreshold") } }
    @Published var criticalThreshold: Double { didSet { d.set(criticalThreshold, forKey: "criticalThreshold") } }
    @Published var showNames: Bool { didSet { d.set(showNames, forKey: "showNames") } }
    @Published var showLabels: Bool { didSet { d.set(showLabels, forKey: "showLabels") } }
    @Published var alwaysOnTop: Bool { didSet { d.set(alwaysOnTop, forKey: "alwaysOnTop") } }
    @Published var layout: Layout { didSet { d.set(layout.rawValue, forKey: "layout") } }
    @Published var visibility: Visibility { didSet { d.set(visibility.rawValue, forKey: "visibility") } }
    @Published var primaryClaude: String { didSet { d.set(primaryClaude, forKey: "primaryClaude") } }
    @Published var primaryCodex: String { didSet { d.set(primaryCodex, forKey: "primaryCodex") } }
    @Published var widgetVisible: Bool { didSet { d.set(widgetVisible, forKey: "widgetVisible") } }
    /// Sample values; never mixed with real data, always labelled "PREVIEW".
    @Published var launchAtLogin: Bool { didSet { d.set(launchAtLogin, forKey: "launchAtLogin"); applyLoginItem() } }
    @Published var previewMode: Bool { didSet { d.set(previewMode, forKey: "previewMode") } }

    init() {
        d.register(defaults: ["sameStyle": true, "opacity": 0.85, "warnThreshold": 30.0, "criticalThreshold": 10.0,
                              "showNames": true, "showLabels": true, "alwaysOnTop": true, "widgetVisible": true,
                              "fineScale": 1.0, "launchAtLogin": true])
        sameStyle = d.bool(forKey: "sameStyle")
        styleClaude = WidgetStyle(rawValue: d.string(forKey: "styleClaude") ?? "") ?? .circle
        styleCodex = WidgetStyle(rawValue: d.string(forKey: "styleCodex") ?? "") ?? .circle
        theme = Theme(rawValue: d.string(forKey: "theme") ?? "") ?? .system
        size = SizeOption(rawValue: d.string(forKey: "size") ?? "") ?? .medium
        fineScale = d.double(forKey: "fineScale")
        opacity = d.double(forKey: "opacity")
        accentClaude = Color(hex: d.string(forKey: "accentClaude") ?? "#D97757")
        accentCodex = Color(hex: d.string(forKey: "accentCodex") ?? "#10A37F")
        warnColor = Color(hex: d.string(forKey: "warnColor") ?? "#F5A623")
        criticalColor = Color(hex: d.string(forKey: "criticalColor") ?? "#E5484D")
        warnThreshold = d.double(forKey: "warnThreshold")
        criticalThreshold = d.double(forKey: "criticalThreshold")
        showNames = d.bool(forKey: "showNames")
        showLabels = d.bool(forKey: "showLabels")
        alwaysOnTop = d.bool(forKey: "alwaysOnTop")
        layout = Layout(rawValue: d.string(forKey: "layout") ?? "") ?? .horizontal
        visibility = Visibility(rawValue: d.string(forKey: "visibility") ?? "") ?? .both
        primaryClaude = d.string(forKey: "primaryClaude") ?? ""
        primaryCodex = d.string(forKey: "primaryCodex") ?? ""
        widgetVisible = d.bool(forKey: "widgetVisible")
        previewMode = d.bool(forKey: "previewMode")
        launchAtLogin = d.bool(forKey: "launchAtLogin")
    }

    var scale: CGFloat { size.scale * fineScale }
    func style(_ p: Provider) -> WidgetStyle { sameStyle ? styleClaude : (p == .claude ? styleClaude : styleCodex) }
    func accent(_ p: Provider) -> Color { p == .claude ? accentClaude : accentCodex }
    func primaryID(_ p: Provider) -> String { p == .claude ? primaryClaude : primaryCodex }
    func setPrimary(_ p: Provider, _ id: String) { if p == .claude { primaryClaude = id } else { primaryCodex = id } }
    func color(remaining: Double, provider: Provider) -> Color {
        remaining <= criticalThreshold ? criticalColor : remaining <= warnThreshold ? warnColor : accent(provider)
    }
    /// Registers/unregisters this app as a macOS login item.
    func applyLoginItem() {
        let svc = SMAppService.mainApp
        if launchAtLogin { if svc.status != .enabled { try? svc.register() } }
        else if svc.status == .enabled { try? svc.unregister() }
    }
    func applyTheme() {
        NSApp.appearance = theme == .system ? nil : NSAppearance(named: theme == .dark ? .darkAqua : .aqua)
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces); if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt64(s, radix: 16) ?? 0x888888
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    var hex: String {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return "#888888" }
        return String(format: "#%02X%02X%02X", Int(c.redComponent * 255), Int(c.greenComponent * 255), Int(c.blueComponent * 255))
    }
}
