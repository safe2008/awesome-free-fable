// AI Control — menu bar app plus a small window for the local stack:
//   scripts/docker.sh         start / stop / restart Docker Desktop
//   scripts/start-vllm.sh     start the model server on :8092 (scripts/stop.sh stops it)
//   scripts/start-th.sh       start the llama.cpp (TH) server on :8093 (scripts/stop-th.sh stops it)
//   scripts/start-litert.sh   start the LiteRT-LM server on :9379 (scripts/stop-litert.sh stops it)
//   scripts/start-muse.sh     start the Muse-Glimmer server on :8094 (scripts/stop-muse.sh stops it)
//   scripts/setup-litellm.sh  up / down / restart the LiteLLM gateway on :4000
//   scripts/setup-ai-control.sh  up / down / restart the AI Control (Ollama) gateway on :4100
//   scripts/start-cloulflare.sh / stop-cloulflare.sh  connect / disconnect Cloudflare WARP
//   scripts/stop-all.sh       stop both model servers, the gateway and Docker, then eject the drive
//
// Build and install with: bash scripts/build-menubar.sh
// The app has no Dock icon (LSUIElement); the ⚡ menu bar item and the window are
// the two ways in. If the menu bar is full macOS hides the icon behind «, so the
// window is the reliable entrance: open it from Spotlight, or via the menu item.

import AppKit

// Where the app finds the scripts. scripts/build-menubar.sh writes the repo path
// into RepoPath.swift at build time; AICONTROL_REPO (or legacy FABLE_REPO)
// overrides it at run time.
private let repoRoot = URL(fileURLWithPath:
    ProcessInfo.processInfo.environment["AICONTROL_REPO"]
        ?? ProcessInfo.processInfo.environment["FABLE_REPO"]
        ?? repoRootDefault)

// The port scripts/start-vllm.sh listens on (PORT, default 8092).
private let modelPort = 8092

// The port scripts/start-th.sh listens on (PORT, default 8093), the
// qwen4-fable-llamacpp route behind the gateway.
private let llamacppPort = 8093

// The port scripts/start-litert.sh listens on (LITERT_PORT, default 9379).
private let litertPort = 9379

// The port scripts/start-muse.sh listens on (MUSE_PORT, default 8094).
private let musePort = 8094

// The port the LiteLLM gateway binds: AICONTROL_LITELLM_PORT (or legacy
// FABLE_LITELLM_PORT), else LITELLM_PORT from litellm/.env
// (scripts/setup-litellm.sh writes it there), else 4000.
private let litellmPort: Int = {
    if let raw = ProcessInfo.processInfo.environment["AICONTROL_LITELLM_PORT"]
        ?? ProcessInfo.processInfo.environment["FABLE_LITELLM_PORT"], let port = Int(raw) {
        return port
    }
    let env = repoRoot.appendingPathComponent("litellm/.env")
    if let text = try? String(contentsOf: env, encoding: .utf8) {
        for line in text.split(separator: "\n") where line.hasPrefix("LITELLM_PORT=") {
            let value = line.dropFirst("LITELLM_PORT=".count)
                .trimmingCharacters(in: .whitespaces)
            if let port = Int(value) { return port }
        }
    }
    return 4000
}()

// The port the AI Control (Ollama) gateway binds: LITELLM_PORT from
// ai-control/.env (scripts/setup-ai-control.sh writes it there), else 4100.
private let aiControlPort: Int = {
    let env = repoRoot.appendingPathComponent("ai-control/.env")
    if let text = try? String(contentsOf: env, encoding: .utf8) {
        for line in text.split(separator: "\n") where line.hasPrefix("LITELLM_PORT=") {
            let value = line.dropFirst("LITELLM_PORT=".count)
                .trimmingCharacters(in: .whitespaces)
            if let port = Int(value) { return port }
        }
    }
    return 4100
}()

private let logDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Logs/AIControl", isDirectory: true)

// A login-agent app does not inherit the shell PATH, so add the places docker lives,
// plus ~/.local/bin where "uv tool install litert-lm" puts litert-lm.
private let searchPath = [
    FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin").path,
    "/opt/homebrew/bin",
    "/usr/local/bin",
    "/Applications/Docker.app/Contents/Resources/bin",
    "/usr/bin", "/bin", "/usr/sbin", "/sbin",
].joined(separator: ":")

private enum ServiceState {
    case unknown      // not probed yet
    case stopped
    case starting     // our own action is running
    case stopping
    case loading      // server is up but still loading the model (/health -> 503)
    case running
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var window: NSWindow?
    private var windowLabels: [String: NSTextField] = [:]
    private var windowButtons: [String: NSButton] = [:]
    private var menuItems: [String: NSMenuItem] = [:]

    // Docker
    private var dockerState = ServiceState.unknown
    private var dockerVersion: String?
    private var dockerDesktopOpen = false

    // Model server
    private var modelState = ServiceState.unknown

    // llama.cpp (TH) server
    private var llamacppState = ServiceState.unknown

    // LiteRT-LM server
    private var litertState = ServiceState.unknown

    // Muse-Glimmer server
    private var museState = ServiceState.unknown

    // LiteLLM gateway
    private var litellmState = ServiceState.unknown

    // AI Control (Ollama) gateway
    private var aiControlState = ServiceState.unknown

    // Cloudflare WARP
    private var warpState = ServiceState.unknown

