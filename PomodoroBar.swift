import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers
import Combine

@MainActor
final class Focus: ObservableObject {
    static let duration = 1500
    @Published private(set) var seconds = duration
    @Published private(set) var running = false
    @Published private(set) var track: URL?
    @Published private(set) var muted = UserDefaults.standard.bool(forKey: "muted")
    @Published var warning: String?
    private var audio: AVAudioPlayer?
    private var deadline: Date?
    private var remaining = Double(duration)
    private var timer: Timer?
    var changed: (() -> Void)?

    var clock: String { String(format: "%02d:%02d", seconds / 60, seconds % 60) }
    var action: String { running ? "Pause" : seconds == 0 ? "Start again" : seconds == Self.duration ? "Start" : "Resume" }

    init() {
        if let file = UserDefaults.standard.url(forKey: "track") {
            do { try load(file) }
            catch { warning = "Saved MP3 unavailable. Choose it again." }
        }
    }

    func toggle() {
        if running {
            tick()
            if running { stop() }
            return
        }
        if remaining <= 0 { reset() }
        deadline = Date().addingTimeInterval(remaining)
        running = true
        let pulse = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer = pulse
        RunLoop.main.add(pulse, forMode: .common)
        syncAudio()
        changed?()
    }

    func tick(at now: Date = Date()) {
        guard let deadline else { return }
        remaining = min(remaining, max(0, deadline.timeIntervalSince(now)))
        let next = Int(ceil(remaining))
        if next != seconds {
            seconds = next
            changed?()
        }
        if remaining == 0 {
            stop()
            audio?.currentTime = 0
            NSSound.beep()
        }
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
        deadline = nil
        running = false
        audio?.pause()
        changed?()
    }

    func reset() {
        remaining = Double(Self.duration)
        seconds = Self.duration
        audio?.currentTime = 0
        stop()
    }

    func load(_ url: URL) throws {
        let player = try AVAudioPlayer(contentsOf: url)
        player.numberOfLoops = -1
        guard player.prepareToPlay() else { throw CocoaError(.fileReadCorruptFile) }
        audio?.stop()
        audio = player
        track = url
        UserDefaults.standard.set(url, forKey: "track")
        warning = nil
        syncAudio()
    }

    func removeTrack() {
        audio?.stop()
        audio = nil
        track = nil
        warning = nil
        UserDefaults.standard.removeObject(forKey: "track")
    }

    func mute() {
        muted.toggle()
        UserDefaults.standard.set(muted, forKey: "muted")
        syncAudio()
    }

    private func syncAudio() {
        guard let audio else { return }
        if running && !muted {
            if !audio.play() { warning = "Couldn’t play this track." }
        } else {
            audio.pause()
        }
    }
}

struct Panel: View {
    @ObservedObject var focus: Focus
    let choose: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label("Pomodoro", systemImage: "timer").font(.headline)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut("q")
            }
            VStack(spacing: 6) {
                Text(focus.seconds == 0 ? "Session complete" : focus.running ? "Focusing" : focus.seconds == Focus.duration ? "Ready to focus" : "Paused")
                    .foregroundStyle(.secondary)
                Text(focus.clock)
                    .font(.system(size: 58, weight: .medium, design: .rounded))
                    .monospacedDigit()
                ProgressView(value: Double(Focus.duration - focus.seconds), total: Double(Focus.duration))
                    .tint(.orange).padding(.horizontal, 18)
            }
            HStack {
                Button { focus.toggle() } label: {
                    Label(focus.action, systemImage: focus.running ? "pause.fill" : "play.fill")
                        .frame(width: 140)
                }.buttonStyle(.glassProminent).tint(.orange)
                Button { focus.reset() } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise").labelStyle(.iconOnly)
                }.buttonStyle(.glass).help("Reset to 25 minutes")
            }.controlSize(.large)
            Divider()
            HStack {
                Button(action: choose) {
                    Label(focus.track?.deletingPathExtension().lastPathComponent ?? "Choose MP3…", systemImage: "music.note")
                        .lineLimit(1).truncationMode(.middle)
                }.buttonStyle(.plain).help("Choose ambient music")
                Spacer()
                Button { focus.mute() } label: {
                    Label(focus.muted ? "Unmute music" : "Mute music", systemImage: focus.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .labelStyle(.iconOnly)
                }.buttonStyle(.glass).help(focus.muted ? "Unmute music" : "Mute music")
            }
            if let warning = focus.warning {
                Text(warning).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(20).frame(width: 306)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

@main @MainActor
final class PomodoroBar: NSObject, NSApplicationDelegate {
    private let focus = Focus()
    private let popover = NSPopover()
    private lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    static func main() {
        let app = NSApplication.shared
        let delegate = PomodoroBar()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(click)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        button.imagePosition = .imageLeading
        button.toolTip = "Pomodoro • Right-click for music and controls"
        focus.changed = { [weak self] in self?.refresh() }
        refresh()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: Panel(focus: focus) { [weak self] in self?.choose() })
    }

    private func refresh() {
        item.button?.title = " " + focus.clock
        let symbol = focus.running ? "play.fill" : focus.seconds == 0 ? "checkmark.circle" : "timer"
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Pomodoro")
    }

    @objc private func click() {
        guard let button = item.button else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            let menu = NSMenu()
            func add(_ title: String, _ action: Selector, key: String = "") {
                menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
            }
            add(focus.action, #selector(toggle))
            add("Reset", #selector(reset))
            menu.addItem(.separator())
            add("Choose MP3…", #selector(choose))
            add(focus.muted ? "Unmute music" : "Mute music", #selector(mute))
            if focus.track != nil || focus.warning != nil { add("Remove music", #selector(remove)) }
            menu.addItem(.separator())
            add("Quit Pomodoro", #selector(quit), key: "q")
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    @objc private func toggle() { focus.toggle() }
    @objc private func reset() { focus.reset() }
    @objc private func mute() { focus.mute() }
    @objc private func remove() { focus.removeTrack() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func choose() {
        popover.performClose(nil)
        let picker = NSOpenPanel()
        picker.allowedContentTypes = [.mp3]
        picker.prompt = "Choose"
        NSApp.activate()
        guard picker.runModal() == .OK, let url = picker.url else { return }
        do { try focus.load(url) }
        catch {
            let alert = NSAlert()
            alert.messageText = "Couldn’t open this MP3"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
