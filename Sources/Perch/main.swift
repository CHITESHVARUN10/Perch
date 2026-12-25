import AppKit
import DisplayKit

if CommandLine.arguments.contains("--list") {
    for display in Display.online() {
        let current = display.currentMode
        print("Display \(display.id)")
        for mode in display.modes.selectable {
            print(current?.looksSame(as: mode) == true ? " *" : "  ", mode.sizeLabel, "\(mode.hertz) Hz", mode.isHiDPI ? "HiDPI" : "")
        }
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
