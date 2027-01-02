// The Mac that renders: this one, or another one over SSH. Both answer the same commands.
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// One Kotlin file with previews, read from the source text, so the list needs no build.
public struct Source: Identifiable, Hashable, Codable {
    public let id: String, module: String, name: String, key: String, previews: [String]
    /// The class that Kotlin makes, and the function in it: of the file for "CardPreview", of a class or an object in it for "Cards.Dark.CardPreview".
    public func home(_ preview: String) -> (type: String, function: String) {
        let part = preview.components(separatedBy: "."), file = key.replacingOccurrences(of: "/", with: ".")
        return part.count == 1 ? (file, preview) : (file.components(separatedBy: ".").dropLast().map { $0 + "." }.joined() + part.dropLast().joined(separator: "$"), part.last!)
    }

    /// Every file of a project that can change a picture, with its time and size. FileManager is ten times slower at this.
    /// `link`: gets the path of each link below a src folder.
    static func walk(_ tree: String, link: (String) -> Void = { _ in }) -> [(path: String, time: Double, size: Int)] {
        var out: [(String, Double, Int)] = []
        /// What a build makes, and the tests: src/test, src/commonTest, src/androidTestDebug. Below src/main and the like such names are packages of the app.
        func skips(_ path: String, _ name: Substring) -> Bool {
            guard ["build", "node_modules"].contains(name) || path.hasSuffix("/src/\(name)") && name.range(of: #"^(test|[a-z]\w*Test)([A-Z]\w*)?$"#, options: .regularExpression) != nil else { return false }
            return path.dropFirst(tree.count).range(of: #"/src/[^/]+/"#, options: .regularExpression) == nil
        }
        func entryName(_ e: UnsafeMutablePointer<dirent>) -> String {
            withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) } }
        }
        // The project itself can be a link (`stat` on the root). One inside it is only named (`lstat` on the children): it can lead anywhere.
        func visit(_ path: String, root: Bool) {
            var info = stat()
            guard (root ? stat(path, &info) : lstat(path, &info)) == 0 else { return }
            switch info.st_mode & S_IFMT {
            case S_IFLNK:
                if !root, path.dropFirst(tree.count).contains("/src/") { link(path) }
            case S_IFDIR:
                if !root {
                    let name = path[(path.lastIndex(of: "/").map(path.index(after:)) ?? path.startIndex)...]
                    if name.hasPrefix(".") || skips(path, name) { return }
                }
                guard let dir = opendir(path) else { return }
                defer { closedir(dir) }
                while let e = readdir(dir) {
                    let name = entryName(e)
                    if name != ".", name != ".." { visit(path.hasSuffix("/") ? path + name : path + "/" + name, root: false) }
                }
            case S_IFREG:
                let name = path[(path.lastIndex(of: "/").map(path.index(after:)) ?? path.startIndex)...]
                if !name.hasPrefix("."), !name.hasSuffix(".md") {
                    #if canImport(Darwin)
                    let time = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
                    #else
                    let time = Double(info.st_mtim.tv_sec) + Double(info.st_mtim.tv_nsec) / 1e9
                    #endif
                    out.append((path, time, Int(info.st_size)))
                }
            default:
                break
            }
        }
        visit(tree, root: true)
        return out
    }

    /// The time of the last saved Kotlin file.
    public static func newest(_ tree: String) -> Double? { walk(tree).filter { $0.path.hasSuffix(".kt") }.map(\.time).max() }

    /// The files with this name, or the one with this path in the project.
    static func named(_ name: String, in list: [Source]) -> [Source] {
        let path = name.hasPrefix("./") ? String(name.dropFirst(2)) : name
        return list.filter { [$0.id, $0.id.replacingOccurrences(of: ".kt", with: "")].contains(path) || $0.name == name }
    }
    /// Whether a picture belongs to one of these previews of this file: "Card_Two_0a1b2c3d_0.png" is of Card_Two when there is one, not of Card.
    public func owns(_ file: String, _ names: [String]) -> Bool {
        Set(previews + names).filter { file.hasPrefix($0 + "_") }.max { $0.count < $1.count }.map(names.contains) ?? false
    }

    /// The list as JSON, decoded where the window can reach it without a cross-module Codable conformance.
    public static func decode(_ text: String) -> [Source]? { try? JSONDecoder().decode([Source].self, from: Data(text.utf8)) }

    /// The name of every Kotlin file with its number of lines, the calls that take what is inside them away from TalkBack, as "Card.kt:12", and the ones that spread their parts.
    static func marks(_ path: String) -> (files: [String: Int], cleared: Set<String>, spread: Set<String>) {
        var files: [String: Int] = [:], found = [clearing: Set<String>(), spreading: Set<String>()]
        for f in walk(path) where f.path.hasSuffix(".kt") {
            let name = Platform.lastComponent(f.path)
            guard let d = FileManager.default.contents(atPath: f.path) else { continue }
            files[name] = max(files[name] ?? 0, d.count { $0 == 10 } + 1)
            guard has(d, clearing) || has(d, spreading) else { continue }
            let t = Array(d)
            for mark in [clearing, spreading] { for (i, _) in t.enumerated() where t[i...].starts(with: mark.utf8) {
                // Back to the call that has it among its arguments: up to the brace of the block around that.
                var round = 0, curly = 0, j = i
                back: while j > 0 {
                    j -= 1
                    switch t[j] {
                    case UInt8(ascii: ")"): round += 1
                    case UInt8(ascii: "("): if round > 0 { round -= 1 } else { found[mark]!.insert("\(name):\(t[..<j].count { $0 == 10 } + 1)") }
                    case UInt8(ascii: "}"): curly += 1
                    case UInt8(ascii: "{"): if curly > 0 { curly -= 1 } else { break back }
                    default: break
                    }
                }
            } }
        }
        return (files, found[clearing]!, found[spreading]!)
    }
    /// The second stands for SpaceBetween, SpaceAround and SpaceEvenly.
    private static let clearing = "clearAndSetSemantics", spreading = "Arrangement.Space"
    private static func has(_ d: Data, _ s: String) -> Bool { d.range(of: Data(s.utf8)) != nil }

    static func read(_ path: String) -> [Source] {
        let tree = URL(fileURLWithPath: path)
        // Bytes until a file is known to matter: a search in text takes most of the time for a big project.
        let all = walk(path).filter { $0.path.hasSuffix(".kt") }.compactMap { f in FileManager.default.contents(atPath: f.path).map { (URL(fileURLWithPath: f.path), $0) } }
        /// What follows `@<one of these>`, with any other annotations before and after it: its name, and where the first annotation starts.
        func named(_ marks: [String], _ what: String, in t: String) -> [(name: String, at: Int)] {
            let args = #"(?:\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\))?"#
            let r = try! NSRegularExpression(pattern: "(?m)^[ \\t]*(?:@[\\w.:]+\(args)\\s*)*?@(?:[\\w.]+\\.)?(?:\(marks.joined(separator: "|")))\\b\(args)\\s*(?:@[\\w.:]+\(args)\\s*)*(?:private |internal |public )?\(what) (\\w+)")
            return r.matches(in: t, range: NSRange(t.startIndex..., in: t)).compactMap { m in Range(m.range(at: 1), in: t).map { (String(t[$0]), m.range.location) } }
        }
        // A project's own annotation that stands for several previews, such as `@Preview @Preview annotation class ThemePreviews`,
        // or for other such annotations: look again until there is no new one.
        let classes = all.map(\.1).filter { has($0, "annotation class") }.map { Kotlin.bare($0) }
        var marks = [#"Preview\w*"#], count = 0
        while count != marks.count {
            count = marks.count
            marks += Set(classes.flatMap { named(marks, "annotation class", in: $0).map(\.name) }).subtracting(marks).sorted()
        }
        let signs = ["Preview"] + marks.dropFirst()
        return all.compactMap { u, d in
            guard signs.contains(where: { has(d, $0) }) else { return nil }
            let t = Kotlin.bare(d), found = named(marks, "fun", in: t)
            guard !found.isEmpty else { return nil }
            let package = t.split(separator: "\n").first { $0.hasPrefix("package ") }.map { $0.dropFirst(8).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".", with: "/") + "/" } ?? ""
            let owners = Kotlin.owners(t, found.map(\.at)), names = zip(found, owners).compactMap { f, o in o.map { ($0 + [f.name]).joined(separator: ".") } }
            guard !names.isEmpty else { return nil }
            let rel = Frame.under(tree, u), name = u.deletingPathExtension().lastPathComponent
            return Source(id: rel, module: rel.components(separatedBy: "/src/").first ?? "", name: name,
                          key: package + Kotlin.fileClass(name, d), previews: names)
        }.sorted { ($0.module, $0.name) < ($1.module, $1.name) }
    }
}

