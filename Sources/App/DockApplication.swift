import AppKit
import Darwin

private let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "CustomDock"
let dockStateDirectory = Bundle.main.bundleURL.deletingLastPathComponent()
    .appending(path: "state", directoryHint: .isDirectory)

@main
private final class DockApplication: NSObject, NSApplicationDelegate {
    private var controller: DockController?
    private var instanceLock: FileHandle?
    private var isReady = false
    private let ready = dockStateDirectory.appending(path: "ready")

    static func main() {
        let app = NSApplication.shared
        let delegate = DockApplication()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard !NSScreen.screens.isEmpty else { throw CocoaError(.featureUnsupported) }
            guard SystemDock.requestAccess() else {
                NSLog("%@ needs Accessibility permission to read the system Dock", appName)
                NSApp.terminate(nil)
                return
            }
            try FileManager.default.createDirectory(at: dockStateDirectory, withIntermediateDirectories: true)
            let lockPath = dockStateDirectory.appending(path: "panel.lock").path
            let descriptor = Darwin.open(lockPath, O_CREAT | O_WRONLY | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            let lock = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            instanceLock = lock
            controller = DockController { [weak self] in self?.markReady() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self, !isReady else { return }
                NSLog("%@ did not receive any items from the system Dock", appName)
                NSApp.terminate(nil)
            }
        } catch {
            NSLog("%@ startup: %@", appName, error.localizedDescription)
            NSApp.terminate(nil)
        }
    }

    private func markReady() {
        guard !isReady else { return }
        do {
            try "\(ProcessInfo.processInfo.processIdentifier)\n".write(to: ready, atomically: true, encoding: .utf8)
            isReady = true
        } catch {
            NSLog("%@ readiness: %@", appName, error.localizedDescription)
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let pid = try? String(contentsOf: ready, encoding: .utf8),
           pid.trimmingCharacters(in: .whitespacesAndNewlines) == String(ProcessInfo.processInfo.processIdentifier) {
            try? FileManager.default.removeItem(at: ready)
        }
    }
}
