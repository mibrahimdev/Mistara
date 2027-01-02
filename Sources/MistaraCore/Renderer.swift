// Runs Google's `android preview` on a project, and puts the pictures and trees in the cache.
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

enum Renderer {
    /// Renders previews as they are written, and keeps the previous pictures as "before".
    static func run(_ s: Source, _ previews: [String], tree: String, begun: @escaping @Sendable () -> Void = {}) async -> (seconds: Double, error: String?) {
        do {
            let fm = FileManager.default, (standard, out) = try prepare(tree)
            let now = out.appending(path: "now/\(s.key)"), old = out.appending(path: "before/\(s.key)")
            try? fm.createDirectory(at: old, withIntermediateDirectories: true)
            func pictures(_ dir: URL, _ names: [String]) -> [URL] { ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []).filter { s.owns($0.lastPathComponent, names) } }
            // Only the previews that render now get a new "before".
            pictures(old, previews).forEach { try? fm.removeItem(at: $0) }
            pictures(now, previews).forEach { try? fm.copyItem(at: $0, to: old.appending(path: $0.lastPathComponent)) }
            // `android` finds a preview in a class or an object, but makes no object: a generated file calls these, as it does for options.
            let own = previews.filter { $0.contains(".") }, top = previews.filter { !$0.contains(".") }
            let r = try await alone(begun) {
                // A preview that is gone from the file leaves no picture behind.
                for d in [now, old] { for f in (try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [] where !s.owns(f.lastPathComponent, s.previews) { try fm.removeItem(at: f) } }
                if !top.isEmpty {
                    let begin = Date()
                    try await draw(["--output=\(out.path)/now"] + top.map { "--fqn=\(s.home($0).type).\($0)" }, s, tree, standard, out, Quick.ready(tree, out))
                    // A picture has the settings of its preview in its name: with other settings, the last one is still there.
                    for f in pictures(now, top) where (try fm.attributesOfItem(atPath: f.path)[.modificationDate] as? Date ?? begin) < begin { try fm.removeItem(at: f) }
                }
                guard !own.isEmpty else { return }
                let way = Quick.ready(tree, out), quick = way?.finish() == true ? way : nil, written = try await settings(tree, standard, out, quick)
                let all = own.flatMap { p in (written[name(s, p)] ?? [[:]]).map { (preview: p, params: $0) } }, file = try await call(all, s, tree, standard, out, quick)
                try fm.createDirectory(at: now, withIntermediateDirectories: true)
                try pictures(now, own).forEach { try fm.removeItem(at: $0) }
                for (i, x) in all.enumerated() {
                    let base = now.appending(path: "\(x.preview)_\(x.params["name"].map { plain($0) + "_" } ?? "")\(String(format: "%08x", i))_0")
                    guard try keep(i, file, base) else { throw Settings.Bad(why: "No picture of \(x.preview)") }
                }
            }
            return (r.seconds, aged(r.error, tree, out))
        } catch { return (0, why(error)) }
    }

    /// Renders versions of previews with other settings into "options", in place of the last ones of this file.
    static func run(_ s: Source, _ previews: [String], _ o: Options, tree: String, begun: @escaping @Sendable () -> Void = {}) async -> (seconds: Double, count: Int, notes: [String], error: String?) {
        var count = 0, notes: [String] = []
        do {
            let fm = FileManager.default, (standard, out) = try prepare(tree)
            // shortcut: a preview with parameters (@PreviewParameter) is left out, until a project needs it.
            let text = (try? String(contentsOfFile: "\(tree)/\(s.id)", encoding: .utf8)) ?? ""
            let able = previews.filter { text.range(of: "fun \(s.home($0).function)\\(\\s*\\)", options: .regularExpression) != nil }
            if able.count < previews.count { notes.append("Left out, options do not reach previews with parameters yet: \(previews.filter { !able.contains($0) }.joined(separator: ", "))") }
            guard !able.isEmpty else { throw Settings.Bad(why: notes.joined()) }
            let r = try await alone(begun) {
                let way = Quick.ready(tree, out), quick = way?.finish() == true ? way : nil, written = try await settings(tree, standard, out, quick)
                let plan = able.map { o.versions($0, written[name(s, $0)] ?? [[:]]) }, all = plan.flatMap { $0 }
                guard all.count <= Options.most else { throw Settings.Bad(why: "That is \(all.count) pictures, and \(Options.most) is the most. Choose fewer options or previews.") }

                let file = try await call(all.map { ($0.preview, $0.params) }, s, tree, standard, out, quick)
                let to = out.appending(path: "options/\(s.key)")
                try? fm.removeItem(at: to)
                try fm.createDirectory(at: to, withIntermediateDirectories: true)
                var first = 0, idle: [Options.Axis: [String]] = [:]
                for v in plan {
                    let from = first
                    first += v.count
                    let none = Options.idle(v) { file(from + $0, ".png").flatMap { try? Data(contentsOf: $0) } }
                    none.forEach { idle[$0, default: []].append(v[0].preview) }
                    for (i, x) in v.enumerated() where x.control == nil && none.allSatisfy({ x.picks[$0] == o.values($0).first }) {
                        let name = [x.title, Options.label(x.picks.filter { !none.contains($0.key) })].filter { !$0.isEmpty }.joined(separator: " · ")
                        let base = to.appending(path: "\(x.preview)_\(name.isEmpty ? "" : plain(name) + "_")\(String(format: "%08x", i))_0")
                        if try keep(from + i, file, base) { count += 1 } else { notes.append("No picture of \(x.preview), \(name)") }
                    }
                }
                for x in Options.Axis.allCases { if let p = idle[x] { notes.append("\(x.rawValue.capitalized) changes nothing on \(p.count == able.count && p.count > 1 ? "these \(p.count) previews" : p.joined(separator: ", ")): the preview sets its own, or draws nothing that depends on it.") } }
            }
            return (r.seconds, count, notes, aged(r.error, tree, out))
        } catch { return (0, 0, notes, why(error)) }
    }

