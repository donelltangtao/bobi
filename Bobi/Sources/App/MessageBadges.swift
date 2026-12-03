import AppKit
import ApplicationServices
import Combine

/// Unread counts of WeChat, DingTalk and the other chat apps, read from the badges on their
/// Dock icons through Accessibility (the permission Bobi already asks for other features).
/// Only the number is read, never a message. Nothing leaves the Mac.
///
/// The badge exists only while the app runs and its "Badge app icon" notification setting is
/// on; turning banners and sounds off keeps it, which is the setup Settings suggests.
///
/// Read every few seconds while the island is on screen (compact or open), never while hidden.
@MainActor
final class MessageBadges: ObservableObject {
    static let shared = MessageBadges()

    /// Bundle identifier of a watched app (as MessageBadgeEngine.apps names it) → unread count.
    @Published private(set) var counts: [String: Int] = [:]
    @Published private(set) var trusted = AXIsProcessTrusted()

    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var firstRead = true
    private var loggedTrust = false
    private var lastSeen: [String] = []

    // MARK: Settings

    static let enabledKey = "messageBadgesEnabled"
    static let appsKey = "messageBadgeApps"
    static let soundKey = "messageBadgeSound"

    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var sound: Bool { UserDefaults.standard.object(forKey: soundKey) as? Bool ?? true }

    static var watched: Set<String> {
        if let ids = UserDefaults.standard.array(forKey: appsKey) as? [String] { return Set(ids) }
        return Set(MessageBadgeEngine.apps.filter(\.onByDefault).map(\.id))
    }

    static func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: enabledKey)
        shared.update()
    }

    static func setSound(_ on: Bool) { UserDefaults.standard.set(on, forKey: soundKey) }

    static func setWatched(_ ids: Set<String>) {
        UserDefaults.standard.set(Array(ids).sorted(), forKey: appsKey)
        shared.read()
    }

    /// The chat apps installed on this Mac, for Settings.
    static var installedApps: [MessageApp] {
        MessageBadgeEngine.apps.filter { app in
            ([app.id] + app.aliases).contains { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
                || NSWorkspace.shared.runningApplications.contains { ($0.bundleIdentifier).map(app.matches) ?? false }
        }
    }

    private init() {}

    func start() {
        AppState.shared.$mode
            .map { $0 != .hidden }
            .removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.update() } }
            .store(in: &cancellables)
        update()
    }

    /// Asks macOS for Accessibility (the system sheet), then keeps checking until it is on.
    func requestTrust() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        trusted = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        update()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: Reading

    private func update() {
        let visible = AppState.shared.mode != .hidden
        guard Self.enabled, visible else {
            timer?.invalidate()
            timer = nil
            if !Self.enabled, !counts.isEmpty { counts = [:] }
            return
        }
        read()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 3, repeats: true) { _ in
            MainActor.assumeIsolated { MessageBadges.shared.read() }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// One pass over the Dock's icons.
    func read() {
        let wasTrusted = trusted
        trusted = AXIsProcessTrusted()
        if trusted != wasTrusted || !loggedTrust {
            loggedTrust = true
            appendAppLog("messages.log", "accessibility \(trusted ? "on" : "off")")
        }
        guard Self.enabled, trusted,
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else {
            if !counts.isEmpty { counts = [:] }
            return
        }
        let watched = Self.watched
        var fresh: [String: Int] = [:]
        let root = AXUIElementCreateApplication(dock.processIdentifier)
        var seen: [String] = []   // every badged Dock icon, for the log
        for list in Self.children(of: root) {
            for item in Self.children(of: list) {
                if let b = Self.string(item, "AXStatusLabel"), !b.isEmpty {
                    let id = Self.url(item).flatMap { Bundle(url: $0)?.bundleIdentifier } ?? (Self.string(item, kAXTitleAttribute as String) ?? "?")
                    seen.append("\(id)=\(b)")
                }
                guard let badge = Self.string(item, "AXStatusLabel"),
                      let n = MessageBadgeEngine.count(fromBadge: badge),
                      let url = Self.url(item),
                      let bundleId = Bundle(url: url)?.bundleIdentifier,
                      let app = MessageBadgeEngine.app(for: bundleId),
                      watched.contains(app.id) else { continue }
                fresh[app.id, default: 0] += n
            }
        }
        if seen.sorted() != lastSeen {
            lastSeen = seen.sorted()
            appendAppLog("messages.log", "dock badges: " + (lastSeen.isEmpty ? "none" : lastSeen.joined(separator: " ")))
        }
        guard fresh != counts || firstRead else { return }
        appendAppLog("messages.log", "unread " + fresh.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " "))
        let newer = MessageBadgeEngine.increased(from: counts, to: fresh)
        counts = fresh
        // No sound for what was already waiting when Bobi started.
        if !firstRead, !newer.isEmpty, Self.sound { SoundEngine.shared.play("pop") }
        firstRead = false
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private static func url(_ element: AXUIElement) -> URL? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXURLAttribute as CFString, &value) == .success else { return nil }
        if let u = value as? URL { return u }
        if let s = value as? String { return URL(string: s) }
        return nil
    }

    // MARK: What the island shows

    var summary: (total: Int, top: String?) { MessageBadgeEngine.summary(counts) }

    /// The watched apps with unread messages, most first.
    var unreadApps: [(app: MessageApp, count: Int)] {
        counts.compactMap { id, n in MessageBadgeEngine.apps.first { $0.id == id }.map { ($0, n) } }
            .filter { $0.1 > 0 }
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.name < $1.0.name }
    }

    static func displayName(_ app: MessageApp) -> String {
        switch app.id {
        case "com.tencent.xinWeChat": return String(localized: "messages.wechat", defaultValue: "WeChat")
        case "com.dingtalk.mac": return String(localized: "messages.dingtalk", defaultValue: "DingTalk")
        case "com.tencent.WeWorkMac": return String(localized: "messages.wecom", defaultValue: "WeCom")
        case "com.bytedance.lark.Feishu": return String(localized: "messages.feishu", defaultValue: "Feishu")
        default: return app.name
        }
    }

    func open(_ app: MessageApp) {
        let running = NSWorkspace.shared.runningApplications.first { ($0.bundleIdentifier).map(app.matches) ?? false }
        if let running {
            running.activate()
            if let url = running.bundleURL {
                NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
            }
            return
        }
        for id in [app.id] + app.aliases {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
                return
            }
        }
    }
}
