import AppKit
import Combine
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement
import Sparkle
import SwiftUI
import UniformTypeIdentifiers

/// One of the three time buttons. Saved as text, such as "30m" or "2h".
struct Preset: Equatable {
    let value: Int
    let hours: Bool

    static let standard = [Preset(30, hours: false), Preset(1, hours: true), Preset(2, hours: true)]
    static func limit(hours: Bool) -> Int { hours ? 24 : 999 }

    init(_ value: Int, hours: Bool) {
        self.value = min(max(value, 1), Self.limit(hours: hours))
        self.hours = hours
    }

    init?(_ text: String) {
        guard let value = Int(text.dropLast()), let unit = text.last, "mh".contains(unit) else { return nil }
        self.init(value, hours: unit == "h")
    }

    var text: String { "\(value)\(hours ? "h" : "m")" }
    var label: String { "\(value) \(hours ? "hr" : "min")" }
    var minutes: Double { Double(hours ? value * 60 : value) }
}

/// Why Unsleep turned itself off.
enum Block { case battery, lid }

@MainActor
final class Model: ObservableObject {
    /// Bundle ID -> display name.
    @Published private(set) var watched: [String: String]
    /// Listed apps that are unchecked.
    @Published private(set) var unchecked: Set<String>
    /// Set by the power button: ignore checked apps until turned back on.
    @Published private(set) var paused = false
    /// Set while the battery is low or the lid is closed, unless the user turned it back on.
    @Published private(set) var block: Block?
    @Published private(set) var running: Set<String> = []
    /// nil = off, .distantFuture = until turned off.
    @Published private(set) var until: Date?
    /// The chosen duration, and how much of it is left (rounded up).
    @Published private(set) var minutes: Double?
    @Published private(set) var minutesLeft = 0

    // Settings
    @Published var stopOnBattery: Bool { didSet { defaults.set(stopOnBattery, forKey: "stopOnBattery"); checkPower() } }
    @Published var stopOnLid: Bool { didSet { defaults.set(stopOnLid, forKey: "stopOnLid"); checkPower() } }
    @Published var iconOnly: Bool { didSet { defaults.set(iconOnly, forKey: "iconOnly") } }
    /// nil = follow the system.
    @Published var appearance: String? { didSet { defaults.set(appearance, forKey: "appearance") } }
    @Published var presets: [Preset] { didSet { defaults.set(presets.map(\.text), forKey: "presets") } }
    /// What the power button starts when no checked app is open: 1 to 3 = that preset, 0 = always.
    @Published var powerPreset: Int { didSet { defaults.set(powerPreset, forKey: "powerPreset") } }

    @Published var settingsTab = SettingsTab.general
    /// A new version the user has not seen yet, such as "1.7".
    @Published var update: String?

    private let defaults: UserDefaults
    private var lowBattery = false
    private var lidClosed = false
    private var reasons: Set<Block> = []
    private var activity: NSObjectProtocol?
    private var timer: Timer?
    private var subscriptions: Set<AnyCancellable> = []

