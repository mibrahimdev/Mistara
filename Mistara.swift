// The state of the window, and the command line. `Mistara` with no command opens the window.
import AppKit
import SwiftUI

@MainActor final class Desk: ObservableObject {
    @Published var frames: [Frame] = []
    @Published var picked: String?
    @Published var search = ""
    @Published var grid = true
    @Published var step = 8.0
    @Published var allSpaces = false
    @Published var touch = false
    @Published var talk = false
    @Published var other: String?
    @Published var wipe = 0.5
    @Published var focus: Space?
    @Published var hover: CGPoint?
    @Published var pin: Node?
    @Published var loading = false
    @Published var tree: String?
    /// The worktrees of the open project on this Mac, and those of the other Mac.
    @Published var near: [String] = []
    @Published var far: [String] = []
    @Published var sources: [Source] = []
    /// The project has been read, so an empty list means that it has no previews.
    @Published var listed = false
    @Published var source: Source?
    @Published var live = false
    @Published var rendering: Source?
    @Published var started: Date?
    @Published var note = ""
    /// Other settings for the open preview, and if their panel is open.
    @Published var options = Options()
    @Published var choosing = false
    @Published var sheet = false
    @Published var zoom = 0.7
    /// The Mac set as host, if any. A project on this Mac needs no other Mac: `machine` is then this one.
    let team = Machine.chosen
    @Published var machine = Machine.chosen
    var base: URL?
    private var stamp = "", saved: Double?, again = false, looking = false

