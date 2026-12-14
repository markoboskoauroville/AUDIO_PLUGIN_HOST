// Audio Plugin Host (Mantra): the window that shows what the Python host does. Marko, 5.12.2026: "If I open the UI, I can
// see how you are processing sound, opening, closing, etc." It talks ONLY to the Python API (aphost, 127.0.0.1:8968):
// the live event stream, the open chain, a running job with its meters, the installed plugins. Python does the work.
// Opening this app starts the Python server when it is down; nothing starts at login. The window's X quits the app.
// Command line: --shot <png>  draws the window off screen (no server needed) and exits.
import AppKit
import SwiftUI

let VERSION = 16
let APP_NAME = "Audio Plugin Host (Mantra)"

@main
struct Main {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--shot"), i + 1 < args.count {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            let ok = Shot.render(to: args[i + 1])
            print(ok ? "shot \(args[i + 1])" : "shot failed")
            exit(ok ? 0 : 1)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    let model = HostModel()
    static weak var shared: AppDelegate?
    var skinObserver: NSObjectProtocol?

    /// v15: TOP (always on top), from the TOP button beside SKIN; remembered in "onTop"
    static func setOnTop(_ on: Bool) { shared?.window?.level = on ? .floating : .normal }

    func applicationDidFinishLaunching(_ n: Notification) {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 780),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = APP_NAME
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.minSize = NSSize(width: 520, height: 640)          // v10: narrow works (rack | automation take turns below 1000)
        AppDelegate.shared = self
        w.backgroundColor = Look.nsBg                        // v15: the SKIN in force (kits/audio-skins)
        w.level = UserDefaults.standard.bool(forKey: "onTop") ? .floating : .normal
        w.contentView = NSHostingView(rootView: SkinRoot(content: HostView(model: model)))
        skinObserver = NotificationCenter.default.addObserver(forName: .skinChanged, object: nil, queue: .main) { [weak self] _ in
            self?.window?.backgroundColor = Look.nsBg
            Lessons.setTheme(Look.lessonsTheme())
        }
        w.delegate = self
        w.center()
        w.setFrameAutosaveName("AudioPluginHostMain")
        window = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        enforceOneTitle()
        DispatchQueue.main.async { self.enforceOneTitle() }
        // v6 (Marko, 14.12.2026): the Lessons window, kit MANTRA_MANIFEST/kits/lessons-window; the cards stay in the private
        // clone SOURCE_OF_TRUTH_BOOKS_PRIVATE and are read at runtime, never bundled.
        Lessons.setup(appId: "audio-plugin-host", appName: APP_NAME, supportName: APP_NAME,
                      theme: Look.lessonsTheme())         // v15: an audio app, in the SKIN in force
        installMenu()
        model.start()
        Updater.checkAtStart()
    }

    /// v6: the menu bar: Lessons ⌘L and Quit ⌘Q
    func installMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(Lessons.menuItem())
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit \(APP_NAME)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = main
    }

    /// one title only (MANTRA_MANIFEST modules/one-title-only.md): the system title is never drawn
    func enforceOneTitle() {
        guard let w = window else { return }
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        if let bar = w.standardWindowButton(.closeButton)?.superview {
            for v in bar.subviews { if let t = v as? NSTextField, t.stringValue == w.title { t.isHidden = true } }
        }
    }

    func windowDidBecomeKey(_ n: Notification) { enforceOneTitle() }
    func windowDidResignKey(_ n: Notification) { enforceOneTitle() }
    func windowDidResize(_ n: Notification) { enforceOneTitle() }
    func windowDidEnterFullScreen(_ n: Notification) { enforceOneTitle() }
    func windowDidExitFullScreen(_ n: Notification) { enforceOneTitle() }
    func windowWillClose(_ n: Notification) { DispatchQueue.main.async { NSApp.terminate(nil) } }   // the X quits the app
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

enum Shot {
    static func render(to path: String) -> Bool {
        let m = HostModel()
        m.demo()
        let view = HostView(model: m).frame(width: 1240, height: 780)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1240, height: 780)
        let w = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1240, height: 780), styleMask: [.borderless],
                         backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.contentView = host
        w.orderFrontRegardless()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return false }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        return (try? png.write(to: URL(fileURLWithPath: path))) != nil
    }
}