    /// Checked apps that are open, whether or not paused.
    var openApps: [String] {
        watched.filter { running.contains($0.key) && !unchecked.contains($0.key) }.values.sorted()
    }
    var isAwake: Bool { until != nil || (!paused && block == nil && !openApps.isEmpty) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        watched = defaults.dictionary(forKey: "watched") as? [String: String] ?? [:]
        unchecked = Set(defaults.stringArray(forKey: "unchecked") ?? [])
        stopOnBattery = defaults.object(forKey: "stopOnBattery") as? Bool ?? true
        stopOnLid = defaults.object(forKey: "stopOnLid") as? Bool ?? true
        iconOnly = defaults.bool(forKey: "iconOnly")
        appearance = defaults.string(forKey: "appearance")
        let saved = (defaults.stringArray(forKey: "presets") ?? []).compactMap { Preset($0) }
        presets = saved.count == 3 ? saved : Preset.standard
        powerPreset = min(max(defaults.integer(forKey: "powerPreset"), 0), 3)
        NSWorkspace.shared.publisher(for: \.runningApplications)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)
        // Timers pause while the Mac sleeps, so re-check the deadline on wake.
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &subscriptions)
        refresh()
    }

    func start(minutes: Double) {
        self.minutes = minutes
        until = minutes == .infinity ? .distantFuture : Date().addingTimeInterval(minutes * 60)
        paused = false
        block = nil
        refresh()
    }

    func stop() {
        until = nil
        refresh()
    }

    /// The power button. Off ends the timer and pauses the apps; on resumes them, or starts powerPreset if none is open.
    func togglePower() {
        if isAwake {
            paused = true
            stop()
        } else {
            paused = false
            block = nil
            if openApps.isEmpty { start(minutes: powerPreset == 0 ? .infinity : presets[powerPreset - 1].minutes) } else { refresh() }
        }
    }

    func powerChanged(lowBattery: Bool? = nil, lidClosed: Bool? = nil) {
        self.lowBattery = lowBattery ?? self.lowBattery
        self.lidClosed = lidClosed ?? self.lidClosed
        checkPower()
    }

    /// Turns off only when a reason is added, so the user can turn it back on meanwhile.
    /// The timer ends for good; checked apps resume once the reason is gone.
    private func checkPower() {
        var now: Set<Block> = []
        if stopOnLid && lidClosed { now.insert(.lid) }
        if stopOnBattery && lowBattery { now.insert(.battery) }
        guard now != reasons else { return }
        let added = now.subtracting(reasons).first
        reasons = now
        if added != nil { until = nil }
        // With one reason gone, show the one that is left, unless the user turned it back on.
        block = added ?? (block == nil ? nil : now.first)
        refresh()
    }

    func watch(id: String, name: String) {
        watched[id] = name
        save()
    }

    func unwatch(id: String) {
        watched[id] = nil
        unchecked.remove(id)
        save()
    }

    func toggle(id: String) {
        if unchecked.remove(id) == nil { unchecked.insert(id) }
        save()
    }

    private func save() {
        defaults.set(watched, forKey: "watched")
        defaults.set(unchecked.sorted(), forKey: "unchecked")
        paused = false
        refresh()
    }

    private func refresh() {
        running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        timer?.invalidate()
        timer = nil
        if let deadline = until, deadline <= Date() { until = nil }
        if let until, until != .distantFuture {
            minutesLeft = Int((until.timeIntervalSinceNow / 60).rounded(.up))
            // Fires when the minutes left next change; the last one is the deadline.
            let next = until.addingTimeInterval(-60 * Double(max(minutesLeft - 1, 0)))
            timer = Timer.scheduledTimer(withTimeInterval: next.timeIntervalSinceNow, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        if until == nil { minutes = nil }

        if isAwake, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Unsleep")
        } else if !isAwake, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }
}

extension Color {
    static let brand = Color(red: 1, green: 0x7A / 255, blue: 0x29 / 255)
    static let brandInk = Color(white: 0x1E / 255)
}

/// Reports battery and lid changes to the model for as long as the app runs.
@MainActor
enum PowerMonitor {
    private static var model: Model?