    /// An error, and whether the age of the project may be behind it.
    private static func aged(_ error: String?, _ tree: String, _ out: URL) -> String? { error.map { ([$0] + [Quick.old(tree, out, failed: true)].compactMap { $0 }).joined(separator: "\n") } }

    /// A preview as the list of `android` names it.
    private static func name(_ s: Source, _ preview: String) -> String { "\(s.home(preview).type).\(s.home(preview).function)" }
    /// A title as a part of a file name.
    private static func plain(_ s: String) -> String { s.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression) }

    /// Draws calls of previews, each with its settings, through a generated file. Gives the file of a call by its number and its ending.
    private static func call(_ all: [(preview: String, params: [String: String])], _ s: Source, _ tree: String, _ standard: Settings, _ out: URL, _ quick: Quick.Way?) async throws -> (Int, String) -> URL? {
        let fm = FileManager.default, source = out.appending(path: "generated"), texts = out.appending(path: "texts"), script = out.appending(path: "options.init.gradle")
        let work = fm.temporaryDirectory.appending(path: "mistara-\(out.lastPathComponent)"), calls = all.map { (s.home($0.preview).type, s.home($0.preview).function, $0.params) }
        // A package of its own for each render: a build may still hold the class of the last one, and its functions have the same names.
        // And the renderer answers a call it knows without drawing it: then no text would say whether it fits.
        let package = Options.package + String(format: ".v%08x", Machine.hash("\(all.map { [$0.preview, Options.annotation($0.params)] }) \(s.key) \(Date().timeIntervalSince1970)")), type = "\(package).\(Options.file)Kt"
        try? fm.removeItem(at: texts)
        for d in [source, texts] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        try Options.kotlin(calls, package: package, texts: texts.path).write(to: source.appending(path: "\(Options.file).kt"), atomically: true, encoding: .utf8)
        try Options.script(module: standard.module, folder: source.path).write(to: script, atomically: true, encoding: .utf8)
        let fast = quick == nil ? nil : Quick.options(source.appending(path: "\(Options.file).kt"), out)
        try? fm.removeItem(at: work)
        try await draw(["--output=\(work.path)"] + all.indices.map { "--fqn=\(type).V\($0)" }, s, tree, standard, out, fast, ["--init-script", script.path])
        let made = work.appending(path: type.replacingOccurrences(of: ".", with: "/")), files = (try? fm.contentsOfDirectory(atPath: made.path)) ?? []
        return { i, ending in ending == ".txt" ? texts.appending(path: "V\(i).txt") : files.first { $0.hasPrefix("V\(i)_") && $0.hasSuffix(ending) }.map { made.appending(path: $0) } }
    }
    /// Moves the picture of a call, its tree and its texts to where they are looked for. False: it has no picture.
    private static func keep(_ i: Int, _ file: (Int, String) -> URL?, _ base: URL) throws -> Bool {
        guard let png = file(i, ".png"), let json = file(i, ".json") else { return false }
        // The work folder is in the system temporary folder, which can be another filesystem than the cache.
        try Platform.moveOrCopy(from: png, to: base.appendingPathExtension("png"))
        try Platform.moveOrCopy(from: json, to: base.appendingPathExtension("json"))
        if let txt = file(i, ".txt") { try? Platform.moveOrCopy(from: txt, to: base.appendingPathExtension("txt")) }
        return true
    }

    /// Draws previews: the quick way when it can, else with Gradle. A picture that fails the quick way gets its second chance there.
    private static func draw(_ args: [String], _ s: Source, _ tree: String, _ standard: Settings, _ out: URL, _ quick: Quick.Way?, _ gradle: [String] = []) async throws {
        let args = ["render", "--daemon", "--component-tree"] + args
        // The renderer keeps the classes it has read, also when Gradle has built them again since: it would draw the old code.
        if quick == nil ? Quick.loaded(out) : Quick.rebuilt(tree, out) { _ = try? await android(["release"], tree, standard) }
        if let quick {
            // `android` needs half a second before it asks for the classes: compile meanwhile.
            let ready = Task.detached { quick.finish() }, drawn = try? await android(args + Quick.target, quick.folder.path, standard)
            if await ready.value, drawn != nil, Quick.whole(out) { Quick.used = true; Quick.mark(tree, out); return }
            _ = try? await android(["release"], tree, standard)
        }
        let files = Quick.files(tree)
        let said = try await android(args + [standard.module, "--", Quick.teach] + gradle, tree, standard)
        Quick.learn(tree, standard.module, out, files: files, said: said)
        Quick.mark(tree, out)
        Quick.warm(tree, out, s.id)
    }

    /// The settings of every preview in the project, by function, as its annotations give them. Kept until a Kotlin file changes.
    private static func settings(_ tree: String, _ standard: Settings, _ out: URL, _ quick: Quick.Way?) async throws -> [String: [[String: String]]] {
        let kept = out.appending(path: "previews.json")
        var data = Data()
        if let at = (try? FileManager.default.attributesOfItem(atPath: kept.path))?[.modificationDate] as? Date, at.timeIntervalSince1970 > Source.newest(tree) ?? .infinity { data = (try? Data(contentsOf: kept)) ?? data }
        if data.isEmpty {
            let ask = ["list", "--all", "--format=json"], fast = if let quick { try? await android(ask + Quick.target, quick.folder.path, standard) } else { String?.none }
            let text = if let fast { fast } else { try await android(ask + [standard.module], tree, standard) }
            guard let a = text.range(of: "{\n"), let b = text.range(of: "}", options: .backwards), a.lowerBound < b.lowerBound else { throw Settings.Bad(why: "`android preview list` gave no list:\n\(text.suffix(400))") }
            data = Data(text[a.lowerBound..<b.upperBound].utf8)
        }
        let list = try read(data)
        try? data.write(to: kept, options: .atomic)
        return list
    }

    static func read(_ data: Data) throws -> [String: [[String: String]]] {
        struct List: Decodable { struct Item: Decodable { let methodFqn: String, previewParams: [String: String]? }; let previews: [Item] }
        return Dictionary(grouping: try JSONDecoder().decode(List.self, from: data).previews, by: \.methodFqn).mapValues { $0.map { $0.previewParams ?? [:] } }
    }

    /// The project's settings and its folder in the cache, where the pictures find them again.
    private static func prepare(_ tree: String) throws -> (Settings, URL) {
        let standard = try Settings.of(tree: tree), out = Machine.cache.appending(path: Machine.folder(tree))
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try JSONEncoder().encode(standard).write(to: out.appending(path: Settings.file), options: .atomic)
        let marks = Source.marks(tree)
        for (name, lines) in [(Settings.names, Set(marks.files.map { "\($0) \($1)" })), (Settings.silence, marks.cleared), (Settings.spreads, marks.spread)] { try lines.sorted().joined(separator: "\n").write(to: out.appending(path: name), atomically: true, encoding: .utf8) }
        return (standard, out)
    }

    /// One render at a time on this machine, for all windows and agents. The system lets go of the lock when its holder ends, also after a crash.
    private static func alone(_ begun: () -> Void, _ work: () async throws -> Void) async throws -> (seconds: Double, error: String?) {
        let file = Platform.lockFile
        Platform.ensureParent(of: file)
        let lock = open(file.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard lock >= 0 else { throw Settings.Bad(why: "No lock file \(file.path): \(String(cString: strerror(errno)))") }
        defer { close(lock) }
        if flock(lock, LOCK_EX | LOCK_NB) != 0 {
            if CommandLine.arguments.dropFirst().first == "review" { FileHandle.standardError.write(Data("Waiting: another render runs on this \(Platform.isMacOS ? "Mac" : "machine").\n".utf8)) }
            await Task.detached { while flock(lock, LOCK_EX) != 0, errno == EINTR {} }.value
        }
        let clock = Date()
        begun()
        do { try await work() } catch { return (Date().timeIntervalSince(clock), why(error)) }
        return (Date().timeIntervalSince(clock), nil)
    }

    private static func why(_ e: Error) -> String { (e as? Settings.Bad)?.why ?? e.localizedDescription }

    /// `android preview <args>` in the project.
    private static func android(_ args: [String], _ tree: String, _ standard: Settings) async throws -> String {
        let fm = FileManager.default
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = Platform.augmentedPath
        guard let tool = Platform.findTool("android") else {
            throw Settings.Bad(why: "This \(Platform.isMacOS ? "Mac" : "machine") has no `android` command. \(Platform.androidInstallHint)")
        }
        // From Finder or SSH there is no JAVA_HOME: on macOS keep the existing java_home check
        // (so Gradle uses PATH's java when available, falling back to Android Studio's JBR); on Linux discover a JDK.
        if let java = env["JAVA_HOME"] {
            guard fm.isExecutableFile(atPath: java + "/bin/java") else { throw Settings.Bad(why: "JAVA_HOME is \(java), and there is no Java there. Set it to a JDK the project can build with, or run `unset JAVA_HOME`.") }
        } else {
            #if os(macOS)
            let studio = "/Applications/Android Studio.app/Contents/jbr/Contents/Home"
            if await Machine.run("/usr/libexec/java_home", []).code != 0 {
                guard fm.fileExists(atPath: studio) else { throw Settings.Bad(why: "This Mac has no JDK, and the build needs one. Install Android Studio, which brings one, or a JDK such as `brew install --cask temurin`.") }
                env["JAVA_HOME"] = studio
            }
            #else
            if let home = Platform.findJavaHome() {
                env["JAVA_HOME"] = home
            } else {
                throw Settings.Bad(why: "This machine has no JDK, and the build needs one. Install a JDK 17 or newer, such as Temurin from adoptium.net, or Android Studio, which brings one.")
            }
            #endif
        }
        env["ANDROID_HOME"] = env["ANDROID_HOME"] ?? Platform.androidHome
        let r = await Machine.run(tool, ["preview"] + args, in: tree, env: env)
        guard r.code != 0 else { return r.out }
        // Only an `android` without the preview command answers like this.
        if r.out.contains("Usage: android [") || r.out.contains("is not a valid command") { throw Settings.Bad(why: "The `android` command on this \(Platform.isMacOS ? "Mac" : "machine") is too old: it has no `preview render`. Run `android update` in Terminal, then render again.") }
        let dir = tree + standard.module.replacingOccurrences(of: ":", with: "/")
        throw Settings.Bad(why: reason(r.out) + (fm.fileExists(atPath: dir) ? "" : "\nThis project has no \(standard.module). Name its app module in \(Settings.file): {\"module\": \":name\"}"))
    }

    /// The lines of a failed build that say why: the Kotlin errors, then what Gradle calls "What went wrong". Else the end of the output.
    static func reason(_ out: String) -> String {
        let kotlin = out.split(separator: "\n").filter { $0.hasPrefix("e: ") }.prefix(6).map(String.init)
        let gradle = out.components(separatedBy: "* What went wrong:\n").dropFirst().first?.components(separatedBy: "\n* Try").first?
            .split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }.prefix(12).map(String.init) ?? []
        // a preview that throws: one line per reason, with the first preview that has it
        var seen = Set<String>()
        let thrown = out.split(separator: "\n").filter { $0.hasPrefix("Error rendering ") && seen.insert(String($0.drop { $0 != ":" })).inserted }.prefix(6).map(String.init)
        let why = (kotlin + gradle + thrown).joined(separator: "\n")
        if !why.isEmpty { return why }
        // `android` may only name the log of the build, which has the reason.
        if let log = out.split(separator: "\n").compactMap({ $0.components(separatedBy: "Build log: ").dropFirst().first }).last, let text = try? String(contentsOfFile: log.trimmingCharacters(in: .whitespaces), encoding: .utf8), !text.contains("Build log: ") {
            return reason(text) + "\nBuild log: \(log)"
        }
        return out.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }.suffix(8).map { String($0.prefix(400)) }.joined(separator: "\n")
    }
}
