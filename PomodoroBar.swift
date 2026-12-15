import SwiftUI
import AppKit
import AVFoundation
import UniformTypeIdentifiers
import Combine
import WebKit
import Sparkle

func youtubeID(_ input: String) -> String? {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URLComponents(string: text.contains("://") ? text : "https://" + text),
          ["https", "http"].contains(url.scheme?.lowercased()),
          let host = url.host?.lowercased() else { return nil }
    let parts = url.path.split(separator: "/").map(String.init)
    let id: String?
    if host == "youtu.be" {
        id = parts.first
    } else if ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"].contains(host) {
        if parts == ["watch"] {
            id = url.queryItems?.first { $0.name == "v" }?.value
        } else if parts.count == 2, ["shorts", "embed", "live"].contains(parts[0]) {
            id = parts[1]
        } else { return nil }
    } else { return nil }
    guard let id, id.count == 11, id.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil else { return nil }
    return id
}

@MainActor
final class VideoPlayer: NSObject, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 512, height: 288),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    private let web: WKWebView
    var onClose: (() -> Void)?

    init(id: String, running: Bool, muted: Bool) {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: .zero, configuration: config)
        super.init()
        window.title = "PomodoroBar — YouTube"
        window.isReleasedWhenClosed = false
        window.contentView = web
        window.contentMinSize = NSSize(width: 356, height: 201)
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        let origin = "https://local.pomodorobar.focus"
        let html = """
        <style>body{margin:0;background:#111;color:white;font:15px system-ui}iframe{border:0;width:100%;height:100%}</style>
        <div id="player"></div>
        <script>
        let player, ready = false, playing = \(running), muted = \(muted);
        function sync(play, silent) {
          playing = play;
          muted = silent;
          if (!ready) return;
          if (silent) player.mute(); else player.unMute();
          if (play) player.playVideo(); else player.pauseVideo();
        }
        function failed() {
          document.body.textContent = 'Unable to play this video. Check your connection or choose another embeddable YouTube video.';
        }
        function onYouTubeIframeAPIReady() {
          player = new YT.Player('player', {
            videoId: '\(id)', width:'100%', height:'100%',
            playerVars:{origin:'\(origin)', loop:1, playlist:'\(id)', playsinline:1},
            events:{onReady:()=>{ready=true; sync(playing, muted)}, onError:failed}
          });
        }
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="failed()"></script>
        """
        web.loadHTMLString(html, baseURL: URL(string: origin))
    }

    func sync(running: Bool, muted: Bool) {
        web.evaluateJavaScript("window.sync?.(\(running), \(muted))", completionHandler: nil)
    }

    func rewind() {
        web.evaluateJavaScript("if (ready) { player.seekTo(0, true); player.pauseVideo(); }", completionHandler: nil)
    }

    func windowWillClose(_ notification: Notification) { onClose?() }

    func dismiss() {
        window.delegate = nil
        web.pauseAllMediaPlayback(completionHandler: nil)
        web.loadHTMLString("", baseURL: nil)
        window.orderOut(nil)
    }
}


@MainActor
final class Focus: ObservableObject {
    @Published private(set) var duration = 1500
    @Published private(set) var video: VideoPlayer?
    @Published private(set) var seconds = 1500
    @Published private(set) var running = false
    @Published private(set) var track: URL?
    @Published private(set) var muted = UserDefaults.standard.bool(forKey: "muted")
    @Published var warning: String?
    private var audio: AVAudioPlayer?
    private var deadline: Date?
    private var remaining = 1500.0
    private var timer: Timer?
    var changed: (() -> Void)?

    var clock: String { String(format: "%02d:%02d", seconds / 60, seconds % 60) }
    var action: String { running ? "Pause" : seconds == 0 ? "Start again" : seconds == duration ? "Start" : "Resume" }

    func setMinutes(_ minutes: Int) {
        guard !running, (1...180).contains(minutes) else { return }
        duration = minutes * 60
        UserDefaults.standard.set(minutes, forKey: "minutes")
        reset()
    }

    func useVideo(_ id: String) {
        removeTrack()
        video = VideoPlayer(id: id, running: running, muted: muted)
        video?.onClose = { [weak self] in self?.removeTrack() }
    }

    init() {
        setMinutes(UserDefaults.standard.integer(forKey: "minutes"))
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
            video?.rewind()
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
        video?.sync(running: false, muted: muted)
        changed?()
    }

    func reset() {
        remaining = Double(duration)
        seconds = duration
        audio?.currentTime = 0
        stop()
        video?.rewind()
    }

    func load(_ url: URL) throws {
        let player = try AVAudioPlayer(contentsOf: url)
        player.numberOfLoops = -1
        guard player.prepareToPlay() else { throw CocoaError(.fileReadCorruptFile) }
        removeTrack()
        audio = player
        track = url
        UserDefaults.standard.set(url, forKey: "track")
        warning = nil
        syncAudio()
    }