public struct Machine: Sendable {
    public init(host: String?) { self.host = host }
    /// The project to list when none is open, and where a bare worktree name is looked up.
    public static let repo = Platform.userDefault("repo") ?? ""
    public static let cache = Platform.cacheDirectory
    /// This Mac, or another one: `defaults write local.mistara host <name or user@name>`.
    public static let chosen = Machine(host: Platform.userDefault("host"))
    /// Where Mistara is on the other Mac, a full path or one from its home folder: `defaults write local.mistara hostApp <path>/Mistara.app`.
    private static let there: String = {
        guard let given = Platform.userDefault("hostApp"), !given.isEmpty else {
            return Platform.isMacOS ? "/Applications/Mistara.app/Contents/MacOS/Mistara" : "mistara"
        }
        let trimmed = given.hasSuffix("/") ? String(given.dropLast()) : given
        return trimmed.hasSuffix(".app") ? trimmed + "/Contents/MacOS/Mistara" : trimmed
    }()

    /// The folder of a project in the cache: its name, and four digits from its path, because many projects are called "android".
    public static func folder(_ tree: String) -> String {
        let path = URL(fileURLWithPath: tree).resolvingSymlinksInPath().path
        return "\(Platform.lastComponent(path))~\(digits(path))"
    }

    /// Four hex digits that are the same for the same text on every Mac (FNV-1a).
    static func digits(_ s: String) -> String { String(format: "%04x", hash(s) & 0xffff) }
    static func hash(_ s: String) -> UInt32 { s.utf8.reduce(2_166_136_261) { ($0 ^ UInt32($1)) &* 16_777_619 } }

