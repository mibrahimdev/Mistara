// The command line: what the window asks a Mac for, and the text report for an agent, so nobody has to read a picture.
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// How a sheet picture is saved, set by the app (the window draws it). Nil on Linux, where there is no window.
public enum SheetSaver {
    public static var save: (@Sendable ([Frame], String, URL) async -> Bool)?
    /// Whether this build can draw a sheet at all.
    public static let supported: Bool = {
        #if canImport(SwiftUI)
        return true
        #else
        return false
        #endif
    }()
}

public enum Command {
    /// One source of truth (Version.swift / VERSION), so `--version` works outside a bundle too.
    public static let version = MistaraVersion.current
    public static let help = """
    A <project> is a folder with a gradlew, such as `.`
    Mistara review <project> <File> [Preview ...] [--against <project>] [--outline] [--keep] [--sheet file.png] [options]
        Renders the previews of one Kotlin file and prints what is off, as text.
        --against  compare with the same previews of another worktree or clone, for a PR; without it, with the last render
        --outline  add every element: name, file:line, width x height @ left,top, text (dp)
        --keep     do not render, read the last pictures
        --sheet    save all pictures on one sheet, with names and red marks
        --gradle   render with Gradle, also when only a few Kotlin files changed
        Options render versions with other settings, in every combination, and leave the project's files alone:
    \(Options.help)
        Exit 0: nothing off. 1: something is off. 2: it did not render, or could not check everything.
    Mistara check <folder>      the same findings for a folder of PNG + JSON
    Mistara trees <project>     its worktrees, last used first
    Mistara list <project>      its files with previews, as JSON
    Mistara --version
    """

    public static let all: [String: @Sendable ([String]) async -> Int32] = [
        "--version": { _ in print("Mistara \(version)"); return 0 },
        "help": { _ in print(help); return 0 }, "--help": { _ in print(help); return 0 }, "-h": { _ in print(help); return 0 },
        "trees": { a in
            let all = await trees(a.first.map(tree) ?? Machine.repo)
            all.forEach { print($0) }
            return all.isEmpty ? 2 : 0
        },
        "list": { a in
            guard let t = a.first, let d = try? JSONEncoder().encode(Source.read(tree(t))) else { return 2 }
            print(String(decoding: d, as: UTF8.self))
            return 0
        },
        "newest": { a in
            guard let n = a.first.flatMap({ Source.newest(tree($0)) }) else { return 2 }
            print(n)
            return 0
        },
        "render": { a in
            var a = a
            let o: Options
            do { o = try Options.take(&a) } catch { print((error as? Settings.Bad)?.why ?? "\(error)"); return 2 }
            a.removeAll { $0 == "--gradle" }
            let s: Source, names: [String]
            do { (s, names) = try find(a) } catch { print((error as? Settings.Bad)?.why ?? "\(error)"); return 2 }
            /// After a render that worked; an error says it itself.
            func age() { if let old = Quick.old(tree(a[0]), Machine.cache.appending(path: Machine.folder(tree(a[0])))) { print("NOTE \(old)") } }
            if !o.empty {
                let r = await Renderer.run(s, names, o, tree: tree(a[0])) { print("begun") }
                print(([r.error ?? "\(s.name): \(r.count) versions in " + String(format: "%.1f s", r.seconds) + (Quick.used ? ", without Gradle" : "")] + r.notes).joined(separator: "\n"))
                if r.error == nil { age() }
                return r.error == nil ? 0 : 2
            }
            let r = await Renderer.run(s, names, tree: tree(a[0])) { print("begun") }
            print(r.error ?? "\(s.name): \(names.count) rendered in " + String(format: "%.1f s", r.seconds) + (Quick.used ? ", without Gradle" : ""))
            if r.error == nil { age() }
            return r.error == nil ? 0 : 2
        },
        // For test.sh: the calls that take what is inside them away from TalkBack.
        "cleared": { a in
            print(Source.marks(tree(a.first ?? ".")).cleared.sorted().joined(separator: " "))
            return 0
        },
        // For test.sh: the window size classes of the chosen screens.
        "classes": { a in
            var a = a
            guard let o = try? Options.take(&a) else { return 2 }
            print(o.classes.joined(separator: "\n"))
            return 0
        },
        // For test.sh: the versions that options make of one preview function in a list from `android preview list --format=json`.
        "plan": { a in
            var a = a
            guard let o = try? Options.take(&a), a.count == 2, let written = try? Renderer.read(Data(contentsOf: URL(fileURLWithPath: a[0])))[a[1]] else { return 2 }
            for v in o.versions("", written) { print("\(v.control.map { "control \($0.rawValue)" } ?? "\(v.title) · \(Options.label(v.picks))"): \(Options.annotation(v.params))") }
            return 0
        },
        "review": review,
        "check": { a in
            guard a.count == 1, !a[0].hasPrefix("--") else { print(help); return 2 }
            let all = Frame.load(URL(fileURLWithPath: a[0]).resolvingSymlinksInPath())
            guard !all.isEmpty else { print("No PNG pictures in \(a[0])"); return 2 }
            return findings(all)
        },
    ]

