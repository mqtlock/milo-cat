import AppKit
import CatCore

// Picture helpers used by build.sh and the README, see Artwork.
let args = CommandLine.arguments
if args.count == 3, let make = Artwork.makers[args[1]] {
    Artwork.write(make(), to: args[2])
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
