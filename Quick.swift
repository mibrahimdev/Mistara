// The quick way to render after an edit: compile only the files that changed, and give their classes to the renderer.
// Gradle takes seconds before it starts to work. This needs none of it, but only when it is sure to give the same picture:
// all that changed since the last render with Gradle is Kotlin code that no other file has to be compiled again for.
import Foundation

enum Quick {
    /// One compile step of the project, as Gradle ran it.
    private struct Unit: Codable {
        let args: [String], sources: [String]
        func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } }
        var out: String { value("-d") ?? "" }
        var home: String { out.components(separatedBy: "/build/")[0] + "/build/" }
        var id: String { String(format: "%08x", Machine.hash(out)) }
    }

    /// Gradle prints the compiler's arguments with this. They are the only thing the quick way needs to learn from a build.
    static let teach = "-Pkotlin.internal.compiler.arguments.log.level=warning"
    /// How the quick way calls the renderer: as a build system of its own, whose answer is a list that is ready.
    static let target = ["--build-system=mistara", "ready"]
    /// Whether this process rendered without Gradle, for the message.
    nonisolated(unsafe) static var used = false

    // MARK: after a render with Gradle

    /// Every file that can change a picture, with its time and size. And every link, with this word: what is behind it is not looked at.
    static func files(_ tree: String) -> [String: String] {
        var links: [String] = []
        let all = Source.walk(real(tree)) { links.append($0) }.map { ($0.path, "\($0.time) \($0.size)") }
        return Dictionary(uniqueKeysWithValues: all + links.map { ($0, link) })
    }
    private static let link = "link"

    /// Whether all code of the project is among these files. What changes elsewhere is not seen, and the last picture would stay.
    private static func holds(_ tree: String, _ out: URL, _ files: [String: String]) -> Bool {
        let made = real(out.path) + "/", jars = manifest(home(out).appending(path: "gradle.json"))?["classpath"] as? [String] ?? []
        return !files.values.contains(link)
            // Code that a build makes is made again by Gradle alone. A path with a space came in parts, and one of them is no option.
            && units(out).allSatisfy { u in
                u.sources.allSatisfy { files[$0] != nil || $0.hasPrefix(tree + "/") && $0.contains("/build/") || real($0).hasPrefix(made) } && !u.args.contains { !$0.hasPrefix("-") && $0.hasSuffix(".kt") }
            }
            // A build of its own beside the project (includeBuild).
            && jars.allSatisfy { $0.hasPrefix(tree + "/") || !$0.contains("/build/") || $0.contains("/caches/") || $0.hasPrefix(made) }
    }

    /// Keeps what a render with Gradle taught: the files it saw, its list for the renderer and the compiler's arguments.
    static func learn(_ tree: String, _ module: String, _ out: URL, files: [String: String], said: String) {
        let fm = FileManager.default, tree = real(tree), home = home(out), units = home.appending(path: "units")
        try? fm.removeItem(at: home.appending(path: "files.json"))
        try? fm.createDirectory(at: units, withIntermediateDirectories: true)
        // Another build file can mean other arguments: forget the old ones. Gradle prints them again when it compiles again.
        let build = { (f: [String: String]) in f.filter { $0.key.hasSuffix(".kts") || $0.key.hasSuffix(".gradle") || $0.key.hasSuffix(".toml") || $0.key.hasSuffix(".properties") } }
        if let old = read([String: String].self, home.appending(path: "build.json")), old != build(files) {
            for f in (try? fm.contentsOfDirectory(at: units, includingPropertiesForKeys: nil)) ?? [] { try? fm.removeItem(at: f) }
        }
        write(build(files), home.appending(path: "build.json"))
        for log in said.split(separator: "\n").compactMap({ $0.components(separatedBy: "Build log: ").dropFirst().first }) {
            for line in ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n") {
                guard let a = line.range(of: "Kotlin compiler args: ") else { continue }
                // shortcut: a path with a space is cut in two here; then the compile fails and Gradle renders, as before.
                let words = line[a.upperBound...].split(separator: " ").map(String.init), isSource = { (w: String) in w.hasPrefix("/") && (w.hasSuffix(".kt") || w.hasSuffix(".java")) }
                let u = Unit(args: words.filter { !isSource($0) }, sources: words.filter(isSource))
                if u.out.hasPrefix(tree) { write(u, units.appending(path: u.id + ".json")) }
            }
        }
        // Gradle's list for the renderer. An old one is right too: Gradle writes it again only when it changes.
        let cache = URL(fileURLWithPath: NSHomeDirectory() + "/.android/cache/preview"), name = module.replacingOccurrences(of: ":", with: "_") + "@"
        func time(_ f: URL) -> Date { (try? fm.attributesOfItem(atPath: f.path))?[.modificationDate] as? Date ?? .distantPast }
        let lists = ((try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? []).flatMap { (try? fm.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
            .filter { $0.lastPathComponent.hasPrefix(name) && $0.pathExtension == "json" }.sorted { time($0) > time($1) }
        guard let list = lists.lazy.compactMap({ try? Data(contentsOf: $0) }).first(where: { $0.range(of: Data("\"\(tree)/".utf8)) != nil }) else { return }
        try? list.write(to: home.appending(path: "gradle.json"), options: .atomic)
        // Last: without this file there is no quick way.
        if holds(tree, out, files) { write(files, home.appending(path: "files.json")) }
    }

    /// Starts the compiler and lets it compile once, so the next edit finds it warm. Does not wait.
    static func warm(_ tree: String, _ out: URL, _ source: String) {
        let units = units(out), tree = real(tree)
        guard let u = units.first(where: { $0.sources.contains("\(tree)/\(source)") }) ?? units.first, let one = u.sources.first(where: { $0 == "\(tree)/\(source)" }) ?? u.sources.first else { return }
        let request = home(out).appending(path: "warm.txt"), to = home(out).appending(path: "warm")
        if write(u, [one], to: to, before: [], check: false, request) { _ = ask(u, request, wait: false) }
    }

    /// The first Kotlin that Mistara was tried with. Before it, trees and messages differ: names are missed, and options fail.
    private static let oldest = "2.4.0"
    /// A warning for a project from before that. `failed`: it did not build, so its age may be why, also when it is not known.
    static func old(_ tree: String, _ out: URL, failed: Bool = false) -> String? {
        guard let v = units(out).lazy.compactMap({ kotlin($0)?.version }).first ?? library(out) ?? written(tree) else { return failed ? "Mistara supports Kotlin \(oldest) and newer." : nil }
        guard v.compare(oldest, options: .numeric) == .orderedAscending else { return nil }
        return "This project has Kotlin \(v), and Mistara supports \(oldest) and newer. Findings can be wrong, and options may not render. The README lists the tested versions."
    }
    /// The version of the Kotlin library in its app, once Gradle has built it.
    private static func library(_ out: URL) -> String? {
        let jars = manifest(home(out).appending(path: "gradle.json"))?["classpath"] as? [String] ?? []
        return jars.lazy.map { ($0 as NSString).lastPathComponent }.first { $0.hasPrefix("kotlin-stdlib-") && $0.dropFirst(14).first?.isNumber == true }
            .map { String($0.dropFirst(14).prefix { $0.isNumber || $0 == "." }).trimmingCharacters(in: ["."]) }
    }
    /// The version in its build files: kotlin = "1.8.0", kotlin_version = '1.8.0', kotlin-gradle-plugin:1.8.0, or the plugin with its version.
    private static func written(_ tree: String) -> String? {
        let forms = #"(?:(?<![\w.-])kotlin(?:[_.-]?version)?["']?\s*[=:]\s*["']?|kotlin-gradle-plugin:|(?:org\.jetbrains\.kotlin[\w.]*["']\)?|\bkotlin\(["'][\w.-]+["']\))\s*version\s*\(?["'])(?=\d+\.\d)"#
        for name in ["gradle/libs.versions.toml", "build.gradle.kts", "build.gradle", "settings.gradle.kts", "settings.gradle", "gradle.properties"] {
            guard let text = try? String(contentsOfFile: "\(tree)/\(name)", encoding: .utf8), let at = text.range(of: forms, options: [.regularExpression, .caseInsensitive]) else { continue }
            return String(text[at.upperBound...].prefix { $0.isNumber || $0 == "." })
        }
        return nil
    }

    // MARK: what the renderer has read

    /// The modules that Gradle has built, each with its time.
    private static func built(_ tree: String, _ out: URL) -> [String: String] {
        let all = manifest(home(out).appending(path: "gradle.json"))?["classpath"] as? [String] ?? [], tree = real(tree) + "/"
        return Dictionary(uniqueKeysWithValues: Set(all.filter { $0.hasPrefix(tree) }).map { f in
            (f, ((try? FileManager.default.attributesOfItem(atPath: f))?[.modificationDate] as? Date).map { "\($0.timeIntervalSince1970)" } ?? "")
        })
    }
    /// After a render: the renderer holds these modules now.
    static func mark(_ tree: String, _ out: URL) { write(built(tree, out), home(out).appending(path: "loaded.json")) }
    /// Whether the renderer may hold modules of this project.
    static func loaded(_ out: URL) -> Bool { FileManager.default.fileExists(atPath: home(out).appending(path: "loaded.json").path) }
    /// Whether Gradle has built a module again since the last render, for example for a test.
    static func rebuilt(_ tree: String, _ out: URL) -> Bool { read([String: String].self, home(out).appending(path: "loaded.json")) != built(tree, out) }

    /// After a quick render: the classes it was given are still there. Somebody can delete the cache meanwhile, and then the renderer takes the old ones.
    static func whole(_ out: URL) -> Bool {
        (manifest(home(out).appending(path: "runfiles.json"))?["projectClasspath"] as? [String])?.allSatisfy { !$0.hasPrefix(home(out).path) || FileManager.default.fileExists(atPath: $0) } ?? false
    }

    // MARK: before a render

    /// A render without Gradle: call `android` in this folder, and finish the classes meanwhile. It waits for them.
    struct Way: Sendable {
        let folder: URL
        /// False: this render needs Gradle.
        let finish: @Sendable () -> Bool
    }

    /// Nil when it is clear that this render needs Gradle.
    static func ready(_ tree: String, _ out: URL) -> Way? {
        guard !CommandLine.arguments.contains("--gradle") else { return nil }
        let home = home(out), go = home.appending(path: "go")
        guard let then = read([String: String].self, home.appending(path: "files.json")) else { return nil }
        let now = files(tree)
        guard then.keys.allSatisfy({ now[$0] != nil }) else { return nil }
        let changed = now.filter { then[$0.key] != $0.value }
        guard changed.keys.allSatisfy({ $0.hasSuffix(".kt") }) else { return nil }
        try? FileManager.default.removeItem(at: go)
        guard answers(home) else { return nil }
        return Way(folder: home) {
            let last = home.appending(path: "compiled.json"), units = units(out)
            var fine = true
            if !changed.isEmpty, read([String: String].self, last) != changed {
                try? FileManager.default.removeItem(at: last)
                fine = compile(changed.keys.sorted(), then, out)
                if fine { write(changed, last) }
            }
            let new = Set(changed.keys.compactMap { f in units.first { owns($0, f) }?.id }).sorted().map { home.appending(path: "classes/\($0)").path }
            fine = fine && list(real(tree), home, new)
            try? Data((fine ? "yes" : "").utf8).write(to: go, options: .atomic)
            return fine
        }
    }

    /// Compiles the file that Options generated, after `finish`, and gives the way to draw it. It uses only Compose and reflection, so the arguments of any module will do.
    static func options(_ file: URL, _ out: URL) -> Way? {
        let home = home(out), to = home.appending(path: "classes/options")
        guard var list = manifest(home.appending(path: "runfiles.json")), let all = list["classpath"] as? [String],
              let u = units(out).first(where: { $0.args.contains { $0.contains("androidx.compose.compiler.plugins.kotlin") || $0.contains("compose-compiler-plugin") } }) else { return nil }
        let drop = ["-Xfragment", "-Xmulti-platform", "-Xcommon-sources", "-Xfriend-paths", "-Xexplicit-api", "-Werror"]
        var args = u.args.filter { a in !drop.contains { a.hasPrefix($0) } }
        guard let c = args.firstIndex(of: "-classpath") else { return nil }
        args[c + 1] = (args[c + 1].split(separator: ":").map(String.init).filter { $0.contains("/platforms/") } + all).joined(separator: ":")
        let request = home.appending(path: "options.txt")
        guard write(Unit(args: args, sources: [file.path]), [file.path], to: to, before: [], check: false, request), ask(u, request)?.hasPrefix("OK") == true else { return nil }
        list["projectClasspath"] = [to.path] + (list["projectClasspath"] as? [String] ?? [])
        // Nothing is left to finish: that would take this file off the list again.
        return save(list, home.appending(path: "runfiles.json")) ? Way(folder: home) { true } : nil
    }

    // MARK: the parts

    /// The path as Gradle writes it, without links. URL leaves /tmp and /var as they are.
    private static func real(_ path: String) -> String {
        guard let p = realpath(path, nil) else { return path }
        defer { free(p) }
        return String(cString: p)
    }

    private static func home(_ out: URL) -> URL { out.appending(path: "quick") }
    private static func units(_ out: URL) -> [Unit] {
        ((try? FileManager.default.contentsOfDirectory(at: home(out).appending(path: "units"), includingPropertiesForKeys: nil)) ?? []).sorted { $0.path < $1.path }.compactMap { read(Unit.self, $0) }
    }
    /// A new file belongs to the module that has another file in the same folder.
    private static func owns(_ u: Unit, _ file: String) -> Bool { u.sources.contains(file) || u.sources.contains { ($0 as NSString).deletingLastPathComponent == (file as NSString).deletingLastPathComponent } }

    private static func compile(_ changed: [String], _ then: [String: String], _ out: URL) -> Bool {
        let home = home(out), units = units(out), classes = home.appending(path: "classes")
        try? FileManager.default.removeItem(at: classes)
        var todo: [(unit: Unit, files: [String])] = []
        for f in changed {
            // A typealias leaves no trace in a class, so Compile.java cannot see that it changed.
            guard let text = try? String(contentsOfFile: f, encoding: .utf8), let u = units.first(where: { owns($0, f) }),
                  text.range(of: #"(?m)^\s*(?:\w+\s+)*typealias\b"#, options: .regularExpression) == nil else { return false }
            if let i = todo.firstIndex(where: { $0.unit.out == u.out }) { todo[i].files.append(f) } else { todo.append((u, [f])) }
        }
        var before: [String] = []
        while !todo.isEmpty {
            // A module comes after those it uses.
            let i = todo.firstIndex { t in !todo.contains { $0.unit.out != t.unit.out && (t.unit.value("-classpath") ?? "").contains($0.unit.home) } } ?? 0
            let (u, files) = todo.remove(at: i), to = classes.appending(path: u.id), request = home.appending(path: "\(u.id).txt")
            guard write(u, files, to: to, before: before, check: true, old: files.filter { then[$0] != nil }, request) else { return false }
            guard ask(u, request)?.hasPrefix("OK") == true else { return false }
            before.append(to.path)
        }
        return true
    }

    /// Writes a request for Compile.java: these files of the module, with what Gradle compiled of it as a library.
    private static func write(_ u: Unit, _ files: [String], to: URL, before: [String], check: Bool, old: [String] = [], _ request: URL) -> Bool {
        let fm = FileManager.default
        try? fm.removeItem(at: to)
        guard (try? fm.createDirectory(at: to, withIntermediateDirectories: true)) != nil, let d = u.args.firstIndex(of: "-d"), let c = u.args.firstIndex(of: "-classpath") else { return false }
        var args = u.args, friends = false
        args[d + 1] = to.path
        args[c + 1] = (before + [u.out] + [u.args[c + 1]]).joined(separator: ":")
        for (i, a) in args.enumerated() {
            if a.hasPrefix("-Xfriend-paths=") { args[i] = a + "," + u.out; friends = true }
            for flag in ["-Xfragment-sources=", "-Xcommon-sources="] where a.hasPrefix(flag) {
                let all = a.dropFirst(flag.count).split(separator: ",").map(String.init)
                func path(_ s: String) -> String { String(s[(s.firstIndex(of: "/") ?? s.startIndex)...]) }
                func folder(_ s: String) -> String { (path(s) as NSString).deletingLastPathComponent }
                // A new file is in the part of the module that its neighbour is in.
                args[i] = flag + files.compactMap { f in (all.first { path($0) == f } ?? all.first { folder($0) == folder(f) }).map { String($0[..<($0.firstIndex(of: "/") ?? $0.startIndex)]) + f } }.joined(separator: ",")
            }
        }
        args.removeAll { $0 == "-Xcommon-sources=" || $0 == "-Xfragment-sources=" }
        if !friends { args.append("-Xfriend-paths=" + u.out) }
        // Kotlin has to read the Java files of the module; it does not compile them.
        args += files + u.sources.filter { $0.hasSuffix(".java") }
        let names = old.compactMap { f -> String? in
            guard let text = try? String(contentsOfFile: f, encoding: .utf8) else { return nil }
            let package = text.split(whereSeparator: \.isNewline).first { $0.hasPrefix("package ") }.map { $0.dropFirst(8).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "").replacingOccurrences(of: ".", with: "/") + "/" }
            return (package ?? "") + (f as NSString).lastPathComponent
        }
        return (try? ([check ? u.out : "", names.joined(separator: "\t")] + args).joined(separator: "\n").write(to: request, atomically: true, encoding: .utf8)) != nil
    }

    /// Gradle's list for the renderer, with the new classes in front.
    private static func list(_ tree: String, _ home: URL, _ classes: [String]) -> Bool {
        guard var list = manifest(home.appending(path: "gradle.json")), let all = list["classpath"] as? [String], let project = list["projectClasspath"] as? [String] else { return false }
        // The renderer reads new classes only from "projectClasspath", and keeps the rest from one render to the next.
        // Gradle puts one module there. Every module can change here, and must find the new classes of the others.
        list["projectClasspath"] = classes + all.filter { $0.hasPrefix(tree + "/") && !project.contains($0) } + project
        return save(list, home.appending(path: "runfiles.json"))
    }

    /// Makes the folder answer `android` as a build system. It gives the list when the file "go" is there, and fails when that is empty.
    private static func answers(_ home: URL) -> Bool {
        let config = home.appending(path: "devtools/ide/config"), path = home.path.replacingOccurrences(of: "'", with: "'\\''"), go = "'\(path)/go'", run = "\"\(home.path)/runfiles.sh\""
        let files = [
            // `android` looks for its configuration in a folder with a file of this name.
            "WORKSPACE": "",
            "devtools/ide/config/.androidconfig": "[build \"mistara\"]\n\tsupports = \"\(home.path)/root.sh\"\n\tbuild = \(run)\n\trunfiles = \(run)\n",
            "root.sh": "#!/bin/sh\necho '\(path)'\n",
            "runfiles.sh": "#!/bin/sh\ni=0\nwhile [ ! -e \(go) ] && [ $i -lt 1000 ]; do sleep 0.02; i=$((i + 1)); done\n[ -s \(go) ] && echo '\(path)/runfiles.json'\n",
        ]
        guard (try? FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)) != nil else { return false }
        return files.allSatisfy { name, text in
            let f = home.appending(path: name)
            return (try? text.write(to: f, atomically: true, encoding: .utf8)) != nil && (!name.hasSuffix(".sh") || chmod(f.path, 0o755) == 0)
        }
    }

    private static func manifest(_ f: URL) -> [String: Any]? { (try? Data(contentsOf: f)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } }
    private static func save(_ list: [String: Any], _ f: URL) -> Bool { (try? JSONSerialization.data(withJSONObject: list).write(to: f, options: .atomic)) != nil }
    private static func read<T: Decodable>(_ t: T.Type, _ f: URL) -> T? { (try? Data(contentsOf: f)).flatMap { try? JSONDecoder().decode(t, from: $0) } }
    private static func write<T: Encodable>(_ x: T, _ f: URL) { try? JSONEncoder().encode(x).write(to: f, options: .atomic) }

    // MARK: the compiler

    /// Where the Kotlin plugin of the project came from, and its version.
    private static func kotlin(_ u: Unit) -> (cache: String, version: String)? {
        for a in u.args where a.hasPrefix("-Xplugin=") {
            for p in a.dropFirst(9).split(separator: ",") {
                let parts = p.components(separatedBy: "/org.jetbrains.kotlin/")
                if parts.count == 2, case let rest = parts[1].split(separator: "/"), rest.count > 2 { return (parts[0], String(rest[1])) }
            }
        }
        return nil
    }

    /// Each version of Kotlin and of Compile.java has its own.
    private static func socket(_ u: Unit) -> String { Machine.cache.appending(path: "kotlin-\(kotlin(u)?.version ?? "none")-\(code).sock").path }
    private static let code = Machine.digits(server.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "")
    private static let server = Bundle.main.url(forResource: "Compile", withExtension: "java")

    /// Starts Compile.java with the compiler that Gradle has downloaded for the project. It outlives this process.
    private static func start(_ u: Unit) -> Bool {
        guard let (cache, version) = kotlin(u), let java = java(), let server else { return false }
        func jar(_ name: String, _ version: String? = nil) -> String? {
            let fm = FileManager.default, dir = "\(cache)/\(name)"
            let versions = version.map { [$0] } ?? ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            for v in versions {
                let want = "\((name as NSString).lastPathComponent)-\(v).jar"
                for sum in (try? fm.contentsOfDirectory(atPath: "\(dir)/\(v)")) ?? [] where fm.fileExists(atPath: "\(dir)/\(v)/\(sum)/\(want)") { return "\(dir)/\(v)/\(sum)/\(want)" }
            }
            return nil
        }
        let k = "org.jetbrains.kotlin/kotlin-"
        guard let compiler = jar(k + "compiler-embeddable", version), let library = jar(k + "stdlib", version) else { return false }
        let more = [jar(k + "script-runtime", version), jar(k + "daemon-embeddable", version), jar(k + "reflect"), jar("org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm"), jar("org.jetbrains/annotations")].compactMap { $0 }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/nohup")
        p.arguments = [java, "-Xmx768m", "-cp", ([compiler, library] + more).joined(separator: ":"), server.path, socket(u)]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        return (try? p.run()) != nil
    }

    /// A Java that can run Compile.java: 17 or newer.
    private static func java() -> String? {
        let studio = "/Applications/Android Studio.app/Contents/jbr/Contents/Home"
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/libexec/java_home")
        p.arguments = ["-v", "17+"]
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        let found = (try? p.run()) != nil ? String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return [found, studio].map { $0 + "/bin/java" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Asks the compiler, and starts it when none is running.
    private static func ask(_ u: Unit, _ request: URL, wait: Bool = true) -> String? {
        for i in 0..<60 {
            if let answer = send(socket(u), request.path, wait: wait) { return answer }
            if i == 0, !start(u) { return nil }
            usleep(100_000)
        }
        return nil
    }

    /// Sends the path of a request to the compiler. Nil: no compiler is running.
    private static func send(_ path: String, _ request: String, wait: Bool) -> String? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let name = Array(path.utf8) + [0]
        guard name.count <= MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: name) }
        let s = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return nil }
        defer { close(s) }
        var on: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        // A compiler that hangs must not hold the render: Gradle does it then.
        var most = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &most, socklen_t(MemoryLayout<timeval>.size))
        guard withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0 else { return nil }
        let f = FileHandle(fileDescriptor: s)
        guard (try? f.write(contentsOf: Data((request + "\n").utf8))) != nil else { return nil }
        return wait ? String(decoding: (try? f.readToEnd()) ?? Data(), as: UTF8.self) : ""
    }
}