    func removeTrack() {
        video?.dismiss()
        video = nil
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
        video?.sync(running: running, muted: muted)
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
    let youtube: () -> Void
    let choose: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label("Pomodoro", systemImage: "timer").font(.headline)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).keyboardShortcut("q")
            }
            Stepper("Focus · \(focus.duration / 60) min", value: Binding(
                get: { focus.duration / 60 }, set: { focus.setMinutes($0) }
            ), in: 1...180)
            .disabled(focus.running || (focus.seconds > 0 && focus.seconds < focus.duration))
            .help("Reset the session before changing its length")
            VStack(spacing: 6) {
                Text(focus.seconds == 0 ? "Session complete" : focus.running ? "Focusing" : focus.seconds == focus.duration ? "Ready to focus" : "Paused")
                    .foregroundStyle(.secondary)
                Text(focus.clock)
                    .font(.system(size: 58, weight: .medium, design: .rounded))
                    .monospacedDigit()
                ProgressView(value: Double(focus.duration - focus.seconds), total: Double(focus.duration))
                    .tint(.orange).padding(.horizontal, 18)
            }
            HStack {
                Button { focus.toggle() } label: {
                    Label(focus.action, systemImage: focus.running ? "pause.fill" : "play.fill")
                        .frame(width: 140)
                }.buttonStyle(.glassProminent).tint(.orange)
                Button { focus.reset() } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise").labelStyle(.iconOnly)
                }.buttonStyle(.glass).help("Reset timer")
            }.controlSize(.large)
            Divider()
            HStack {
                Button(action: youtube) {
                    Label("YouTube", systemImage: "play.rectangle")
                }.buttonStyle(.plain)
                Button(action: choose) {
                    Label(focus.track?.deletingPathExtension().lastPathComponent ?? "MP3…", systemImage: "music.note")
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
        .padding(20).frame(width: 336)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
    }
}

@main @MainActor
final class PomodoroBar: NSObject, NSApplicationDelegate, @MainActor SPUStandardUserDriverDelegate {
    private lazy var updates = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: nil, userDriverDelegate: self
    )
    private var updateAvailable = false
    private var automaticUpdates: Bool {
        updates.updater.automaticallyChecksForUpdates && updates.updater.automaticallyDownloadsUpdates
    }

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
        focus.changed = { [weak self] in self?.refresh() }
        refresh()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: Panel(focus: focus, youtube: { [weak self] in self?.youtube() }) { [weak self] in self?.choose() })
        updates.startUpdater()
    }

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        // Show pending updates in the menu instead of interrupting a focus session.
        updateAvailable = true
        refresh()
        return false
    }

    func standardUserDriverWillFinishUpdateSession() {
        updateAvailable = false
        refresh()
    }

    private func refresh() {
        item.button?.title = " " + focus.clock
        let symbol = focus.running ? "play.fill" : focus.seconds == 0 ? "checkmark.circle" : "timer"
        item.button?.image = NSImage(systemSymbolName: updateAvailable ? "arrow.down.circle.fill" : symbol,
                                     accessibilityDescription: updateAvailable ? "Update available" : "Pomodoro")
        item.button?.toolTip = updateAvailable ? "Right-click to review the update" : "Pomodoro • Right-click for music and controls"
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
            add("YouTube URL…", #selector(youtube))
            add("Choose MP3…", #selector(choose))
            add(focus.muted ? "Unmute music" : "Mute music", #selector(mute))
            if focus.video != nil || focus.track != nil || focus.warning != nil { add("Remove music", #selector(remove)) }
            menu.addItem(.separator())
            let check = menu.addItem(withTitle: updateAvailable ? "Update Available…" : "Check for Updates…",
                                     action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)), keyEquivalent: "")
            check.target = updates
            let automatic = menu.addItem(withTitle: "Automatic Updates", action: #selector(toggleUpdates), keyEquivalent: "")
            automatic.target = self
            automatic.state = automaticUpdates ? .on : .off
            menu.addItem(.separator())
            add("Quit Pomodoro", #selector(quit), key: "q")
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    @objc private func toggleUpdates() {
        let enable = !automaticUpdates
        updates.updater.automaticallyChecksForUpdates = enable
        updates.updater.automaticallyDownloadsUpdates = enable
    }

    @objc private func toggle() { focus.toggle() }
    @objc private func reset() { focus.reset() }
    @objc private func mute() { focus.mute() }
    @objc private func remove() { focus.removeTrack() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func youtube() {
        popover.performClose(nil)
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "YouTube ambience"
        alert.informativeText = "Paste a video link. Keep the player window open during your session."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 26))
        field.placeholderString = "https://youtu.be/…"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: "Load video")
        alert.addButton(withTitle: "Cancel")
        while alert.runModal() == .alertFirstButtonReturn {
            if let id = youtubeID(field.stringValue) {
                focus.useVideo(id)
                return
            }
            alert.informativeText = "Enter a YouTube video URL, for example a watch or youtu.be link."
        }
    }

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