    static func start(_ model: Model) {
        self.model = model
        if let source = IOPSNotificationCreateRunLoopSource({ _ in
            MainActor.assumeIsolated { PowerMonitor.readBattery() }
        }, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        readBattery()

        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        let closed = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, nil, 0)?.takeRetainedValue()
        model.powerChanged(lidClosed: closed as? Bool ?? false)
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), IONotificationPortGetRunLoopSource(port).takeUnretainedValue(), .commonModes)
        var notifier: io_object_t = 0
        IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { _, _, type, argument in
            // kIOPMMessageClamshellStateChange, a C macro Swift cannot import. Bit 0 of the argument = closed.
            // The argument is used, not the current state, as the Mac may only deliver this after it wakes.
            guard type == 0xE003_4100 else { return }
            let closed = Int(bitPattern: argument) & 1 != 0
            MainActor.assumeIsolated { PowerMonitor.model?.powerChanged(lidClosed: closed) }
        }, nil, &notifier)
    }

    private static func readBattery() {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        let low = sources.contains {
            isLow(IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] ?? [:])
        }
        model?.powerChanged(lowBattery: low)
    }

    /// 20% or less and not plugged in. Ignores a UPS or mouse.
    static func isLow(_ source: [String: Any]) -> Bool {
        guard source[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
              source[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue,
              let now = source[kIOPSCurrentCapacityKey] as? Int,
              let full = source[kIOPSMaxCapacityKey] as? Int else { return false }
        return now * 5 <= full
    }
}

/// Light or dark for the window this is in; nil follows the system.
struct WindowAppearance: NSViewRepresentable {
    let name: String?

    final class Probe: NSView {
        var name: String? { didSet { apply() } }
        override func viewDidMoveToWindow() { apply() }
        private func apply() {
            window?.appearance = name.flatMap { NSAppearance(named: $0 == "dark" ? .darkAqua : .aqua) }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.name = name }
}

/// A row of buttons in one grey bar, the selected one orange.
struct Segments: View {
    let labels: [String]
    let isSelected: (Int) -> Bool
    let pick: (Int) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(labels.indices, id: \.self) { index in
                let selected = isSelected(index)
                Button { pick(index) } label: {
                    Text(labels[index]).font(.system(size: 14, weight: .bold))
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(selected ? Color.brand : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(selected ? Color.brandInk : .primary)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }
}

struct Panel: View {
    @ObservedObject var model: Model

    @Environment(\.colorScheme) private var colorScheme
    private let soft = Color.primary.opacity(0.7)
    /// Darker orange on white, for contrast.
    private var accent: Color { colorScheme == .dark ? .brand : Color(red: 0xE0 / 255, green: 0x56 / 255, blue: 0x0A / 255) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            card
            VStack(alignment: .leading, spacing: 4) {
                heading("Time")
                let minutes = model.presets.map(\.minutes) + [.infinity]
                // The first match only: "60 min" and "1 hr" are equal.
                let selected = model.minutes.flatMap { minutes.firstIndex(of: $0) }
                Segments(labels: model.presets.map(\.label) + ["Always"], isSelected: { $0 == selected }) {
                    $0 == selected ? model.stop() : model.start(minutes: minutes[$0])
                }
            }
            .padding(.horizontal, 8)
            VStack(alignment: .leading, spacing: 0) {
                heading("Apps")
                if model.watched.isEmpty {
                    Button { SettingsWindow.show(model, tab: .apps) } label: {
                        Text("Add apps in Settings").font(.system(size: 15, weight: .semibold))
                            .frame(height: 35).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                // Past 8 apps the list scrolls; the half row shows there is more.
                if model.watched.count > 8 {
                    ScrollView { rows }.frame(height: 8.5 * 35)
                } else {
                    rows
                }
            }
            .padding(.horizontal, 8)
            if let update = model.update {
                Button { UnsleepApp.updates.checkForUpdates(nil) } label: {
                    Label("Update to \(update)…", systemImage: "arrow.down.circle.fill")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(accent)
                        .frame(height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.horizontal, 8)
            }
            HStack {
                Button { NSApp.terminate(nil) } label: {
                    Text("Quit Unsleep").font(.system(size: 13, weight: .medium))
                        .frame(height: 32).contentShape(Rectangle())
                }
                Spacer()
                Button { SettingsWindow.show(model) } label: {
                    Image(systemName: "gearshape").font(.system(size: 15, weight: .medium))
                        .frame(width: 32, height: 32, alignment: .trailing).contentShape(Rectangle())
                }
                .help("Settings").accessibilityLabel("Settings")
            }
            .buttonStyle(.plain).foregroundStyle(soft)
            .padding(.horizontal, 8)
        }
        .padding(8)
        .frame(width: 312)
        .background(Color(nsColor: .windowBackgroundColor))
        .background(WindowAppearance(name: model.appearance))
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(model.watched.sorted { $0.value < $1.value }, id: \.key) { id, name in row(id, name) }
        }
    }

    private var card: some View {
        let awake = model.isAwake
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(awake ? "Keeping screen on" : "Screen can sleep").font(.system(size: 15, weight: .bold))
                Spacer()
                powerButton
            }
            Spacer(minLength: 0)
            Text(bigText).font(.custom("Space Grotesk", fixedSize: 64).weight(.bold)).monospacedDigit().frame(height: 56)
            Spacer(minLength: 0)
            reason.font(.system(size: 14, weight: .semibold)).lineLimit(1)
        }
        .padding(EdgeInsets(top: 10, leading: 14, bottom: 10, trailing: 10))
        .frame(height: 129)
        .foregroundStyle(awake ? Color.brandInk : soft)
        .background(awake ? Color.brand : .clear, in: RoundedRectangle(cornerRadius: 6))
        .overlay {
            if !awake { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.3), lineWidth: 1.5) }
        }
    }

    private var bigText: String {
        guard model.isAwake else { return "Off" }
        guard let until = model.until, until != .distantFuture else { return "On" }
        return String(format: "%d:%02d", model.minutesLeft / 60, model.minutesLeft % 60)
    }

    private var reason: Text {
        if let until = model.until {
            return until == .distantFuture ? Text("Until you turn it off") : Text("Until \(until, style: .time)")
        }
        switch model.block {
        case .battery: return Text("Paused, battery is low")
        case .lid: return Text("Paused, lid is closed")
        case nil: break
        }
        let open = model.openApps
        if let first = open.first {
            if model.paused { return Text("Apps paused until you turn it on") }
            return Text(open.count == 1 ? "While \(first) is open" : "While \(first) or \(open.count - 1) more is open")
        }
        return Text(model.watched.isEmpty ? "Pick a time or add an app" : "Pick a time or open a checked app")
    }

    private var powerButton: some View {
        let awake = model.isAwake
        return Button { model.togglePower() } label: {
            Image(systemName: "power").font(.system(size: 13, weight: .bold))
                .foregroundStyle(awake ? Color.brand : .primary)
                .frame(width: 28, height: 28)
                .background(awake ? Color.brandInk : .clear, in: Circle())
                .overlay { if !awake { Circle().strokeBorder(soft, lineWidth: 1.5) } }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(awake ? "Turn off" : "Turn on")
        .accessibilityLabel(awake ? "Turn off" : "Turn on")
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(soft)
    }

    private func row(_ id: String, _ name: String) -> some View {
        let checked = !model.unchecked.contains(id)
        return Button { model.toggle(id: id) } label: {
            HStack(spacing: 10) {
                AppIcon(id: id)
                Text(name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    .foregroundStyle(checked ? .primary : soft)
                Spacer()
                if checked {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(accent)
                }
            }
            .frame(height: 35).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Right-click to remove")
        .contextMenu { Button("Remove \(name)") { model.unwatch(id: id) } }
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

struct AppIcon: View {
    let id: String

    var body: some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable().frame(width: 26, height: 26).accessibilityHidden(true)
        }
    }
}

struct AddAppMenu: View {
    @ObservedObject var model: Model

    var body: some View {
        Menu {
            ForEach(candidates, id: \.id) { app in
                Button(app.name) { model.watch(id: app.id, name: app.name) }
            }
            Divider()
            Button("Choose Another App…", action: chooseApp)
        } label: {
            Text("Add").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.primary.opacity(0.7))
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Add app")
    }

    private var candidates: [(id: String, name: String)] {
        var seen = Set(model.watched.keys)
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app in
                guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return (id, app.localizedName ?? id)
            }
            .sorted { $0.name < $1.name }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier else { continue }
            model.watch(id: id, name: FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: ""))
        }
    }
}

enum SettingsTab: String, CaseIterable { case general = "General", time = "Time", apps = "Apps" }

@MainActor
enum SettingsWindow {
    static private(set) var window: NSWindow?

    static func show(_ model: Model, tab: SettingsTab? = nil) {
        if let tab { model.settingsTab = tab }
        if window == nil {
            let new = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            new.title = "Unsleep Settings"
            new.styleMask = [.titled, .closable, .fullSizeContentView]
            new.titlebarAppearsTransparent = true
            new.titleVisibility = .hidden
            new.isReleasedWhenClosed = false
            new.center()
            window = new
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsView: View {
    @ObservedObject var model: Model
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @State private var autoUpdate = UnsleepApp.updates.updater.automaticallyChecksForUpdates

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Settings").font(.custom("Space Grotesk", fixedSize: 34).weight(.bold))
                Spacer()
                Text("Unsleep \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                    .font(.system(size: 13, weight: .semibold))
            }
            .padding(EdgeInsets(top: 38, leading: 24, bottom: 14, trailing: 24))
            .foregroundStyle(Color.brandInk)
            .background(Color.brand)
            Segments(labels: SettingsTab.allCases.map(\.rawValue),
                     isSelected: { SettingsTab.allCases[$0] == model.settingsTab },
                     pick: { model.settingsTab = SettingsTab.allCases[$0] })
                .padding(EdgeInsets(top: 16, leading: 20, bottom: 0, trailing: 20))
            Form {
                switch model.settingsTab {
                case .general: general
                case .time: time
                case .apps: apps
                }
            }
            .formStyle(.grouped)
            .toggleStyle(.switch)
            .tint(.brand)
        }
        // Shorter on a small screen, where the form scrolls. 32 is the title bar.
        .frame(width: 420, height: min(596, (NSScreen.main?.visibleFrame.height ?? 800) - 32))
        .background(Color(nsColor: .windowBackgroundColor))
        .background(WindowAppearance(name: model.appearance))
        .ignoresSafeArea()
        // Both can change elsewhere while this window is open.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginStatus = SMAppService.mainApp.status
            autoUpdate = UnsleepApp.updates.updater.automaticallyChecksForUpdates
        }
    }

    @ViewBuilder private var general: some View {
        Section {
            Picker("Appearance", selection: $model.appearance) {
                Text("System").tag(String?.none)
                Text("Light").tag(String?.some("light"))
                Text("Dark").tag(String?.some("dark"))
            }
            .pickerStyle(.segmented)
            Toggle("Open at login", isOn: Binding(get: { loginStatus == .enabled }, set: setLogin))
            if loginStatus == .requiresApproval {
                Button("Allow in System Settings…") { SMAppService.openSystemSettingsLoginItems() }
            }
            if let loginError { Text(loginError).foregroundStyle(.red) }
            Toggle(isOn: Binding(get: { !model.iconOnly }, set: { model.iconOnly = !$0 })) {
                Text("Show text in menu bar")
                Text("The time left, or On for apps")
            }
        }
        Section("Turn off automatically") {
            Toggle(isOn: $model.stopOnBattery) {
                Text("When the battery is low")
                Text("At 20% or less, when not plugged in")
            }
            Toggle("When the lid is closed", isOn: $model.stopOnLid)
        }
        Section("Updates") {
            Toggle("Check automatically", isOn: Binding(get: { autoUpdate }, set: {
                autoUpdate = $0
                UnsleepApp.updates.updater.automaticallyChecksForUpdates = $0
            }))
            Button("Check for Updates…") { UnsleepApp.updates.checkForUpdates(nil) }
        }
    }

    @ViewBuilder private var time: some View {
        Section {
            ForEach(model.presets.indices, id: \.self) { index in
                let preset = model.presets[index]
                let value = Binding(get: { preset.value }, set: { model.presets[index] = Preset($0, hours: preset.hours) })
                LabeledContent("Button \(index + 1)") {
                    HStack(spacing: 6) {
                        TextField("Button \(index + 1)", value: value, format: .number)
                            .labelsHidden().textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing).frame(width: 52)
                        Stepper("Button \(index + 1)", value: value, in: 1...Preset.limit(hours: preset.hours)).labelsHidden()
                        Picker("Unit", selection: Binding(get: { preset.hours }, set: {
                            if $0 != preset.hours { model.presets[index] = Preset($0 ? 1 : 30, hours: $0) }
                        })) {
                            Text("min").tag(false)
                            Text("hr").tag(true)
                        }
                        .labelsHidden().pickerStyle(.segmented).frame(width: 96)
                    }
                }
            }
            if model.presets != Preset.standard {
                Button("Restore Defaults") { model.presets = Preset.standard }
            }
        }
        Section {
            Picker(selection: $model.powerPreset) {
                ForEach(model.presets.indices, id: \.self) { Text(model.presets[$0].label).tag($0 + 1) }
                Text("Always").tag(0)
            } label: {
                Text("Power button turns on for")
                Text("When no checked app is open")
            }
        }
    }

    @ViewBuilder private var apps: some View {
        Section {
            if model.watched.isEmpty { Text("No apps yet").foregroundStyle(.secondary) }
            ForEach(model.watched.sorted { $0.value < $1.value }, id: \.key) { id, name in
                HStack(spacing: 10) {
                    AppIcon(id: id)
                    Toggle(name, isOn: Binding(get: { !model.unchecked.contains(id) }, set: { _ in model.toggle(id: id) }))
                    Button { model.unwatch(id: id) } label: {
                        Image(systemName: "minus.circle").font(.system(size: 15)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Remove").accessibilityLabel("Remove \(name)")
                }
            }
        } header: {
            HStack {
                Text("Keep the screen on while open")
                Spacer()
                AddAppMenu(model: model)
            }
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = SMAppService.mainApp.status
    }
}

/// The orange menu bar label shown while awake.
struct Pill: View {
    let symbol: String
    var text: String?
    var infinity = false

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            if let text { Text(text).font(.system(size: 12, weight: .bold)).monospacedDigit() }
            if infinity { Image(systemName: "infinity").font(.system(size: 11, weight: .bold)) }
        }
        .padding(.horizontal, 6)
        .frame(height: 18)
        .foregroundStyle(Color.brandInk)
        .background(Color.brand, in: RoundedRectangle(cornerRadius: 5))
    }
}

/// Orange pill while awake; a plain moon (menu bar colour) otherwise.
@MainActor
func menuBarIcon(_ model: Model) -> NSImage {
    guard model.isAwake else {
        return NSImage(systemSymbolName: "moon.zzz", accessibilityDescription: "Unsleep: off")!
    }
    var pill: Pill
    if model.until == .distantFuture {
        pill = Pill(symbol: "sun.max", infinity: true)
    } else if model.until != nil {
        let left = model.minutesLeft
        pill = Pill(symbol: "sun.max", text: left < 60 ? "\(left)m" : left % 60 == 0 ? "\(left / 60)h"
            : String(format: "%d:%02d", left / 60, left % 60))
    } else {
        pill = Pill(symbol: "macwindow", text: "On")
    }
    if model.iconOnly { pill = Pill(symbol: pill.symbol) }
    let renderer = ImageRenderer(content: pill)
    renderer.scale = 2
    let image = renderer.nsImage ?? NSImage(systemSymbolName: "sun.max.fill", accessibilityDescription: nil)!
    image.isTemplate = false
    image.accessibilityDescription = "Unsleep: keeping screen on"
    return image
}

/// The menu bar item and the panel under it. MenuBarExtra cannot be used: it closes its panel when Settings opens.
@MainActor
final class MenuBar: NSObject, NSApplicationDelegate {
    final class Window: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    }

    private(set) var item: NSStatusItem!
    let window = Window(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private var lastChange: TimeInterval = 0
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = UnsleepApp.model
        let shape = RoundedRectangle(cornerRadius: 12)
        window.contentViewController = NSHostingController(rootView: Panel(model: model)
            .clipShape(shape).overlay { shape.strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.5) })
        window.backgroundColor = .clear
        window.isOpaque = false
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: .leftMouseDown)
        item.button?.image = menuBarIcon(model)
        // Sent before the change, so wait a turn to read the new values.
        model.objectWillChange.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.item.button?.image = menuBarIcon(model) }
            .store(in: &subscriptions)

        // Close on a click in, or a switch to, another app. Unsleep's own windows leave the panel open.
        NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .filter { $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication != .current }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.close() }
            .store(in: &subscriptions)
    }

    /// One click on the item can arrive both here and as a click in another app, so only the first counts.
    private func isRepeat() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        defer { lastChange = now }
        return now - lastChange < 0.2
    }

    private func close() {
        guard window.isVisible, !isRepeat() else { return }
        window.orderOut(nil)
    }

    @objc func toggle() {
        guard !isRepeat() else { return }
        if window.isVisible { return window.orderOut(nil) }
        guard let button = item.button, let bar = button.window else { return }
        window.layoutIfNeeded()
        let spot = bar.convertToScreen(button.convert(button.bounds, to: nil))
        let right = (bar.screen ?? NSScreen.main)?.visibleFrame.maxX ?? spot.maxX
        window.setFrameTopLeftPoint(NSPoint(x: min(spot.minX, right - window.frame.width - 8), y: spot.minY - 4))
        window.makeKeyAndOrderFront(nil)
    }
}

