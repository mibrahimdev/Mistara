// The app's entry point: a command line (Mistara.app doubles as the CLI on a Mac), or the window.
import AppKit
import Foundation
import MistaraCore
import SwiftUI

@main enum Main {
    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        // The sheet picture is drawn by the window's code; the command line asks for it through here.
        SheetSaver.save = { frames, title, to in await MainActor.run { SheetPicture.save(frames, title: title, to: to) } }
        let args = Array(CommandLine.arguments.dropFirst())
        if let c = args.first, let run = Command.all[c] {
            Task.detached { exit(await run(Array(args.dropFirst()))) }
            // Not dispatchMain: a sheet is drawn on the main thread.
            while true { RunLoop.main.run(mode: .default, before: .distantFuture) }
        }
        // The window takes a folder, or its own two flags. macOS adds some with one dash.
        if let c = args.first, !c.hasPrefix("/"), !["--tree", "--shot"].contains(c), !c.hasPrefix("-") || c.hasPrefix("--") {
            print("Mistara does not know \"\(c)\".\n\(Command.help)")
            exit(2)
        }
        let app = NSApplication.shared, d = Delegate()
        app.setActivationPolicy(args.contains("--shot") ? .accessory : .regular)
        app.delegate = d
        let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu()
        sub.addItem(withTitle: "Quit Mistara", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = sub; menu.addItem(item); app.mainMenu = menu
        withExtendedLifetime(d) { app.run() }
    }
}
