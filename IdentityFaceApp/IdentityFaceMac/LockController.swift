import AppKit
import ApplicationServices
import SwiftUI

/// Ventana sin bordes que sí puede recibir el teclado.
final class KeyWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Bloqueo total de la pantalla y bloqueos parciales (apps, archivos, atajos, notificaciones).
final class LockController {
    private(set) var isScreenLocked = false
    private var lockWindows: [NSWindow] = []
    private var lockContent: (() -> AnyView)?
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var partObservers: [NSObjectProtocol] = []
    private(set) var parts: Set<MacPart> = []
    private(set) var notificationsProblem: String?
    #if DEBUG
    private var escapeMonitor: Any?
    var onDebugEscape: (() -> Void)?
    #endif

    // MARK: - Bloqueo total

    /// Cubre todas las pantallas y desactiva Dock, menú, Cmd+Tab, Forzar salida y Cerrar sesión.
    func lockScreen<Content: View>(@ViewBuilder content: @escaping () -> Content) {
        lockContent = { AnyView(content()) }
        isScreenLocked = true
        NSApp.setActivationPolicy(.regular)
        buildWindows()
        applyKiosk()

        if observers.isEmpty {
            // Si algo le quita el foco, se recupera.
            observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isScreenLocked else { return }
                    self.applyKiosk()
                }
            })
            observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isScreenLocked else { return }
                    self.buildWindows()
                }
            })
        }

        #if DEBUG
        // Escape solo para desarrollo: Cmd + Opción + Mayús + U.
        if escapeMonitor == nil {
            escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if flags == [.command, .option, .shift], event.charactersIgnoringModifiers?.lowercased() == "u" {
                    self?.onDebugEscape?()
                    return nil
                }
                return event
            }
        }
        #endif
    }

    func unlockScreen() {
        isScreenLocked = false
        lockWindows.forEach { $0.orderOut(nil) }
        lockWindows = []
        NSApp.presentationOptions = []
        NSApp.setActivationPolicy(.accessory)
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        #if DEBUG
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        #endif
    }

    private func buildWindows() {
        lockWindows.forEach { $0.orderOut(nil) }
        lockWindows = NSScreen.screens.map { screen in
            let window = KeyWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.isOpaque = true
            window.backgroundColor = .black
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: lockContent?() ?? AnyView(Color.black))
            window.setFrame(screen.frame, display: true)
            window.makeKeyAndOrderFront(nil)
            return window
        }
    }

    private func applyKiosk() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.presentationOptions = [.hideDock, .hideMenuBar, .disableProcessSwitching, .disableForceQuit,
                                     .disableSessionTermination, .disableHideApplication, .disableAppleMenu]
        lockWindows.first?.makeKeyAndOrderFront(nil)
    }

    // MARK: - Bloqueos parciales

    func apply(parts newParts: Set<MacPart>) {
        let old = parts
        parts = newParts
        refreshWorkspaceRules()
        if newParts.contains(.shortcuts) != old.contains(.shortcuts) {
            newParts.contains(.shortcuts) ? ShortcutBlocker.start() : ShortcutBlocker.stop()
        }
        if newParts.contains(.notifications) != old.contains(.notifications) {
            setNotificationsSilenced(newParts.contains(.notifications))
        }
    }

    /// Apps: cierra las que se abran y oculta las que ya están. Archivos: oculta el Finder.
    private func refreshWorkspaceRules() {
        partObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        partObservers = []
        guard parts.contains(.apps) || parts.contains(.files) else { return }

        enforceNow()
        let center = NSWorkspace.shared.notificationCenter
        partObservers.append(center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self, let app, self.parts.contains(.apps), Self.isUserApp(app) else { return }
                app.terminate()
            }
        })
        partObservers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self, let app else { return }
                if app.bundleIdentifier == "com.apple.finder" {
                    if self.parts.contains(.files) { app.hide() }
                } else if self.parts.contains(.apps), Self.isUserApp(app) {
                    app.hide()
                }
            }
        })
    }

    private func enforceNow() {
        for app in NSWorkspace.shared.runningApplications {
            if app.bundleIdentifier == "com.apple.finder" {
                if parts.contains(.files) { app.hide() }
            } else if parts.contains(.apps), Self.isUserApp(app) {
                app.hide()
            }
        }
    }

    private static func isUserApp(_ app: NSRunningApplication) -> Bool {
        app.activationPolicy == .regular
            && app != NSRunningApplication.current
            && app.bundleIdentifier != "com.apple.finder"
            && app.bundleIdentifier != "com.apple.loginwindow"
    }

    /// macOS no deja activar "No molestar" desde código. Se usa la app Atajos:
    /// el usuario crea dos atajos con estos nombres (ver README).
    private func setNotificationsSilenced(_ on: Bool) {
        let name = on ? "FaceApp silenciar" : "FaceApp avisos"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] p in
            let ok = p.terminationStatus == 0
            Task { @MainActor in
                self?.notificationsProblem = ok ? nil : "Crea el atajo \"\(name)\" en la app Atajos para silenciar notificaciones."
            }
        }
        do { try process.run() } catch {
            notificationsProblem = "No se pudo abrir la app Atajos."
        }
    }

    // MARK: - Permisos

    static var accessibilityAllowed: Bool { AXIsProcessTrusted() }

    static func askForAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }
}

// MARK: - Atajos de teclado

/// Bloquea los atajos (Cmd, Control y Spotlight) con un "event tap". Necesita permiso de Accesibilidad.
enum ShortcutBlocker {
    nonisolated(unsafe) private static var tap: CFMachPort?
    nonisolated(unsafe) private static var source: CFRunLoopSource?

    static func start() {
        guard tap == nil else { return }
        guard LockController.accessibilityAllowed else {
            LockController.askForAccessibility()
            return
        }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue) | CGEventMask(1 << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: shortcutTapCallback, userInfo: nil)
        else { return }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    static func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
    }

    nonisolated static func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }
}

private nonisolated func shortcutTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        ShortcutBlocker.reenable()
        return Unmanaged.passUnretained(event)
    }
    let flags = event.flags
    if flags.contains(.maskCommand) || flags.contains(.maskControl) {
        return nil // se descarta el atajo
    }
    return Unmanaged.passUnretained(event)
}

// MARK: - Avisos flotantes

/// Ventanita flotante encima de todo (mensajes del iPhone y "Bienvenido").
final class FloatingPanel {
    private var panel: NSPanel?
    private var hideTask: Task<Void, Never>?

    func show<Content: View>(autoHideAfter seconds: Double? = nil, @ViewBuilder content: () -> Content) {
        hide()
        let host = NSHostingView(rootView: content())
        host.frame.size = host.fittingSize
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.contentView = host
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(NSPoint(x: f.midX - host.fittingSize.width / 2, y: f.maxY - host.fittingSize.height - 40))
        }
        panel.orderFrontRegardless()
        self.panel = panel
        if let seconds {
            hideTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { self?.hide() }
            }
        }
    }

    func hide() {
        hideTask?.cancel()
        panel?.orderOut(nil)
        panel = nil
    }
}