    var frame: Frame? { frames.first { $0.id == picked } }
    var twins: [Frame] { frame.map { f in frames.filter { $0.file == f.file && $0.id != f.id } } ?? [] }
    var shown: [(String, [Frame])] {
        let hit = frames.filter { search.isEmpty || "\($0.title) \($0.folder)".localizedCaseInsensitiveContains(search) }
        return Dictionary(grouping: hit, by: \.folder).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }.map { ($0.key, $0.value) }
    }
    private func path(_ s: Source) -> String { "/\(Machine.folder(tree!))/now/\(s.key)/" }
    private func optionsPath(_ s: Source) -> String { "/\(Machine.folder(tree!))/options/\(s.key)/" }
    func frames(of s: Source) -> [Frame] { let p = path(s); return frames.filter { $0.png.path.contains(p) } }
    func versions(of s: Source) -> [Frame] { let p = optionsPath(s); return Options.sorted(frames.filter { $0.png.path.contains(p) }, s.previews) }
    var marks: Marks { Marks(grid: grid ? step : nil, all: allSpaces, touch: touch, talk: talk) }
    var locales: [String] { frame?.standard.locales ?? Settings().locales }
    /// What the sheet shows: the versions if the open picture is one, else all previews of its file. In a plain folder: the open folder of pictures.
    var tiles: [Frame] {
        guard let f = frame else { return [] }
        let dir = f.png.deletingLastPathComponent()
        return Options.sorted(frames.filter { $0.png.deletingLastPathComponent() == dir }, source?.previews ?? [])
    }

    func begin() async {
        let r = await team.call(["trees"])
        far = r.code == 0 ? r.out.split(separator: "\n").map(String.init) : []
        if let h = team.host, r.code != 0, tree == nil { note = "No answer from \(h). Run `ssh \(h)` once in Terminal, or press Open… for a project on this Mac.\n\(r.out)" }
    }

    /// A folder with gradlew is a project on this Mac: it renders here. Any other folder holds pictures.
    func open(_ url: URL) {
        let u = url.resolvingSymlinksInPath()
        if FileManager.default.fileExists(atPath: u.appending(path: "gradlew").path) {
            if !CommandLine.arguments.contains("--shot") { UserDefaults.standard.set(u.path, forKey: "last") }
            return open(tree: u.path, on: Machine(host: nil))
        }
        (tree, sources, source, base) = (nil, [], nil, u)
        clear()
    }

    func open(tree t: String, on m: Machine) {
        machine = m
        (tree, sources, source, base, listed) = (t, [], nil, m.pictures, false)
        try? FileManager.default.createDirectory(at: m.pictures, withIntermediateDirectories: true)
        clear()
        Task {
            await list()
            if m.host == nil { near = await m.call(["trees", t]).out.split(separator: "\n").map(String.init) }
            note = await machine.fetch() ?? note
            stamp = ""
            refresh()
        }
    }

    private func clear() { (frames, picked, stamp, note) = ([], nil, "", ""); refresh() }

    private func list() async {
        guard let tree else { return }
        let r = await machine.call(["list", tree])
        guard tree == self.tree else { return }
        if let s = try? JSONDecoder().decode([Source].self, from: Data(r.out.utf8)) {
            // The list can come from another Mac, and a key becomes a folder that is deleted here: it must not lead out of the cache.
            sources = s.filter { !$0.key.split(separator: "/").contains("..") }
            listed = true
        } else { note = r.out }
    }

    /// The picked preview comes first, so its picture lands first. `one`: only the picked preview, for the live loop.
    func render(_ s: Source, one: Bool = false) {
        source = s
        guard let tree else { return }
        if rendering != nil { again = true; return }
        (rendering, started, note) = (s, nil, "")
        Task {
            // The file can have other previews now than when the project was opened. The live loop has just looked.
            if !one { await list() }
            guard let s = sources.first(where: { $0.id == s.id }) else { (rendering, again, note) = (nil, false, "\(s.name) has no previews any more."); return }
            source = s
            let mine = frame.flatMap { f in s.previews.first { s.owns(f.file, [$0]) } }
            let names = one && mine != nil ? [mine!] : [mine].compactMap { $0 } + s.previews.filter { $0 != mine }
            let mix = options
            // A version that is gone on the other Mac must not stay here.
            if !mix.empty, machine.host != nil { try? FileManager.default.removeItem(at: machine.pictures.appending(path: optionsPath(s))) }
            let r = await machine.call(["render", tree, s.id] + names + (mix.empty ? [] : mix.args)) { line in if line == "begun" { Task { @MainActor in self.started = Date() } } }
            let missing = await machine.fetch()
            rendering = nil
            note = missing ?? r.out.split(separator: "\n").filter { $0 != "begun" }.joined(separator: "\n")
            if r.code != 0, !frames(of: s).isEmpty { note = "Not rendered. The pictures are from an earlier render.\n" + note }
            stamp = ""
            if !mix.empty, r.code == 0 { picked = nil }
            refresh(then: s, options: !mix.empty && r.code == 0)
            if again { again = false; render(source ?? s, one: live) }
        }
    }

    /// Live: a saved Kotlin file renders the open preview again.
    func watch() {
        guard live, let tree, !looking else { if !live { saved = nil }; return }
        looking = true
        Task {
            defer { looking = false }
            guard let newest = machine.host == nil ? Source.newest(tree) : Double(await machine.call(["newest", tree]).out.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
            if let was = saved, newest > was {
                await list()
                if let s = source.flatMap({ o in sources.first { $0.id == o.id } }) { render(s, one: true) }
            }
            saved = newest
        }
    }

    /// Runs every second: a new render shows up without a click.
    func refresh(then s: Source? = nil, options: Bool = false) {
        guard let base, !loading else { return }
        let files = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.contentModificationDateKey])?.compactMap { $0 as? URL } ?? []
        let now = files.filter { ["png", "json"].contains($0.pathExtension) }
            .map { "\($0.path)\((try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0)" }.sorted().joined()
        guard now != stamp else { return }
        loading = true
        Task {
            let got = await Task.detached { Frame.load(base) }.value
            (frames, stamp, loading) = (got, now, false)
            let mine = tree.map { t in got.filter { $0.home == Machine.folder(t) } } ?? got
            if let s, tree != nil, options {
                let v = versions(of: s)
                pick(v.first?.id)
                sheet = v.count > 1
            } else if let s, tree != nil, !(frame.map { $0.png.path.contains(path(s)) } ?? false) { pick(frames(of: s).first?.id) }
            if frame == nil { pick(mine.max { $0.report.off.count < $1.report.off.count }?.id) }
        }
    }

    func pick(_ id: String?) {
        (picked, other, focus, pin) = (id, nil, nil, nil)
        if let id, tree != nil, let s = sources.first(where: { id.contains(path($0)) || id.contains(optionsPath($0)) }) { source = s }
    }

    func saveSheet() {
        guard let f = frame else { return }
        let p = NSSavePanel(), name = source.map(\.name) ?? (f.folder as NSString).lastPathComponent
        p.nameFieldStringValue = "\(name).png"
        guard p.runModal() == .OK, let u = p.url else { return }
        note = SheetPicture.save(tiles, title: "\(name) · \(f.side)", marks: marks, scale: max(zoom, 0.5), to: u) ? "Saved \(u.path)" : "The sheet was not saved: \(u.path)"
    }

    func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        if p.runModal() == .OK, let u = p.url { open(u) }
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let desk = Desk()
    var window: NSWindow!
    let args = Array(CommandLine.arguments.dropFirst())
    func value(_ k: String) -> String? { args.firstIndex(of: k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

    func applicationDidFinishLaunching(_: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Mistara"
        window.appearance = NSAppearance(named: .aqua)
        let view = NSHostingView(rootView: Window().environmentObject(desk))
        view.sizingOptions = []  // the content does not resize the window
        window.contentView = view
        window.contentMinSize = NSSize(width: 1180, height: 560)
        window.center()
        // The folder given, or the project that was open last time.
        if let t = value("--tree") { desk.open(tree: t, on: desk.team) } else if let f = args.first.flatMap({ $0.hasPrefix("/") ? $0 : nil }) ?? UserDefaults.standard.string(forKey: "last").flatMap({ FileManager.default.fileExists(atPath: $0) ? $0 : nil }) { desk.open(URL(fileURLWithPath: f)) }
        if let out = value("--shot") { shoot(out) } else { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

    /// `Mistara <folder> | --tree <project on the host> --shot out.png [--frame text] [--all] [--touch] [--talk] [--compare side] [--nogrid] [--render File] [--live seconds] [--sheetview] [--panel] [options]`: a picture of the window, never on screen.
    func shoot(_ out: String) {
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderBack(nil)
        Task {
            func nap(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
            var flags = args.filter { !$0.hasPrefix("-NS") }
            desk.options = (try? Options.take(&flags)) ?? Options()
            desk.choosing = args.contains("--panel")
            if let n = value("--render") {
                while !desk.listed, desk.note.isEmpty { await nap(50) }
                guard let s = desk.sources.first(where: { $0.name == n }) else { print("no \(n): \(desk.note)"); return NSApp.terminate(nil) }
                desk.render(s)
                while desk.rendering != nil { await nap(50) }
                print(desk.note)
            }
            if let n = value("--live").flatMap(Double.init) {
                desk.live = true
                let end = Date().addingTimeInterval(n)
                var last = desk.note
                while Date() < end { if desk.note != last, !desk.note.isEmpty { last = desk.note; print("live: \(last)") }; await nap(50) }
            }
            while desk.loading || (desk.base != nil && desk.frames.isEmpty && desk.note.isEmpty && !(desk.listed && desk.sources.isEmpty)) { await nap(100) }
            if let t = value("--frame") { desk.pick(desk.frames.first { "\($0.folder)/\($0.title)".localizedCaseInsensitiveContains(t) }?.id) }
            desk.allSpaces = args.contains("--all")
            desk.touch = args.contains("--touch")
            desk.talk = args.contains("--talk")
            desk.grid = !args.contains("--nogrid")
            if args.contains("--sheetview") { desk.sheet = true }
            if let c = value("--compare") { desk.other = desk.twins.first { $0.side == c }?.id }
            await nap(900)
            let v = window.contentView!, rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
            v.cacheDisplay(in: v.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            NSApp.terminate(nil)
        }
    }
}

@main enum Main {
    @MainActor static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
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