    private var tickCount = 0
    private var dockerProbeRunning = false
    private var warpProbeRunning = false

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 2
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
        buildMenu()
        statusItem.menu = menu
        statusItem.button?.toolTip = "AI Control — Docker Desktop and the model server"
        refresh()

        probeModel()
        probeLlamacpp()
        probeLitert()
        probeMuse()
        probeDocker()
        probeWarp()

        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)

        // A menu bar icon is easy to miss (and easy for macOS to hide), so show the
        // window the first time the app runs.
        if !UserDefaults.standard.bool(forKey: "showedPanelOnce") {
            UserDefaults.standard.set(true, forKey: "showedPanelOnce")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.showPanel()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    // MARK: - Menu

    private func buildMenu() {
        menu.delegate = self
        // We enable and disable items ourselves; otherwise AppKit validation wins.
        menu.autoenablesItems = false

        add(id: "dockerStatus", title: "Docker Desktop: …", action: nil)
        add(id: "dockerStart", title: "Start Docker Desktop", action: #selector(startDocker))
        add(id: "dockerStop", title: "Stop Docker Desktop", action: #selector(stopDocker))
        add(id: "dockerRestart", title: "Restart Docker Desktop", action: #selector(restartDocker))

        menu.addItem(.separator())

        add(id: "modelStatus", title: "Model server: …", action: nil)
        add(id: "modelStart", title: "Start model server", action: #selector(startModel))
        add(id: "modelStop", title: "Stop model server", action: #selector(stopModel))
        add(id: "modelOpen", title: "Open chat UI", action: #selector(openChatUI))

        menu.addItem(.separator())

        add(id: "llamacppStatus", title: "llama.cpp (TH) server: …", action: nil)
        add(id: "llamacppStart", title: "Start llama.cpp (TH) server", action: #selector(startLlamacpp))
        add(id: "llamacppStop", title: "Stop llama.cpp (TH) server", action: #selector(stopLlamacpp))
        add(id: "llamacppOpen", title: "Open chat UI (TH)", action: #selector(openLlamacppUI))

        menu.addItem(.separator())

        add(id: "litertStatus", title: "LiteRT-LM server: …", action: nil)
        add(id: "litertStart", title: "Start LiteRT-LM server", action: #selector(startLitert))
        add(id: "litertStop", title: "Stop LiteRT-LM server", action: #selector(stopLitert))

        menu.addItem(.separator())

        add(id: "museStatus", title: "Muse-Glimmer server: …", action: nil)
        add(id: "museStart", title: "Start Muse-Glimmer server", action: #selector(startMuse))
        add(id: "museStop", title: "Stop Muse-Glimmer server", action: #selector(stopMuse))

        menu.addItem(.separator())

        add(id: "litellmStatus", title: "LiteLLM gateway: …", action: nil)
        add(id: "litellmStart", title: "Start LiteLLM gateway", action: #selector(startLitellm))
        add(id: "litellmStop", title: "Stop LiteLLM gateway", action: #selector(stopLitellm))
        add(id: "litellmRestart", title: "Restart LiteLLM gateway", action: #selector(restartLitellm))
        add(id: "litellmOpen", title: "Open LiteLLM admin UI", action: #selector(openLiteLLMUI))

        menu.addItem(.separator())

        add(id: "aiControlStatus", title: "AI Control gateway: …", action: nil)
        add(id: "aiControlStart", title: "Start AI Control gateway", action: #selector(startAIControl))
        add(id: "aiControlStop", title: "Stop AI Control gateway", action: #selector(stopAIControl))
        add(id: "aiControlRestart", title: "Restart AI Control gateway", action: #selector(restartAIControl))
        add(id: "aiControlOpen", title: "Open AI Control admin UI", action: #selector(openAIControlUI))

        menu.addItem(.separator())

        add(id: "warpStatus", title: "Cloudflare WARP: …", action: nil)
        add(id: "warpStart", title: "Start Cloudflare WARP", action: #selector(startWarp))
        add(id: "warpStop", title: "Stop Cloudflare WARP", action: #selector(stopWarp))

        menu.addItem(.separator())

        add(id: "stopAll", title: "Stop all & eject drive", action: #selector(stopAll))

        menu.addItem(.separator())

        add(id: "panel", title: "Open control panel…", action: #selector(showPanel))
        add(id: "logs", title: "Open logs", action: #selector(openLogs))
        add(id: "quit", title: "Quit AI Control", action: #selector(quit), shortcut: "q")
    }

    private func add(id: String, title: String, action: Selector?, shortcut: String = "") {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: shortcut)
        item.target = action == nil ? nil : self
        menu.addItem(item)
        menuItems[id] = item
    }

    func menuWillOpen(_ menu: NSMenu) {
        refresh()
        probeModel()
        probeLlamacpp()
        probeLitert()
        probeMuse()
        probeDocker()
        probeLitellm()
        probeAIControl()
        probeWarp()
    }

    @objc private func showPanel() {
        if window == nil { window = makeWindow() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        refresh()
    }

    // MARK: - Window

    private func makeWindow() -> NSWindow {
        let size = NSSize(width: 420, height: 778)
        let new = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                           styleMask: [.titled, .closable],
                           backing: .buffered,
                           defer: false)
        new.title = "AI Control"
        new.isReleasedWhenClosed = false
        new.center()

        let content = NSView(frame: NSRect(origin: .zero, size: size))

        // Stack views from the top down; each call returns the y a view of that
        // height should start at, so adding a row cannot overlap the one above.
        var cursor = size.height - 20
        func stack(_ height: CGFloat, gap: CGFloat) -> CGFloat {
            cursor -= height
            let y = cursor
            cursor -= gap
            return y
        }

        let title = NSTextField(labelWithString: "Local model stack")
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.frame = NSRect(x: 20, y: stack(20, gap: 18), width: 380, height: 20)
        content.addSubview(title)

        addRow(to: content, labelY: stack(18, gap: 6), buttonsY: stack(28, gap: 22),
               statusID: "dockerStatus",
               buttons: [("dockerStart", "Start", #selector(startDocker)),
                         ("dockerStop", "Stop", #selector(stopDocker)),
                         ("dockerRestart", "Restart", #selector(restartDocker))])

        addRow(to: content, labelY: stack(18, gap: 6), buttonsY: stack(28, gap: 22),
               statusID: "modelStatus",
               buttons: [("modelStart", "Start", #selector(startModel)),
                         ("modelStop", "Stop", #selector(stopModel)),
                         ("modelOpen", "Open UI", #selector(openChatUI))])

        addRow(to: content, labelY: stack(18, gap: 6), buttonsY: stack(28, gap: 22),
               statusID: "llamacppStatus",
               buttons: [("llamacppStart", "Start", #selector(startLlamacpp)),
                         ("llamacppStop", "Stop", #selector(stopLlamacpp)),
                         ("llamacppOpen", "Open UI", #selector(openLlamacppUI))])

        addRow(to: content, labelY: stack(18, gap: 6), buttonsY: stack(28, gap: 22),
               statusID: "litertStatus",
               buttons: [("litertStart", "Start", #selector(startLitert)),
                         ("litertStop", "Stop", #selector(stopLitert))])

        addRow(to: content, labelY: stack(18, gap: 6), buttonsY: stack(28, gap: 22),
               statusID: "museStatus",
               buttons: [("museStart", "Start", #selector(startMuse)),
                         ("museStop", "Stop", #selector(stopMuse))])

        // Four buttons, so narrower ones: 20 + 4*100 keeps the last edge at 412.
        addRow(to: content, labelY: stack(18, gap: 6), buttonsY: stack(28, gap: 22),
               statusID: "litellmStatus",
               buttonWidth: 92, buttonStep: 100,
               buttons: [("litellmStart", "Start", #selector(startLitellm)),
                         ("litellmStop", "Stop", #selector(stopLitellm)),
                         ("litellmRestart", "Restart", #selector(restartLitellm)),
                         ("litellmOpen", "Admin", #selector(openLiteLLMUI))])

        addRow(to: content, labelY: stack(18, gap: 6), buttonsY: stack(28, gap: 22),
               statusID: "aiControlStatus",
               buttonWidth: 92, buttonStep: 100,
               buttons: [("aiControlStart", "Start", #selector(startAIControl)),
                         ("aiControlStop", "Stop", #selector(stopAIControl)),
                         ("aiControlRestart", "Restart", #selector(restartAIControl)),
                         ("aiControlOpen", "Admin", #selector(openAIControlUI))])

        addRow(to: content, labelY: stack(18, gap: 6), buttonsY: stack(28, gap: 22),
               statusID: "warpStatus",
               buttons: [("warpStart", "Start", #selector(startWarp)),
                         ("warpStop", "Stop", #selector(stopWarp))])

        let hint = NSTextField(wrappingLabelWithString:
            "LiteLLM and AI Control run in Docker, so they only start while Docker Desktop is "
            + "running. The ⚡ icon can be hidden when the menu bar is full (look for « "
            + "on the right); ⌘-drag it to keep it visible.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 20, y: stack(62, gap: 18), width: 380, height: 62)
        content.addSubview(hint)

        let buttonsY = stack(28, gap: 20)
        let logs = NSButton(title: "Open logs", target: self, action: #selector(openLogs))
        logs.bezelStyle = .rounded
        logs.frame = NSRect(x: 20, y: buttonsY, width: 110, height: 28)
        content.addSubview(logs)

        let stopAll = NSButton(title: "Stop all", target: self, action: #selector(stopAll))
        stopAll.bezelStyle = .rounded
        stopAll.frame = NSRect(x: 155, y: buttonsY, width: 110, height: 28)
        content.addSubview(stopAll)

        let quit = NSButton(title: "Quit", target: self, action: #selector(quit))
        quit.bezelStyle = .rounded
        quit.frame = NSRect(x: 290, y: buttonsY, width: 110, height: 28)
        content.addSubview(quit)

        new.contentView = content
        return new
    }

    private func addRow(to view: NSView, labelY: CGFloat, buttonsY: CGFloat,
                        statusID: String, buttonWidth: CGFloat = 110,
                        buttonStep: CGFloat = 130,
                        buttons: [(String, String, Selector)]) {
        let label = NSTextField(labelWithString: "…")
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        label.textColor = .secondaryLabelColor
        label.frame = NSRect(x: 20, y: labelY, width: 380, height: 18)
        view.addSubview(label)
        windowLabels[statusID] = label

        var x: CGFloat = 20
        for (id, title, action) in buttons {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            button.frame = NSRect(x: x, y: buttonsY, width: buttonWidth, height: 28)
            view.addSubview(button)
            windowButtons[id] = button
            x += buttonStep
        }
    }

    // MARK: - Status text

    private func dockerTitle() -> String {
        switch dockerState {
        case .running:
            if let v = dockerVersion, !v.isEmpty { return "Docker Desktop: running · engine \(v)" }
            return "Docker Desktop: running"
        case .starting:
            return "Docker Desktop: starting… (up to 2 min)"
        case .stopping:
            return "Docker Desktop: stopping…"
        case .unknown:
            return dockerDesktopOpen ? "Docker Desktop: open, engine not answering" : "Docker Desktop: checking…"
        case .stopped, .loading:
            return dockerDesktopOpen ? "Docker Desktop: open, engine not answering" : "Docker Desktop: stopped"
        }
    }

    private func modelTitle() -> String {
        switch modelState {
        case .running:  return "Model server: running on :\(modelPort)"
        case .loading:  return "Model server: loading model…"
        case .starting: return "Model server: starting…"
        case .stopping: return "Model server: stopping…"
        case .unknown:  return "Model server: checking…"
        case .stopped:  return "Model server: stopped"
        }
    }

    private func llamacppTitle() -> String {
        switch llamacppState {
        case .running:  return "llama.cpp (TH) server: running on :\(llamacppPort)"
        case .loading:  return "llama.cpp (TH) server: loading model…"
        case .starting: return "llama.cpp (TH) server: starting…"
        case .stopping: return "llama.cpp (TH) server: stopping…"
        case .unknown:  return "llama.cpp (TH) server: checking…"
        case .stopped:  return "llama.cpp (TH) server: stopped"
        }
    }

    private func litertTitle() -> String {
        switch litertState {
        case .running:  return "LiteRT-LM server: running on :\(litertPort)"
        case .loading:  return "LiteRT-LM server: loading…"
        case .starting: return "LiteRT-LM server: starting…"
        case .stopping: return "LiteRT-LM server: stopping…"
        case .unknown:  return "LiteRT-LM server: checking…"
        case .stopped:  return "LiteRT-LM server: stopped"
        }
    }

    private func museTitle() -> String {
        switch museState {
        case .running:  return "Muse-Glimmer server: running on :\(musePort)"
        case .loading:  return "Muse-Glimmer server: loading…"
        case .starting: return "Muse-Glimmer server: starting…"
        case .stopping: return "Muse-Glimmer server: stopping…"
        case .unknown:  return "Muse-Glimmer server: checking…"
        case .stopped:  return "Muse-Glimmer server: stopped"
        }
    }

    private func litellmTitle() -> String {
        switch litellmState {
        case .running:  return "LiteLLM gateway: running on :\(litellmPort)"
        case .loading:  return "LiteLLM gateway: starting containers…"
        case .starting: return "LiteLLM gateway: starting…"
        case .stopping: return "LiteLLM gateway: stopping…"
        case .unknown:  return "LiteLLM gateway: checking…"
        case .stopped:  return "LiteLLM gateway: stopped"
        }
    }

    private func aiControlTitle() -> String {
        switch aiControlState {
        case .running:  return "AI Control gateway: running on :\(aiControlPort)"
        case .loading:  return "AI Control gateway: starting containers…"
        case .starting: return "AI Control gateway: starting…"
        case .stopping: return "AI Control gateway: stopping…"
        case .unknown:  return "AI Control gateway: checking…"
        case .stopped:  return "AI Control gateway: stopped"
        }
    }

    private func warpTitle() -> String {
        switch warpState {
        case .running:          return "Cloudflare WARP: connected"
        case .starting:         return "Cloudflare WARP: connecting…"
        case .stopping:         return "Cloudflare WARP: disconnecting…"
        case .unknown:          return "Cloudflare WARP: checking…"
        case .stopped, .loading: return "Cloudflare WARP: disconnected"
        }
    }

    private func refresh() {
        dispatchPrecondition(condition: .onQueue(.main))

        menuItems["dockerStatus"]?.title = dockerTitle()
        menuItems["modelStatus"]?.title = modelTitle()
        menuItems["llamacppStatus"]?.title = llamacppTitle()
        menuItems["litertStatus"]?.title = litertTitle()
        menuItems["museStatus"]?.title = museTitle()
        menuItems["litellmStatus"]?.title = litellmTitle()
        menuItems["aiControlStatus"]?.title = aiControlTitle()
        menuItems["warpStatus"]?.title = warpTitle()
        windowLabels["dockerStatus"]?.stringValue = dockerTitle()
        windowLabels["modelStatus"]?.stringValue = modelTitle()
        windowLabels["llamacppStatus"]?.stringValue = llamacppTitle()
        windowLabels["litertStatus"]?.stringValue = litertTitle()
        windowLabels["museStatus"]?.stringValue = museTitle()
        windowLabels["litellmStatus"]?.stringValue = litellmTitle()
        windowLabels["aiControlStatus"]?.stringValue = aiControlTitle()
        windowLabels["warpStatus"]?.stringValue = warpTitle()

        let dockerBusy = dockerState == .starting || dockerState == .stopping
        let modelBusy = modelState == .starting || modelState == .stopping
        let llamacppBusy = llamacppState == .starting || llamacppState == .stopping
        let litertBusy = litertState == .starting || litertState == .stopping
        let museBusy = museState == .starting || museState == .stopping
        let litellmBusy = litellmState == .starting || litellmState == .stopping
        let aiControlBusy = aiControlState == .starting || aiControlState == .stopping
        let warpBusy = warpState == .starting || warpState == .stopping
        let dockerUp = dockerState == .running
        let modelUp = modelState == .running || modelState == .loading
        let llamacppUp = llamacppState == .running || llamacppState == .loading
        let litertUp = litertState == .running || litertState == .loading
        let museUp = museState == .running || museState == .loading
        let litellmUp = litellmState == .running || litellmState == .loading
        let aiControlUp = aiControlState == .running || aiControlState == .loading
        let warpUp = warpState == .running

        let enabled: [String: Bool] = [
            "dockerStart": !dockerBusy && !dockerUp,
            "dockerStop": !dockerBusy && (dockerUp || dockerDesktopOpen),
            "dockerRestart": !dockerBusy,
            "modelStart": !modelBusy && !modelUp,
            "modelStop": !modelBusy && modelUp,
            "modelOpen": modelUp,
            "llamacppStart": !llamacppBusy && !llamacppUp,
            "llamacppStop": !llamacppBusy && llamacppUp,
            "llamacppOpen": llamacppUp,
            "litertStart": !litertBusy && !litertUp,
            "litertStop": !litertBusy && litertUp,
            "museStart": !museBusy && !museUp,
            "museStop": !museBusy && museUp,
            // The gateway is a Docker stack: no daemon, nothing to start.
            "litellmStart": !litellmBusy && !litellmUp && dockerUp,
            "litellmStop": !litellmBusy && litellmUp,
            "litellmRestart": !litellmBusy && litellmUp,
            "litellmOpen": litellmUp,
            "aiControlStart": !aiControlBusy && !aiControlUp && dockerUp,
            "aiControlStop": !aiControlBusy && aiControlUp,
            "aiControlRestart": !aiControlBusy && aiControlUp,
            "aiControlOpen": aiControlUp,
            "warpStart": !warpBusy && !warpUp,
            "warpStop": !warpBusy && warpUp,
        ]
        for (id, on) in enabled {
            menuItems[id]?.isEnabled = on
            windowButtons[id]?.isEnabled = on
        }

        // The icon carries the headline: a model running = filled, a model loading
        // = outline, otherwise dashed. Either model server counts.
        let anyRunning = modelState == .running || llamacppState == .running
        let anyUp = modelUp || llamacppUp
        let symbol = anyRunning
            ? "bolt.horizontal.circle.fill"
            : (anyUp ? "bolt.horizontal.circle" : "bolt.horizontal.circle.dashed")
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: modelTitle()) {
            image.isTemplate = true
            statusItem.button?.image = image
        } else {
            statusItem.button?.title = "AI Control"
        }
        statusItem.button?.toolTip = "\(dockerTitle())\n\(modelTitle())\n\(llamacppTitle())\n\(litertTitle())\n\(museTitle())\n\(litellmTitle())\n\(aiControlTitle())\n\(warpTitle())"
    }

    // MARK: - Probing

    private func tick() {
        tickCount += 1
        probeModel()
        probeLlamacpp()
        probeLitert()
        probeMuse()
        probeLitellm()
        probeAIControl()
        if tickCount % 2 == 0 { probeDocker() }   // docker info costs a fork; every 6 s is enough
        if tickCount % 2 == 0 { probeWarp() }     // warp-cli status costs a fork too
    }

    private func probeModel() {
        guard let url = URL(string: "http://127.0.0.1:\(modelPort)/health") else { return }
        session.dataTask(with: url) { [weak self] _, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                guard let self else { return }
                // Don't let a probe undo an action we just started.
                if self.modelState == .starting || self.modelState == .stopping { return }
                if code == 200 {
                    self.modelState = .running
                } else if code == 503 {
                    self.modelState = .loading
                } else {
                    self.modelState = .stopped
                }
                self.refresh()
            }
        }.resume()
    }

    private func probeLlamacpp() {
        guard let url = URL(string: "http://127.0.0.1:\(llamacppPort)/health") else { return }
        session.dataTask(with: url) { [weak self] _, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                guard let self else { return }
                // Don't let a probe undo an action we just started.
                if self.llamacppState == .starting || self.llamacppState == .stopping { return }
                if code == 200 {
                    self.llamacppState = .running
                } else if code == 503 {
                    self.llamacppState = .loading
                } else {
                    self.llamacppState = .stopped
                }
                self.refresh()
            }
        }.resume()
    }

    private func probeLitert() {
        // litert-lm serve has no /health; /v1/models answers as soon as it listens.
        guard let url = URL(string: "http://127.0.0.1:\(litertPort)/v1/models") else { return }
        session.dataTask(with: url) { [weak self] _, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                guard let self else { return }
                if self.litertState == .stopping { return }
                // start-litert.sh runs in the foreground, so its script only finishes
                // when the server exits: let a good probe end "starting…".
                if code == 200 {
                    self.litertState = .running
                } else if self.litertState != .starting {
                    self.litertState = .stopped
                }
                self.refresh()
            }
        }.resume()
    }

    private func probeMuse() {
        // llama-server answers /v1/models with 200 once the model is loaded.
        guard let url = URL(string: "http://127.0.0.1:\(musePort)/v1/models") else { return }
        session.dataTask(with: url) { [weak self] _, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                guard let self else { return }
                if self.museState == .stopping { return }
                // start-muse.sh runs in the foreground, so its script only finishes
                // when the server exits: let a good probe end "starting…".
                if code == 200 {
                    self.museState = .running
                } else if self.museState != .starting {
                    self.museState = .stopped
                }
                self.refresh()
            }
        }.resume()
    }

    private func probeLitellm() {
        // /health/liveliness answers without the master key; /health wants auth.
        guard let url = URL(string: "http://127.0.0.1:\(litellmPort)/health/liveliness") else { return }
        session.dataTask(with: url) { [weak self] _, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                guard let self else { return }
                if self.litellmState == .starting || self.litellmState == .stopping { return }
                if code == 200 {
                    self.litellmState = .running
                } else if code == 503 {
                    self.litellmState = .loading
                } else {
                    self.litellmState = .stopped
                }
                self.refresh()
            }
        }.resume()
    }

    private func probeAIControl() {
        // Same LiteLLM image, so the same unauthenticated liveliness endpoint.
        guard let url = URL(string: "http://127.0.0.1:\(aiControlPort)/health/liveliness") else { return }
        session.dataTask(with: url) { [weak self] _, response, _ in
            let code = (response as? HTTPURLResponse)?.statusCode
            DispatchQueue.main.async {
                guard let self else { return }
                if self.aiControlState == .starting || self.aiControlState == .stopping { return }
                if code == 200 {
                    self.aiControlState = .running
                } else if code == 503 {
                    self.aiControlState = .loading
                } else {
                    self.aiControlState = .stopped
                }
                self.refresh()
            }
        }.resume()
    }

    private func probeDocker() {
        guard !dockerProbeRunning else { return }
        if dockerState == .starting || dockerState == .stopping { return }
        dockerProbeRunning = true

        let desktopOpen = !NSRunningApplication
            .runningApplications(withBundleIdentifier: "com.docker.docker").isEmpty

        DispatchQueue.global(qos: .utility).async { [weak self] in
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = searchPath + ":" + (env["PATH"] ?? "")

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["docker", "info", "--format", "{{.ServerVersion}}"]
            process.environment = env
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice

            var version: String?
            do {
                try process.run()
                // Never let a wedged daemon block the probe forever.
                DispatchQueue.global().asyncAfter(deadline: .now() + 6) {
                    if process.isRunning { process.terminate() }
                }
                process.waitUntilExit()
                if process.terminationStatus == 0 {
                    let data = out.fileHandleForReading.readDataToEndOfFile()
                    let text = String(decoding: data, as: UTF8.self)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    version = text.isEmpty ? nil : text
                }
            } catch {
                version = nil
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.dockerProbeRunning = false
                self.dockerDesktopOpen = desktopOpen
                self.dockerVersion = version
                if self.dockerState != .starting && self.dockerState != .stopping {
                    self.dockerState = version == nil ? .stopped : .running
                }
                self.refresh()
            }
        }
    }

    private func probeWarp() {
        guard !warpProbeRunning else { return }
        if warpState == .starting || warpState == .stopping { return }
        warpProbeRunning = true

        DispatchQueue.global(qos: .utility).async { [weak self] in
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = searchPath + ":" + (env["PATH"] ?? "")

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["warp-cli", "status"]
            process.environment = env
            let out = Pipe()
            process.standardOutput = out
            process.standardError = FileHandle.nullDevice

            // nil = warp-cli missing or failed; true/false = connected or not.
            var connected: Bool?
            do {
                try process.run()
                DispatchQueue.global().asyncAfter(deadline: .now() + 4) {
                    if process.isRunning { process.terminate() }
                }
                process.waitUntilExit()
                if process.terminationStatus == 0 {
                    let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    connected = text.contains("Connected") && !text.contains("Disconnected")
                }
            } catch {
                connected = nil
            }

            DispatchQueue.main.async {
                guard let self else { return }
                self.warpProbeRunning = false
                if self.warpState != .starting && self.warpState != .stopping {
                    switch connected {
                    case .some(true):  self.warpState = .running
                    case .some(false): self.warpState = .stopped
                    case .none:        self.warpState = .unknown
                    }
                }
                self.refresh()
            }
        }
    }

    // MARK: - Actions

    @objc private func startDocker() { runDocker("start") }
    @objc private func stopDocker() { runDocker("stop") }

    @objc private func restartDocker() {
        dockerState = .stopping
        refresh()
        run(script: "scripts/docker.sh", arguments: ["restart"], log: "docker") { [weak self] _ in
            guard let self else { return }
            self.dockerState = .unknown
            self.probeDocker()
        }
    }

    private func runDocker(_ action: String) {
        dockerState = action == "start" ? .starting : .stopping
        refresh()
        run(script: "scripts/docker.sh", arguments: [action], log: "docker") { [weak self] _ in
            guard let self else { return }
            self.dockerState = .unknown
            self.probeDocker()
        }
    }

    @objc private func startModel() {
        modelState = .starting
        refresh()
        run(script: "scripts/start-vllm.sh", arguments: [], log: "model") { [weak self] _ in
            guard let self else { return }
            self.modelState = .unknown
            self.probeModel()
        }
    }

    @objc private func stopModel() {
        modelState = .stopping
        refresh()
        run(script: "scripts/stop.sh", arguments: [], log: "model") { [weak self] _ in
            guard let self else { return }
            self.modelState = .unknown
            self.probeModel()
        }
    }

    @objc private func startLlamacpp() {
        llamacppState = .starting
        refresh()
        run(script: "scripts/start-th.sh", arguments: [], log: "llamacpp") { [weak self] _ in
            guard let self else { return }
            self.llamacppState = .unknown
            self.probeLlamacpp()
        }
    }

    @objc private func stopLlamacpp() {
        llamacppState = .stopping
        refresh()
        run(script: "scripts/stop-th.sh", arguments: [], log: "llamacpp") { [weak self] _ in
            guard let self else { return }
            self.llamacppState = .unknown
            self.probeLlamacpp()
        }
    }

    @objc private func startLitert() {
        litertState = .starting
        refresh()
        run(script: "scripts/start-litert.sh", arguments: [], log: "litert") { [weak self] _ in
            guard let self else { return }
            // Runs when the server exits (or fails to start).
            if self.litertState == .stopping { return }
            self.litertState = .unknown
            self.probeLitert()
        }
    }

    @objc private func stopLitert() {
        litertState = .stopping
        refresh()
        run(script: "scripts/stop-litert.sh", arguments: [], log: "litert") { [weak self] _ in
            guard let self else { return }
            self.litertState = .unknown
            self.probeLitert()
        }
    }

    @objc private func startMuse() {
        museState = .starting
        refresh()
        run(script: "scripts/start-muse.sh", arguments: [], log: "muse") { [weak self] _ in
            guard let self else { return }
            // Runs when the server exits (or fails to start).
            if self.museState == .stopping { return }
            self.museState = .unknown
            self.probeMuse()
        }
    }

    @objc private func stopMuse() {
        museState = .stopping
        refresh()
        run(script: "scripts/stop-muse.sh", arguments: [], log: "muse") { [weak self] _ in
            guard let self else { return }
            self.museState = .unknown
            self.probeMuse()
        }
    }

    @objc private func startLitellm() {
        litellmState = .starting
        refresh()
        run(script: "scripts/setup-litellm.sh", arguments: ["up"], log: "litellm") { [weak self] _ in
            guard let self else { return }
            self.litellmState = .unknown
            self.probeLitellm()
        }
    }

    @objc private func stopLitellm() {
        litellmState = .stopping
        refresh()
        run(script: "scripts/setup-litellm.sh", arguments: ["down"], log: "litellm") { [weak self] _ in
            guard let self else { return }
            self.litellmState = .unknown
            self.probeLitellm()
        }
    }

    @objc private func restartLitellm() {
        litellmState = .stopping
        refresh()
        run(script: "scripts/setup-litellm.sh", arguments: ["restart"], log: "litellm") { [weak self] _ in
            guard let self else { return }
            self.litellmState = .unknown
            self.probeLitellm()
        }
    }

    @objc private func startAIControl() {
        aiControlState = .starting
        refresh()
        run(script: "scripts/setup-ai-control.sh", arguments: ["up"], log: "ai-control") { [weak self] _ in
            guard let self else { return }
            self.aiControlState = .unknown
            self.probeAIControl()
        }
    }

    @objc private func stopAIControl() {
        aiControlState = .stopping
        refresh()
        run(script: "scripts/setup-ai-control.sh", arguments: ["down"], log: "ai-control") { [weak self] _ in
            guard let self else { return }
            self.aiControlState = .unknown
            self.probeAIControl()
        }
    }

    @objc private func restartAIControl() {
        aiControlState = .stopping
        refresh()
        run(script: "scripts/setup-ai-control.sh", arguments: ["restart"], log: "ai-control") { [weak self] _ in
            guard let self else { return }
            self.aiControlState = .unknown
            self.probeAIControl()
        }
    }

    @objc private func stopAll() {
        // Stop both model servers, the gateway and Docker, then eject the models drive.
        modelState = .stopping
        llamacppState = .stopping
        litellmState = .stopping
        dockerState = .stopping
        refresh()
        run(script: "scripts/stop-all.sh", arguments: [], log: "stack") { [weak self] _ in
            guard let self else { return }
            self.modelState = .unknown
            self.llamacppState = .unknown
            self.litellmState = .unknown
            self.dockerState = .unknown
            self.probeModel()
            self.probeLlamacpp()
            self.probeLitellm()
            self.probeDocker()
        }
    }

    @objc private func startWarp() {
        warpState = .starting
        refresh()
        run(script: "scripts/start-cloulflare.sh", arguments: [], log: "warp") { [weak self] _ in
            guard let self else { return }
            self.warpState = .unknown
            self.probeWarp()
        }
    }

    @objc private func stopWarp() {
        warpState = .stopping
        refresh()
        run(script: "scripts/stop-cloulflare.sh", arguments: [], log: "warp") { [weak self] _ in
            guard let self else { return }
            self.warpState = .unknown
            self.probeWarp()
        }
    }

    @objc private func openLiteLLMUI() {
        guard let url = URL(string: "http://127.0.0.1:\(litellmPort)/ui") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openAIControlUI() {
        guard let url = URL(string: "http://127.0.0.1:\(aiControlPort)/ui") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openChatUI() {
        guard let url = URL(string: "http://127.0.0.1:\(modelPort)") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openLlamacppUI() {
        guard let url = URL(string: "http://127.0.0.1:\(llamacppPort)") else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func openLogs() {
        NSWorkspace.shared.open(logDir)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Running a script

    private func run(script: String, arguments: [String], log name: String,
                     finished: @escaping (Int32) -> Void) {
        let handle = makeLogHandle(name)
        let path = repoRoot.appendingPathComponent(script).path

        guard FileManager.default.fileExists(atPath: path) else {
            writeTo(handle, "missing script: \(path)\n")
            try? handle.close()
            DispatchQueue.main.async { finished(-1) }
            return
        }

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath + ":" + (env["PATH"] ?? "")

        let process = Process()
        process.executableURL = URL(fileURLWithPath: script.hasSuffix(".zsh") ? "/bin/zsh" : "/bin/bash")
        process.arguments = [path] + arguments
        process.currentDirectoryURL = repoRoot
        process.environment = env
        process.standardOutput = handle
        process.standardError = handle
        process.terminationHandler = { proc in
            try? handle.close()
            DispatchQueue.main.async { finished(proc.terminationStatus) }
        }

        do {
            try process.run()
        } catch {
            writeTo(handle, "could not start \(script): \(error)\n")
            try? handle.close()
            DispatchQueue.main.async { finished(-1) }
        }
    }

}

// MARK: - Shared helpers

private func makeLogHandle(_ name: String) -> FileHandle {
    let url = logDir.appendingPathComponent("\(name).log")
    if !FileManager.default.fileExists(atPath: url.path) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
    }
    guard let handle = try? FileHandle(forWritingTo: url) else {
        return FileHandle.nullDevice
    }
    handle.seekToEndOfFile()
    let stamp = ISO8601DateFormatter().string(from: Date())
    writeTo(handle, "\n===== \(stamp) =====\n")
    return handle
}

private func writeTo(_ handle: FileHandle, _ text: String) {
    handle.write(Data(text.utf8))
}

// Headless mode, so the same commands can be used from Shortcuts.app, Automator or
// a shell alias:  "AI Control.app/Contents/MacOS/AIControl" --run model-start
private enum Headless {
    // A server that keeps running must not keep this command alive; docker.sh and
    // stop.sh finish on their own, so those are waited for and report a real status.
    static let detached: Set<String> = ["model-start", "llamacpp-start", "litert-start", "muse-start"]

    static let actions: [String: (script: String, arguments: [String], log: String)] = [
        "docker-start": ("scripts/docker.sh", ["start"], "docker"),
        "docker-stop": ("scripts/docker.sh", ["stop"], "docker"),
        "docker-restart": ("scripts/docker.sh", ["restart"], "docker"),
        "model-start": ("scripts/start-vllm.sh", [], "model"),
        "model-stop": ("scripts/stop.sh", [], "model"),
        "llamacpp-start": ("scripts/start-th.sh", [], "llamacpp"),
        "llamacpp-stop": ("scripts/stop-th.sh", [], "llamacpp"),
        "litert-start": ("scripts/start-litert.sh", [], "litert"),
        "litert-stop": ("scripts/stop-litert.sh", [], "litert"),
        "muse-start": ("scripts/start-muse.sh", [], "muse"),
        "muse-stop": ("scripts/stop-muse.sh", [], "muse"),
        "litellm-start": ("scripts/setup-litellm.sh", ["up"], "litellm"),
        "litellm-stop": ("scripts/setup-litellm.sh", ["down"], "litellm"),
        "litellm-restart": ("scripts/setup-litellm.sh", ["restart"], "litellm"),
        "ai-control-start": ("scripts/setup-ai-control.sh", ["up"], "ai-control"),
        "ai-control-stop": ("scripts/setup-ai-control.sh", ["down"], "ai-control"),
        "ai-control-restart": ("scripts/setup-ai-control.sh", ["restart"], "ai-control"),
        "warp-start": ("scripts/start-cloulflare.sh", [], "warp"),
        "warp-stop": ("scripts/stop-cloulflare.sh", [], "warp"),
        "stop-all": ("scripts/stop-all.sh", [], "stack"),
    ]

    static func execute(_ action: String) -> Int32 {
        guard let step = actions[action] else {
            writeTo(FileHandle.standardError, "usage: --run <\(actions.keys.sorted().joined(separator: "|"))>\n")
            return 64
        }
        let path = repoRoot.appendingPathComponent(step.script).path
        guard FileManager.default.fileExists(atPath: path) else {
            writeTo(FileHandle.standardError, "missing script: \(path)\n")
            return 66
        }

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = searchPath + ":" + (env["PATH"] ?? "")

        let handle = makeLogHandle(step.log)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: step.script.hasSuffix(".zsh") ? "/bin/zsh" : "/bin/bash")
        process.arguments = [path] + step.arguments
        process.currentDirectoryURL = repoRoot
        process.environment = env
        process.standardOutput = handle
        process.standardError = handle
        do {
            try process.run()
        } catch {
            writeTo(handle, "could not start \(step.script): \(error)\n")
            try? handle.close()
            return 70
        }
        if detached.contains(action) {
            // Let an immediate failure (missing model file, bad flags) show up, then
            // leave the server running and return.
            let deadline = Date().addingTimeInterval(3)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.1)
            }
            return process.isRunning ? 0 : process.terminationStatus
        }

        process.waitUntilExit()
        try? handle.close()
        return process.terminationStatus
    }
}

// MARK: - Entry point

let arguments = CommandLine.arguments
if arguments.count >= 3, arguments[1] == "--run" {
    exit(Headless.execute(arguments[2]))
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