/// Sparkle shows an update it finds by itself behind other apps, where it is easy to miss.
/// The panel gets a button instead, which opens Sparkle's window in front.
final class UpdateReminder: NSObject, SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !handleShowingUpdate else { return }
        MainActor.assumeIsolated { UnsleepApp.model.update = update.displayVersionString }
    }

    func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { UnsleepApp.model.update = nil }
    }
}

struct UnsleepApp: App {
    static let model = Model()
    private static let reminder = UpdateReminder()
    static let updates = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: reminder)
    @NSApplicationDelegateAdaptor private var menuBar: MenuBar

    var body: some Scene {
        // An app needs a scene. This one is never shown; it also brings the menu that makes ⌘C, ⌘V and ⌘W work.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { SettingsWindow.show(Self.model) }.keyboardShortcut(",")
                }
            }
    }
}

@main
enum Main {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--self-test") {
            selfTest()
            menuBarTest()
            return print("self-test OK")
        }
        #if DEBUG
        selfTest()
        #endif
        PowerMonitor.start(UnsleepApp.model)
        UnsleepApp.updates.startUpdater()
        UnsleepApp.main()
    }

    /// Runs at every Debug launch, or alone with the --self-test argument. Uses its own settings, never the user's.
    @MainActor static func selfTest() {
        let suite = "io.github.fndri.unsleep.selftest"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = Model(defaults: defaults)

        // A missing bundled font would silently fall back to the system one.
        precondition(NSFontManager.shared.availableMembers(ofFontFamily: "Space Grotesk") != nil)

        // Timer
        precondition(!model.isAwake)
        model.start(minutes: 120)
        precondition(model.isAwake && model.minutesLeft == 120)
        model.stop()
        precondition(!model.isAwake && model.minutes == nil)
        model.start(minutes: 0.5 / 60)
        precondition(model.isAwake && model.minutesLeft == 1)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        precondition(!model.isAwake && model.minutes == nil)

        // Power with no app open: on until turned off
        model.togglePower()
        precondition(model.until == .distantFuture)
        model.togglePower()
        precondition(!model.isAwake)
        model.presets[0] = Preset(45, hours: false)
        model.powerPreset = 1
        model.togglePower()
        precondition(model.minutesLeft == 45)
        model.togglePower()
        let reloaded = Model(defaults: defaults)
        precondition(reloaded.presets.map(\.label) == ["45 min", "1 hr", "2 hr"] && reloaded.powerPreset == 1)
        precondition(Preset(0, hours: false).value == 1 && Preset(90, hours: true).value == 24)
        precondition(Preset("") == nil && Preset("5x") == nil && Preset("3h")?.minutes == 180)

        // Apps (Finder is always running)
        let finder = "com.apple.finder"
        model.watch(id: finder, name: "Finder")
        precondition(model.isAwake && model.until == nil)
        model.start(minutes: 60)
        model.togglePower()
        precondition(!model.isAwake && model.paused && model.until == nil)
        model.togglePower()
        precondition(model.isAwake && model.until == nil)
        model.toggle(id: finder)
        precondition(!model.isAwake)
        precondition(Model(defaults: defaults).unchecked == [finder])
        model.toggle(id: finder)
        precondition(model.isAwake)

        // Low battery and closed lid (Finder is still checked)
        model.start(minutes: 60)
        model.powerChanged(lowBattery: true)
        precondition(!model.isAwake && model.block == .battery && model.until == nil)
        model.togglePower()
        model.powerChanged(lowBattery: true)
        precondition(model.isAwake)
        model.powerChanged(lidClosed: true)
        precondition(!model.isAwake && model.block == .lid)
        model.powerChanged(lidClosed: false)
        precondition(!model.isAwake && model.block == .battery)
        model.powerChanged(lowBattery: false)
        precondition(model.isAwake && model.until == nil)
        model.stopOnLid = false
        model.powerChanged(lidClosed: true)
        precondition(model.isAwake)
        model.stopOnLid = true
        precondition(!model.isAwake)
        // Turned back on with the lid closed: a low battery must still turn it off
        model.start(minutes: .infinity)
        model.powerChanged(lowBattery: true)
        precondition(!model.isAwake && model.block == .battery)
        model.start(minutes: .infinity)
        model.powerChanged(lidClosed: false)
        precondition(model.isAwake)
        model.stop()
        model.powerChanged(lowBattery: false)
        func battery(_ percent: Int, _ state: String, _ type: String = kIOPSInternalBatteryType) -> Bool {
            PowerMonitor.isLow([kIOPSTypeKey: type, kIOPSPowerSourceStateKey: state,
                                kIOPSCurrentCapacityKey: percent, kIOPSMaxCapacityKey: 100])
        }
        precondition(battery(20, kIOPSBatteryPowerValue) && !battery(21, kIOPSBatteryPowerValue))
        precondition(!battery(5, kIOPSACPowerValue) && !battery(5, kIOPSBatteryPowerValue, kIOPSUPSType))

        model.unwatch(id: finder)
        precondition(!model.isAwake)
    }

    /// Only with --self-test, as it opens windows.
    @MainActor private static func menuBarTest() {
        _ = NSApplication.shared
        let bar = MenuBar()
        bar.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        bar.toggle()
        bar.toggle() // The same click, seen twice
        precondition(bar.window.isVisible)
        SettingsWindow.show(UnsleepApp.model)
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        precondition(bar.window.isVisible && SettingsWindow.window?.isVisible == true)
        bar.toggle()
        precondition(!bar.window.isVisible)
    }
}