    public let host: String?
    /// One connection for all calls, kept two minutes. BatchMode: never waits for a password that nobody can type.
    /// Its socket is in ~/Library, which only this user can open. A folder that others can write to would let them take the connection.
    /// The name is short because a socket path has a limit of 104 characters.
    private static let ssh: [String] = {
        let socket = Platform.sshControlSocket(digits: digits(chosen.host ?? ""))
        Platform.ensureParent(of: socket)
        return [ProcessInfo.processInfo.environment["MISTARA_SSH"] ?? Platform.systemTool("ssh"), "-o", "BatchMode=yes", "-o", "ConnectTimeout=6",
                "-o", "ControlMaster=auto", "-o", "ControlPath=\(socket.path)", "-o", "ControlPersist=120"]
    }()

    public func call(_ args: [String], line: @escaping @Sendable (String) -> Void = { _ in }) async -> (out: String, code: Int32) {
        guard let host else { return await Machine.run(Platform.executablePath, args, line: line) }
        let far = ([Machine.there] + args).map { "'\($0.replacingOccurrences(of: "'", with: "'\\''"))'" }.joined(separator: " ")
        return await Machine.run(Machine.ssh[0], Array(Machine.ssh.dropFirst()) + [host, far], line: line)
    }

    /// Where the window reads pictures. Those of another Mac have a folder of their own: a render here runs classes and scripts
    /// from its cache, and must never find any that came from elsewhere.
    public var pictures: URL { host.map { Machine.cache.deletingLastPathComponent().appending(path: Machine.cache.lastPathComponent + "-from-\(Machine.digits($0))") } ?? Machine.cache }

    /// Brings the pictures here, without links, which could point out of the folder. Nil when all is well.
    public func fetch() async -> String? {
        guard let host else { return nil }
        let remote = Platform.userDefault("hostCache") ?? (Machine.there.contains(".app/") ? "Library/Caches/Mistara/" : ".cache/mistara/")
        let r = await Machine.run(Platform.systemTool("rsync"), ["-rt", "--exclude=/*/quick", "--exclude=/*/generated", "--exclude=*.sock", "-e", Machine.ssh.joined(separator: " "),
                                                         "\(host):\(remote)", pictures.path + "/"])
        return r.code == 0 ? nil : "The pictures did not arrive: \(r.out)"
    }

    static func run(_ tool: String, _ args: [String], in dir: String? = nil, env: [String: String]? = nil,
                    line: @escaping @Sendable (String) -> Void = { _ in }) async -> (out: String, code: Int32) {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        if let dir { p.currentDirectoryURL = URL(fileURLWithPath: dir) }
        if let env { p.environment = env }
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        // Not waitUntilExit: called on another thread than run(), it sometimes waits forever for a program that has ended.
        let ended = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in ended.signal() }
        do { try p.run() } catch { return (error.localizedDescription, 127) }
        func read() -> (String, Int32) {
            var all = Data(), rest = Data()
            while case let d = pipe.fileHandleForReading.availableData, !d.isEmpty {
                all.append(d)
                rest.append(d)
                while let cut = rest.firstIndex(of: 10) {
                    line(String(decoding: rest[rest.startIndex..<cut], as: UTF8.self))
                    rest = Data(rest[rest.index(after: cut)...])
                }
            }
            ended.wait()
            return (String(decoding: all, as: UTF8.self), p.terminationStatus)
        }
        return await Task.detached { read() }.value
    }
}