    static func tree(_ t: String) -> String { t == "." || t.contains("/") || Machine.repo.isEmpty ? URL(fileURLWithPath: t).standardizedFileURL.path : "\(Machine.repo)/.worktrees/\(t)" }

    /// The worktrees of a project. One whose gradlew is not at the top of its repo is listed alone.
    static func trees(_ project: String) async -> [String] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: "\(project)/gradlew") || fm.fileExists(atPath: "\(project)/.git") else { return [] }
        func used(_ t: String) -> Date {
            let link = (try? String(contentsOfFile: "\(t)/.git", encoding: .utf8))?.dropFirst("gitdir: ".count).trimmingCharacters(in: .whitespacesAndNewlines)
            return (try? fm.attributesOfItem(atPath: "\(link ?? "\(t)/.git")/index"))?[.modificationDate] as? Date ?? .distantPast
        }
        let all = await Machine.run(Platform.systemTool("git"), ["-C", project, "worktree", "list", "--porcelain"]).out.split(separator: "\n").filter { $0.hasPrefix("worktree ") }
            .map { String($0.dropFirst(9)) }.filter { fm.fileExists(atPath: "\($0)/gradlew") }
        return all.isEmpty ? [project] : all.map { ($0, used($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// The file and its previews that a command names: <project> <File> [Preview ...]. Nothing that is not there is left out in silence.
    static func find(_ a: [String]) throws -> (Source, [String]) {
        if let bad = a.first(where: { $0.hasPrefix("--") }) { throw Settings.Bad(why: "\(bad) is not an option, or it needs a value. See `mistara help`.") }
        guard a.count > 1 else { throw Settings.Bad(why: help) }
        let t = tree(a[0]), list = Source.read(t), found = Source.named(a[1], in: list)
        guard FileManager.default.fileExists(atPath: t + "/gradlew") else { throw Settings.Bad(why: "\(t) is not a project: it has no gradlew") }
        guard let s = found.first else { throw Settings.Bad(why: "No file \(a[1]) with previews in \(t). Files: \(list.map(\.name).joined(separator: " "))") }
        guard found.count == 1 else { throw Settings.Bad(why: "\(found.count) files are called \(a[1]). Name one by its path:\n\(found.map(\.id).joined(separator: "\n"))") }
        let gone = a[2...].filter { !s.previews.contains($0) }
        guard gone.isEmpty else { throw Settings.Bad(why: "No preview \(gone.joined(separator: ", ")). \(s.name) has: \(s.previews.joined(separator: " "))") }
        return (s, a.count > 2 ? Array(a[2...]) : s.previews)
    }

    @Sendable static func review(_ a: [String]) async -> Int32 {
        var names = a, against: String?, sheet: String?
        let o: Options
        do { o = try Options.take(&names) } catch { print((error as? Settings.Bad)?.why ?? "\(error)"); return 2 }
        if let i = names.firstIndex(of: "--sheet"), i + 1 < names.count { sheet = names[i + 1]; names.removeSubrange(i...i + 1) }
        if sheet != nil, SheetSaver.save == nil { print(Platform.isMacOS ? "--sheet requires Mistara.app." : "--sheet is not supported on Linux yet."); return 2 }
        if let i = names.firstIndex(of: "--against"), i + 1 < names.count { against = tree(names[i + 1]); names.removeSubrange(i...i + 1) }
        let outline = names.contains("--outline"), keep = names.contains("--keep")
        names.removeAll(where: ["--outline", "--keep", "--gradle"].contains)
        let s: Source, want: [String]
        do { let f = try find(names); (s, want) = (f.0, f.0.previews.filter(f.1.contains)) } catch { print((error as? Settings.Bad)?.why ?? "\(error)"); return 2 }
        let t = tree(names[0])
        func load(_ tree: String, _ part: String) -> [Frame] {
            Frame.load(Machine.cache.appending(path: "\(Machine.folder(tree))/\(part)/\(s.key)")).filter { s.owns($0.file, want) }
        }
        if !keep {
            /// The error, if any. What the options could not do is printed.
            func render(_ s: Source, _ names: [String], _ tree: String) async -> String? {
                if o.empty { return await Renderer.run(s, names, tree: tree).error }
                let r = await Renderer.run(s, names, o, tree: tree)
                if r.error == nil { r.notes.forEach { print("NOTE \($0)") } }
                return r.error
            }
            if let e = await render(s, want, t) { print("NOT RENDERED\n\(e)"); return 2 }
            if let other = against {
                guard let there = Source.read(other).first(where: { $0.key == s.key }) else { print("\(s.name) has no previews in \(other)"); return 2 }
                if let e = await render(there, there.previews.filter(want.contains), other) { print("NOT RENDERED in \(other)\n\(e)"); return 2 }
            }
        }
        let part = o.empty ? "now" : "options", now = Options.sorted(load(t, part), s.previews)
        guard !now.isEmpty else { print("no pictures of \(s.name) yet, run without --keep"); return 2 }
        print((["\(s.module) \(s.name)"] + o.classes).joined(separator: "\n"))
        if let old = Quick.old(t, Machine.cache.appending(path: Machine.folder(t))) { print("NOTE \(old)") }
        let code = findings(now, asked: !o.empty)
        if against != nil || o.empty { changes(now, against.map { load($0, part) } ?? load(t, "before"), against.map { Platform.lastComponent($0) } ?? "last render") }
        if let sheet {
            guard let save = SheetSaver.save, await save(now, "\(s.name) · \(Platform.lastComponent(t))", URL(fileURLWithPath: sheet)) else { print("The sheet was not saved: \(sheet)"); return 2 }
            print("SHEET \(sheet)")
        }
        if outline { now.forEach { f in print("\nOUTLINE \(f.title)"); f.root.map { show($0, nil, 0) } } }
        return code
    }

    /// One line per finding, with the previews that have it. `asked`: the render had options, so every text must have said whether it fits.
    @discardableResult static func findings(_ frames: [Frame], asked options: Bool = false) -> Int32 {
        let read = frames.filter { $0.root != nil }, standard = frames.first?.standard ?? Settings()
        func plain(_ v: Double) -> String { v == v.rounded() ? "\(Int(v))" : "\(v)" }
        var off: [String: [String]] = [:], small: [String: [String]] = [:], silent: [String: [String]] = [:], faint: [String: [String]] = [:], cut: [String: [String]] = [:], text = cut, unseen: [String: Set<String>] = [:]
        for f in read {
            // One line for the sides of one element that share a value.
            for (_, g) in Dictionary(grouping: f.report.off, by: { "\($0.text) \($0.name) \($0.kind.split(separator: " ")[0]) \($0.place)" }) {
                let sides = ["top", "bottom", "left", "right"].filter { s in g.contains { $0.kind.hasSuffix(s) } }.joined(separator: "+")
                off["\(g[0].text) \(g[0].name) \(g[0].kind.split(separator: " ")[0])\(sides.isEmpty ? "" : " " + sides) \(g[0].place)", default: []].append(f.title)
            }
            for t in f.report.targets { small[String(format: "%.0fx%.0f ", t.box.w, t.box.h) + "\(t.name) \(t.place)", default: []].append(f.title) }
            for t in f.report.silent { silent["\(t.name) \(t.place)", default: []].append(f.title) }
            for t in f.report.cut { cut["\(t.name): \(t.why) \(t.place)", default: []].append(f.title) }
            let contrast = Pixels(f.bitmap)?.faint(f)
            for c in contrast?.faint ?? [] { faint[c, default: []].append(f.title) }
            for c in contrast?.unseen ?? [] { unseen[f.title, default: []].insert(c) }
        }
        // A check that had nothing to read must not say "none".
        var gaps: [String] = []
        let loose = read.count(where: { !$0.dense })
        if frames.count > read.count { gaps.append("\(frames.count - read.count) pictures have no tree of elements beside them. Render with `android preview render --component-tree`.") }
        if loose > 0 { gaps.append("\(loose) trees do not say their density (densityDpi): their sizes in dp are not known.") }
        let strange = read.filter { !$0.strange.isEmpty }
        if !strange.isEmpty { gaps.append("\(strange.count) trees are not as Mistara knows them: \(Set(strange.flatMap(\.strange)).sorted().joined(separator: ", ")). A newer `android` can write them in another way. The README has the version that Mistara was tried with.") }
        if read.contains(where: \.hasText), !read.contains(where: \.hasMeaning), standard.cleared.isEmpty { gaps.append("The trees have no semantics that Mistara can read: touch sizes, names and contrast cannot be checked.") }
        let accepted = read.reduce(0) { $0 + $1.report.accepted }, asked = read.compactMap(\.report.texts).count, needs = options ? "" : ", it needs an option such as --font 1,2"
        if options, asked < read.count { gaps.append("\(read.count - asked) pictures did not say whether their texts fit and their buttons have room. Render again with --gradle.") }
        if !unseen.isEmpty {
            let who = unseen.keys.sorted()
            gaps.append("The contrast of \(unseen.values.reduce(Set()) { $0.union($1) }.count) texts, which stand on nothing, in \(who.prefix(4).joined(separator: "; "))\(who.count > 4 ? "; +\(who.count - 4)" : ""). Give the preview a ground, such as showBackground = true.")
        }
        for f in read { for t in f.report.texts ?? [] { text["\(t.name) \(t.why) \(t.place)", default: []].append(f.title) } }
        print("\(read.count) previews, \(read.reduce(0) { $0 + $1.report.spaces.count }) spaces" + (frames.count > read.count ? ", \(frames.count - read.count) pictures with no tree" : ""))
        gaps.forEach { print("NOT CHECKED \($0)") }
        guard !read.isEmpty else { return 2 }
        for (head, d) in [("SPACE off the scale \(standard.scale.map(plain).joined(separator: " ")) dp" + (accepted > 0 ? ", without \(accepted) accepted" : ""), off), ("TOUCH under \(plain(standard.touch)) dp", small), ("CUT OFF or squeezed", cut), ("TEXT that breaks in a word, ends in … or is cut", text), ("TALKBACK reads no name", silent), ("CONTRAST under 4.5 (large text may go to 3)", faint)] {
            if head.hasPrefix("TEXT"), asked < read.count { print("\(head): not checked\(asked > 0 ? " in \(read.count - asked) pictures" : "")\(needs)"); if asked == 0 { continue } }
            print("\(head): \(d.isEmpty ? "none" : "\(d.count)")" + (head.hasPrefix("CUT") && asked < read.count ? ". A button with no room at all is not checked\(needs)" : ""))
            show(d, of: read.count)
        }
        if !gaps.isEmpty { return 2 }
        return off.isEmpty && small.isEmpty && cut.isEmpty && text.isEmpty && silent.isEmpty && faint.isEmpty ? 0 : 1
    }

    static func show(_ d: [String: [String]], of all: Int) {
        for (k, v) in d.sorted(by: { ($1.value.count, $0.key) < ($0.value.count, $1.key) }) {
            var seen: Set<String> = [], who: [String] = []
            for x in v where seen.insert(x).inserted { who.append(x) }
            print("  \(k) | " + (who.count == all && all > 1 ? "all" : who.prefix(4).joined(separator: "; ") + (who.count > 4 ? "; +\(who.count - 4)" : "")))
        }
    }

    static func changes(_ now: [Frame], _ old: [Frame], _ name: String) {
        guard !old.isEmpty else { return print("CHANGED since \(name): nothing to compare with") }
        var why: [String: [(title: String, x: Double, y: Double)]] = [:], seen: [String] = []
        for f in now {
            guard let o = old.first(where: { $0.file == f.file }) else { seen.append("\(f.title): new"); continue }
            let diff = Diff.causes(o.root, f.root), pixels = Pixels(f.bitmap).flatMap { p in Pixels(o.bitmap).flatMap { p.differs(from: $0, f.perDp) } }
            if diff.isEmpty, pixels == nil, o.size == f.size { continue }
            diff.forEach { why[$0.what, default: []].append((f.title, $0.x, $0.y)) }
            seen.append("\(f.title): " + (o.size == f.size ? pixels ?? "same picture" : String(format: "%.0fx%.0f > %.0fx%.0f", o.size.width, o.size.height, f.size.width, f.size.height)))
        }
        let gone = old.filter { o in !now.contains { $0.file == o.file } }.map { "\($0.title): gone" }
        print("CHANGED since \(name): " + (seen.isEmpty && gone.isEmpty ? "none" : "\(seen.count) of \(now.count) previews" + (gone.isEmpty ? "" : ", \(gone.count) gone")))
        seen += gone
        // One line per element: how often, and by how much from the smallest to the largest.
        func span(_ v: [Double]) -> String {
            let a = Int(v.min()!.rounded()), b = Int(v.max()!.rounded())
            return a == b ? String(format: "%+d", a) : String(format: "%+d..%+d", a, b)
        }
        show(Dictionary(uniqueKeysWithValues: why.map { k, v in ("\(k) \(span(v.map(\.x))) x \(span(v.map(\.y)))" + (v.count > 1 ? ", \(v.count) times" : ""), v.map(\.title)) }), of: now.count)
        if !seen.isEmpty { print("PICTURES"); seen.forEach { print("  \($0)") } }
    }

    /// Elements only: a wrapper with the box of its parent and no words of its own is left out.
    static func show(_ n: Node, _ parent: Box?, _ depth: Int) {
        let tells = !n.place.isEmpty && n.box.w > 0 && (n.box != parent || !n.label.isEmpty || n.clickable)
        if tells { print(String(repeating: " ", count: depth) + "\(n.name) \(n.place) \(Diff.say(n.box))" + (n.label.isEmpty ? "" : " \"\(n.label)\"") + (n.clickable ? " tap" : "")) }
        n.kids.forEach { show($0, tells ? n.box : parent, tells ? depth + 1 : depth) }
    }
}

enum Diff {
    static func say(_ b: Box) -> String { String(format: "%.0fx%.0f@%.0f,%.0f", b.w, b.h, b.l, b.t) }

    /// The deepest elements that changed size, came or went. When there are any, what only moved because of them is left out.
    static func causes(_ a: Node?, _ b: Node?) -> [(what: String, x: Double, y: Double)] {
        var sizes: [(what: String, x: Double, y: Double)] = [], moves = sizes
        let near = 0.75
        func add(_ verb: String, _ n: Node, _ x: Double, _ y: Double) { if !n.place.isEmpty { sizes.append(("\(verb) \(n.name) \(n.place)", x, y)) } }
        func pair(_ a: Node, _ b: Node, _ dx: Double, _ dy: Double) -> Bool {
            let x = b.box.l - a.box.l, y = b.box.t - a.box.t, w = b.box.w - a.box.w, h = b.box.h - a.box.h
            var deeper = false, rest = a.kids, left: [Node] = []
            for k in b.kids {
                if let i = rest.firstIndex(where: { $0.name == k.name && $0.place.split(separator: ":").first == k.place.split(separator: ":").first }) { if pair(rest.remove(at: i), k, x, y) { deeper = true } } else { left.append(k) }
            }
            // The same thing under a new name: the ones that are left pair up in order.
            for k in left {
                if !rest.isEmpty { if pair(rest.removeFirst(), k, x, y) { deeper = true } } else if k.box.w > 0 { add("new", k, k.box.w, k.box.h); deeper = true }
            }
            for k in rest where k.box.w > 0 { add("gone", k, k.box.w, k.box.h); deeper = true }
            let grew = abs(w) > near || abs(h) > near
            if grew, !deeper { add("size", b, w, h) }
            if !grew, abs(x - dx) > near || abs(y - dy) > near, !b.place.isEmpty { moves.append(("moved \(b.name) \(b.place)", x - dx, y - dy)) }
            return deeper || grew
        }
        if let a, let b { _ = pair(a, b, 0, 0) }
        return sizes.isEmpty ? moves : sizes
    }
}

/// The picture as RGBA bytes, for the two things the tree does not hold: colours, and what looks different.
struct Pixels {
    let w: Int, h: Int, b: [UInt8]

    init?(_ bitmap: Bitmap) {
        guard let raw = bitmap.rgba() else { return nil }
        (w, h, b) = (bitmap.width, bitmap.height, raw)
    }

    func differs(from o: Pixels, _ q: Double) -> String? {
        guard w == o.w, h == o.h else { return nil }
        var n = 0, l = w, t = h, r = 0, e = 0
        for y in 0..<h { for x in 0..<w {
            let i = (y * w + x) * 4
            if (0..<4).contains(where: { abs(Int(b[i + $0]) - Int(o.b[i + $0])) > 16 }) { n += 1; l = min(l, x); r = max(r, x); t = min(t, y); e = max(e, y) }
        } }
        return n == 0 ? nil : String(format: "%.1f%% of the picture differs, inside %.0fx%.0f@%.0f,%.0f", Double(n) / Double(w * h) * 100, Double(r - l + 1) / q, Double(e - t + 1) / q, Double(l) / q, Double(t) / q)
    }

    private static func light(_ c: Int) -> Double {
        func f(_ v: Int) -> Double { let s = Double(v) / 255; return s <= 0.04045 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(c >> 16 & 255) + 0.7152 * f(c >> 8 & 255) + 0.0722 * f(c & 255)
    }
    /// Only emoji: they have colours of their own, which nobody can change. A digit or a sign such as © counts as text, as it is drawn.
    static func isEmoji(_ s: String) -> Bool {
        let all = s.filter { !$0.isWhitespace }
        return !all.isEmpty && all.allSatisfy { c in c.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F } }
    }
    /// WCAG 2.2, 1.4.3.
    static func ratio(_ a: Int, _ b: Int) -> Double { let x = light(a), y = light(b); return (max(x, y) + 0.05) / (min(x, y) + 0.05) }

    /// Text under 4.5 to 1, or under 3 in a picture with less than two pixels per dp, where thin letters come out paler than their colour.
    /// The ground is the most common colour in the box of the text. The ink is the colour furthest from it, once one in a hundred of the
    /// pixels that are not ground is that far away: small text has few pixels of one colour. shortcut: a fade or a picture behind the text can fool this.
    /// In a field the label and the icons are in the box too, so the darkest of them all counts.
    /// `unseen`: the texts it cannot judge, because the picture is see-through behind them.
    func faint(_ f: Frame) -> (faint: [String], unseen: [String]) {
        var out: [String] = [], unseen: [String] = []
        func walk(_ n: Node, _ clip: Box) {
            // WCAG asks no contrast of what is disabled.
            if n.disabled { return }
            // Text outside the touch box of its row is cut off by the edge of a list: it is not on the screen.
            let clip = n.clickable ? n.touch.map(clip.cut) ?? clip : clip
            let shown = n.box.l >= clip.l - 1 && n.box.t >= clip.t - 1 && n.box.r <= clip.r + 1 && n.box.b <= clip.b + 1
            // Letters in a picture of a screen, smaller than one pixel per dp, have no colour of their own left.
            let sharp = f.perDp * n.scale
            if shown, sharp >= 1, n.writes, !n.label.isEmpty, !Pixels.isEmoji(n.label), n.kids.allSatisfy({ $0.label.isEmpty }) {
                let l = max(0, Int(n.box.l * f.perDp)), r = min(w, Int(n.box.r * f.perDp)), t = max(0, Int(n.box.t * f.perDp)), e = min(h, Int(n.box.b * f.perDp))
                var seen: [Int: Int] = [:]
                if l < r, t < e { for y in t..<e { for x in l..<r {
                    let i = (y * w + x) * 4
                    if b[i + 3] == 255 { seen[Int(b[i]) << 16 | Int(b[i + 1]) << 8 | Int(b[i + 2]), default: 0] += 1 }
                } } }
                let all = seen.values.reduce(0, +)
                // A see-through ground says nothing about contrast.
                if l < r, t < e, all * 2 <= (r - l) * (e - t) { unseen.append("\"\(n.label)\" \(n.place)") }
                else if let ground = seen.max(by: { $0.value < $1.value })?.key {
                    let marks = seen.filter { $0.key != ground }.map { (ink: $0.key, count: $0.value, c: Pixels.ratio($0.key, ground)) }.sorted { ($0.c, $0.ink) > ($1.c, $1.ink) }
                    var left = max(2, marks.reduce(0) { $0 + $1.count } / 100)
                    if let (ink, _, c) = marks.first(where: { left -= $0.count; return left <= 0 }), c < (sharp < 2 ? 3 : 4.5) { out.append(String(format: "%.1f #%06X on #%06X ", c, ink, ground) + "\"\(n.label)\" \(n.place)") }
                }
            }
            n.kids.forEach { walk($0, clip) }
        }
        f.root.map { walk($0, Box(l: 0, t: 0, r: f.size.width, b: f.size.height)) }
        return (out, unseen)
    }
}
