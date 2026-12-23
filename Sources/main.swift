import AppKit
import SwiftUI
import ServiceManagement

// `--dump` : affiche un relevé JSON puis quitte (diagnostic).
if CommandLine.arguments.contains("--dump") {
    let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted]; e.dateEncodingStrategy = .iso8601
    print(String(data: try! e.encode(Collector().read()), encoding: .utf8)!)
    exit(0)
}

final class Panel: NSPanel {
    override var canBecomeKey: Bool { true }
}
final class ClickThroughHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let store = Store()
    private let collector = Collector()
    private let accounts = Accounts()
    private let queue = DispatchQueue(label: "vigie.collect", qos: .utility)
    private var panel: Panel!
    private var item: NSStatusItem!
    private var anchor = CGPoint.zero      // centre du bord haut
    private var placing = false
    private var previous: [String: Status] = [:]

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 44),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.title = "Vigie IA"
        panel.delegate = self
        panel.contentView = ClickThroughHost(rootView: RootView(store: store, accounts: accounts) { [weak self] s in
            DispatchQueue.main.async { self?.fit(s) }
        })
        store.refresh = { [weak self] in self?.refreshNow() }
        restoreAnchor()
        fit(CGSize(width: 500, height: 44))
        panel.orderFrontRegardless()

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "binoculars.fill", accessibilityDescription: "Vigie IA")
        let menu = NSMenu(); menu.delegate = self; item.menu = menu

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.restoreAnchor(); self.fit(self.panel.frame.size)
        }
        // `--demo` : données fictives, aucune lecture de vos fichiers.
        let demo = CommandLine.arguments.contains("--demo")
        if demo { store.providers = Demo.providers() } else { refresh() }

        // `--snapshot fichier.png` : image de la barre (diagnostic, même écran verrouillé).
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            let path = CommandLine.arguments[i + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + (demo ? 2 : 30)) { [weak self] in
                guard let view = self?.panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                if demo { NSApp.terminate(nil) }
            }
        }
    }

    private func publish(_ data: [Provider]) {
        announce(data)
        var merged = data
        accounts.apply(to: &merged)
        store.providers = merged
    }

    // Bouton « Rafraîchir » : relit tout de suite les journaux et les comptes liés.
    private func refreshNow() {
        store.refreshing = true
        accounts.refreshIfStale(maxAge: 0)
        let started = Date()
        queue.async { [weak self] in
            guard let self else { return }
            let data = autoreleasepool { self.collector.read() }
            // Au moins une demi-seconde, pour que le clic se voie.
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, 0.5 - Date().timeIntervalSince(started))) {
                self.publish(data)
                self.store.refreshing = false
            }
        }
    }

    private func refresh() {
        queue.async { [weak self] in
            guard let self else { return }
            let data = autoreleasepool { self.collector.read() }
            DispatchQueue.main.async {
                self.accounts.refreshIfStale()
                self.publish(data)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.refresh() }
            }
        }
    }

    // Son discret quand une tâche se termine ou demande une réponse.
    private func announce(_ data: [Provider]) {
        var now: [String: Status] = [:]
        var sound: String?
        for p in data {
            for t in p.tasks {
                let key = p.id + t.id
                now[key] = t.status
                guard previous[key] == .running else { continue }
                if t.status == .waiting { sound = "Funk" } else if t.status == .done { sound = sound ?? "Glass" }
            }
        }
        previous = now
        if let sound, UserDefaults.standard.bool(forKey: "sound") { NSSound(named: sound)?.play() }
    }

    private var defaultAnchor: CGPoint {
        let f = NSScreen.screens.first?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(x: f.midX, y: f.maxY - 4)
    }
    private func restoreAnchor() {
        if let s = UserDefaults.standard.string(forKey: "anchor") {
            let p = NSPointFromString(s)
            if NSScreen.screens.contains(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(p) }) { anchor = p; return }
        }
        anchor = defaultAnchor
    }
    private func fit(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        var frame = NSRect(x: anchor.x - size.width / 2, y: anchor.y - size.height, width: size.width, height: size.height)
        if let v = (NSScreen.screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(anchor) } ?? NSScreen.main)?.visibleFrame {
            frame.origin.x = min(max(frame.origin.x, v.minX), v.maxX - size.width)
            frame.origin.y = max(frame.origin.y, v.minY)
        }
        placing = true
        panel.setFrame(frame.integral, display: true)
        panel.invalidateShadow()
        placing = false
    }
    func windowDidMove(_ notification: Notification) {
        guard !placing else { return }
        anchor = CGPoint(x: panel.frame.midX, y: panel.frame.maxY)
        UserDefaults.standard.set(NSStringFromPoint(anchor), forKey: "anchor")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for p in store.providers {
            menu.addItem(withTitle: "\(p.name) : \(p.status.label)\(p.appOpen ? "" : " (application fermée)")", action: nil, keyEquivalent: "")
        }
        menu.addItem(.separator())
        add(menu, store.collapsed ? "Rouvrir la barre" : "Réduire la barre", #selector(toggleCollapse))
        add(menu, panel.isVisible ? "Masquer complètement" : "Afficher la barre", #selector(toggleVisible))
        add(menu, "Rafraîchir", #selector(refreshFromMenu))
        add(menu, "Replacer en haut au centre", #selector(recenter))
        add(menu, "Son à la fin d’une tâche", #selector(toggleSound)).state = UserDefaults.standard.bool(forKey: "sound") ? .on : .off
        add(menu, "Lancer à l’ouverture de session", #selector(toggleLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        add(menu, "Quitter Vigie IA", #selector(quit))
    }
    @discardableResult private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let i = menu.addItem(withTitle: title, action: action, keyEquivalent: ""); i.target = self; return i
    }
    @objc private func toggleCollapse() { store.collapsed.toggle(); panel.orderFrontRegardless() }
    @objc private func toggleVisible() { if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() } }
    @objc private func recenter() {
        UserDefaults.standard.removeObject(forKey: "anchor")
        anchor = defaultAnchor; fit(panel.frame.size); panel.orderFrontRegardless()
    }
    @objc private func refreshFromMenu() { refreshNow() }
    @objc private func toggleSound() { UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "sound"), forKey: "sound") }
    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { NSAlert(error: error).runModal() }
    }
    @objc private func quit() { NSApp.terminate(nil) }

    // Relancer l'app depuis le Finder rouvre la barre.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        store.collapsed = false; panel.orderFrontRegardless(); return true
    }
}

let app = NSApplication.shared
// `--dock` : icône visible, pour les outils de test d'interface.
app.setActivationPolicy(CommandLine.arguments.contains("--dock") ? .regular : .accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
