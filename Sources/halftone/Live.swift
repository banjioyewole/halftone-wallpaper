import AppKit
import MetalKit

/// One borderless window per display, parked at desktop level (below Finder's icons, above the real wallpaper).
final class LiveController: NSObject, MTKViewDelegate {
    let store: ConfigStore
    let overrides: [String: String]
    let renderer: Renderer
    var windows: [NSWindow] = []
    let start = CACurrentMediaTime()
    var watcher: DispatchSourceFileSystemObject?
    var reloadPending = false

    init(store: ConfigStore, overrides: [String: String]) throws {
        self.store = store
        self.overrides = overrides
        let cfg = try store.load(overrides: overrides)
        renderer = try Renderer(config: cfg, sourceURL: store.resolve(cfg.source))
        super.init()
    }

    func run() {
        setlinebuf(stdout)  // so a log file keeps up
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        buildWindows()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.buildWindows()
        }
        watchConfig()
        signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
        for sig in [SIGINT, SIGTERM] {
            let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            s.setEventHandler { exit(0) }
            s.resume()
            signalSources.append(s)
        }
        print("halftone live: \(windows.count) display(s), config \(store.url.path). Ctrl-C to quit.")
        app.run()
    }
    private var signalSources: [DispatchSourceSignal] = []

    func buildWindows() {
        windows.forEach { $0.orderOut(nil) }
        windows = NSScreen.screens.map { screen in
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            w.ignoresMouseEvents = true
            w.isOpaque = true
            w.hasShadow = false
            w.backgroundColor = .black
            w.isReleasedWhenClosed = false

            let v = MTKView(frame: NSRect(origin: .zero, size: screen.frame.size), device: renderer.device)
            v.colorPixelFormat = Renderer.pixelFormat
            v.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            v.framebufferOnly = true
            v.autoResizeDrawable = true
            v.delegate = self
            w.contentView = v
            w.setFrame(screen.frame, display: true)
            w.orderFront(nil)

            // Stop drawing while the desktop is fully covered (full-screen apps, other Spaces).
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: w, queue: .main) { [weak self, weak w] _ in
                guard let w else { return }
                self?.updateDrawing(w)
            }
            return w
        }
        windows.forEach(updateDrawing)
    }

    /// Run the frame timer only while something moves and the desktop is visible. A still picture is drawn on request.
    func updateDrawing(_ w: NSWindow) {
        guard let v = w.contentView as? MTKView else { return }
        let animated = renderer.isAnimated
        v.preferredFramesPerSecond = max(1, renderer.config.fps)
        v.enableSetNeedsDisplay = !animated
        v.isPaused = !animated || !w.occlusionState.contains(.visible)
        if !animated { v.needsDisplay = true }
    }

    /// Watch the config's folder (editors and `halftone set` replace the file atomically).
    func watchConfig() {
        let dir = store.url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fd = open(dir.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in self?.scheduleReload() }
        src.setCancelHandler { close(fd) }
        src.resume()
        watcher = src
    }

    func scheduleReload() {
        guard !reloadPending else { return }
        reloadPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self else { return }
            self.reloadPending = false
            do {
                let cfg = try self.store.load(overrides: self.overrides)
                try self.renderer.update(config: cfg, sourceURL: self.store.resolve(cfg.source))
                self.windows.forEach(self.updateDrawing)
                print("reloaded config")
            } catch {
                fputs("config reload failed: \(error)\n", stderr)
            }
        }
    }

    // MARK: MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let cb = renderer.queue.makeCommandBuffer() else { return }
        let size = view.drawableSize
        renderer.encode(into: pass, commandBuffer: cb, width: Int(size.width), height: Int(size.height),
                        time: CACurrentMediaTime() - start)
        cb.present(drawable)
        cb.commit()
    }
}
