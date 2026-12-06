import AppKit
import Darwin

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

if !InstanceLock.acquire() {
    Log.write("Another instance is already running; exiting.")
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.run()