import AppKit
import Darwin

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

if !InstanceLock.acquire() {
    Log.write("Another instance is already running (or lock failed); signaling and exiting.")
    DistributedNotificationCenter.default().post(
        name: AppNotification.secondInstance,
        object: nil
    )
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.run()