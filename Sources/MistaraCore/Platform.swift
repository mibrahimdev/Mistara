// macOS and Linux differ in paths, in where tools live, and in the C library. Everything that
// knows about that is here, so the rest of Mistara reads the same on both.
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

enum Platform {
    static let isMacOS: Bool = {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }()

    /// For the `android` install command on Linux.
    static let arch: String = {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        return "arm64"
        #endif
    }()

    static var home: String { NSHomeDirectory() }

    /// The folder of caches and renders: `MISTARA_CACHE`, else the system's cache folder for Mistara.
    static var cacheDirectory: URL {
        if let given = ProcessInfo.processInfo.environment["MISTARA_CACHE"], !given.isEmpty { return URL(fileURLWithPath: given) }
        #if os(macOS)
        return URL(fileURLWithPath: home + "/Library/Caches/Mistara")
        #else
        if let xdg = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"], !xdg.isEmpty { return URL(fileURLWithPath: xdg + "/mistara") }
        return URL(fileURLWithPath: home + "/.cache/mistara")
        #endif
    }

    /// The user's private cache folder, ignoring `MISTARA_CACHE` (used for the lock file and SSH socket).
    private static var userCacheDirectory: URL {
        #if os(macOS)
        return URL(fileURLWithPath: home + "/Library/Caches")
        #else
        if let xdg = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"], !xdg.isEmpty { return URL(fileURLWithPath: xdg + "/mistara") }
        return URL(fileURLWithPath: home + "/.cache/mistara")
        #endif
    }

    /// The file that makes one render run at a time on this machine (fixed per user, independent of `MISTARA_CACHE`).
    static var lockFile: URL {
        #if os(macOS)
        return userCacheDirectory.appending(path: "Mistara.lock")
        #else
        return userCacheDirectory.appending(path: "mistara.lock")
        #endif
    }

    /// User-private path for the SSH ControlMaster socket (always in a user-only folder, independent of `MISTARA_CACHE`).
    static func sshControlSocket(digits: String) -> URL {
        #if os(macOS)
        return userCacheDirectory.appending(path: "Mistara-\(digits).ssh")
        #else
        if let runtime = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"], !runtime.isEmpty {
            return URL(fileURLWithPath: runtime).appending(path: "mistara-\(digits).ssh")
        }
        let dir = userCacheDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        _ = chmod(dir.path, 0o700)
        return dir.appending(path: "ssh-\(digits).sock")
        #endif
    }

    /// Where the Android SDK is expected: `ANDROID_HOME`, then `ANDROID_SDK_ROOT`, then the usual place.
    static var androidHome: String {
        let env = ProcessInfo.processInfo.environment
        if let v = env["ANDROID_HOME"], !v.isEmpty { return v }
        if let v = env["ANDROID_SDK_ROOT"], !v.isEmpty { return v }
        #if os(macOS)
        return home + "/Library/Android/sdk"
        #else
        return home + "/Android/Sdk"
        #endif
    }

    /// The PATH a child process gets: the places tools hide from a window or an SSH session come first.
    static var augmentedPath: String {
        let existing = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        #if os(macOS)
        return "/opt/homebrew/bin:/usr/local/bin:\(home)/.local/bin:\(existing)"
        #else
        return "/usr/local/bin:\(home)/.local/bin:\(existing)"
        #endif
    }

    /// The first executable with this name on the augmented PATH, or nil.
    static func findTool(_ name: String) -> String? {
        let fm = FileManager.default
        return augmentedPath.split(separator: ":").map { "\($0)/\(name)" }.first { fm.isExecutableFile(atPath: $0) }
    }

    /// A standard system tool (`ssh`, `rsync`, `git`, `nohup`).
    /// On macOS, keep `/usr/bin/<name>` so Homebrew tools (e.g. OpenSSH without Apple's `UseKeychain`) do not override it.
    static func systemTool(_ name: String) -> String {
        #if os(macOS)
        return "/usr/bin/\(name)"
        #else
        return findTool(name) ?? "/usr/bin/\(name)"
        #endif
    }

    /// This program's own path, without a force unwrap: `/proc/self/exe` on Linux.
    static var executablePath: String {
        #if os(macOS)
        return Bundle.main.executablePath ?? CommandLine.arguments.first ?? ""
        #else
        var buf = [CChar](repeating: 0, count: 4096)
        let capacity = buf.count
        let n = buf.withUnsafeMutableBufferPointer { readlink("/proc/self/exe", $0.baseAddress!, capacity - 1) }
        if n > 0 { return String(decoding: buf[..<Int(n)].map { UInt8(bitPattern: $0) }, as: UTF8.self) }
        return CommandLine.arguments.first ?? ""
        #endif
    }

    /// The path as the system sees it, without links. The path itself when there is none.
    static func realPath(_ path: String) -> String {
        guard let p = realpath(path, nil) else { return path }
        defer { free(p) }
        return String(cString: p)
    }

    /// Pure-Swift replacements for the NSString path calls, which Linux Foundation has no bridging for.
    static func lastComponent(_ path: String) -> String { URL(fileURLWithPath: path).lastPathComponent }
    static func parentComponent(_ path: String) -> String { URL(fileURLWithPath: path).deletingLastPathComponent().path }

    /// Creates the folder a file lives in, for a lock or a socket that must open there.
    static func ensureParent(of file: URL) { try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true) }

    /// Moves a file, falling back to an atomic copy-and-rename only when the source and destination
    /// are on different filesystems (`EXDEV`, e.g. `/tmp` on tmpfs to `~/.cache` on disk).
    static func moveOrCopy(from: URL, to: URL) throws {
        let fm = FileManager.default
        do {
            try fm.moveItem(at: from, to: to)
        } catch let error as NSError where isCrossDevice(error) {
            let tmp = to.deletingLastPathComponent().appending(path: ".\(to.lastPathComponent).tmp.\(ProcessInfo.processInfo.processIdentifier)")
            try? fm.removeItem(at: tmp)
            do {
                try fm.copyItem(at: from, to: tmp)
                try fm.moveItem(at: tmp, to: to)
                try? fm.removeItem(at: from)
            } catch {
                try? fm.removeItem(at: tmp)
                throw error
            }
        }
    }

    private static func isCrossDevice(_ error: NSError) -> Bool {
        if error.domain == NSPOSIXErrorDomain, error.code == Int(EXDEV) { return true }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError { return isCrossDevice(underlying) }
        return false
    }

    /// A setting the Mac keeps in `UserDefaults` (`defaults write local.mistara …`); on Linux, an environment variable.
    static func userDefault(_ key: String) -> String? {
        #if os(macOS)
        return UserDefaults.standard.string(forKey: key)
        #else
        switch key {
        case "repo": return ProcessInfo.processInfo.environment["MISTARA_REPO"]
        case "host": return ProcessInfo.processInfo.environment["MISTARA_HOST"]
        case "hostApp": return ProcessInfo.processInfo.environment["MISTARA_HOST_APP"]
        default: return ProcessInfo.processInfo.environment["MISTARA_" + key.uppercased()]
        }
        #endif
    }

    /// How to get Google's `android` command on this system, for an error message.
    static var androidInstallHint: String {
        #if os(macOS)
        return "Run `brew install --cask android-cli` in Terminal, then render again."
        #else
        return "Run `curl -fsSL https://dl.google.com/android/cli/latest/linux_\(arch)/install.sh | bash`, then render again."
        #endif
    }

    /// The folder of a JDK that can run Compile.java, or the JDK a project builds with.
    /// `JAVA_HOME`, then the system's own finder, then `java` on the PATH, then the usual install places.
    static func findJavaHome(minVersion: Int? = nil) -> String? {
        let fm = FileManager.default
        func usable(_ home: String) -> String? {
            let java = home + "/bin/java"
            guard fm.isExecutableFile(atPath: java) else { return nil }
            if let minVersion, (javaVersion(java) ?? 0) < minVersion { return nil }
            return home
        }
        if let given = ProcessInfo.processInfo.environment["JAVA_HOME"], !given.isEmpty, let home = usable(given) { return home }
        #if os(macOS)
        if let tool = findTool("java_home") ?? (fm.isExecutableFile(atPath: "/usr/libexec/java_home") ? "/usr/libexec/java_home" : nil) {
            let out = runForOutput(tool, ["-v", minVersion.map { "\($0)+" } ?? "1.8+"]).trimmingCharacters(in: .whitespacesAndNewlines)
            if let home = usable(out) { return home }
        }
        if let home = usable("/Applications/Android Studio.app/Contents/jbr/Contents/Home") { return home }
        #else
        if let java = findTool("java") {
            let resolved = realPath(java)
            if resolved.hasSuffix("/bin/java"), let home = usable(parentComponent(parentComponent(resolved))) { return home }
            if let home = usable(parentComponent(resolved)) { return home }
        }
        let jvm = "/usr/lib/jvm"
        for name in ((try? fm.contentsOfDirectory(atPath: jvm)) ?? []).sorted(by: { $0.compare($1, options: .numeric) == .orderedDescending }) {
            if let home = usable(jvm + "/" + name) { return home }
        }
        for studio in [home + "/android-studio/jbr", "/opt/android-studio/jbr", "/usr/local/android-studio/jbr"] {
            if let home = usable(studio) { return home }
        }
        #endif
        return nil
    }

    /// The major version of a `java` binary, from its `-version` line. Nil when it cannot be read.
    static func javaVersion(_ java: String) -> Int? {
        let text = runForOutput(java, ["-version"])
        guard let open = text.firstIndex(of: "\"") else { return nil }
        let rest = text[text.index(after: open)...]
        guard let close = rest.firstIndex(of: "\"") else { return nil }
        return Int(rest[..<close].prefix(while: \.isNumber))
    }

    private static func runForOutput(_ tool: String, _ args: [String]) -> String {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    /// Where Compile.java is: in the app bundle, beside the executable, in an installed share folder,
    /// or in the repo root when running from a SwiftPM `.build/` directory.
    static func compileJavaURL() -> URL? {
        let fm = FileManager.default
        #if os(macOS)
        if let bundled = Bundle.main.url(forResource: "Compile", withExtension: "java") { return bundled }
        #endif
        let exe = executablePath
        let exeDir = parentComponent(exe)
        for path in [exeDir + "/Compile.java", exeDir + "/../share/mistara/Compile.java"] {
            if fm.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        }
        // Development build (`swift build` / `swift run`): stop strictly at the parent of `.build`.
        if let range = exe.range(of: "/.build/") {
            let repo = String(exe[..<range.lowerBound])
            for path in [repo + "/Resources/Compile.java", repo + "/Compile.java"] {
                if fm.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
            }
        }
        return nil
    }

    /// Sends one line to a Unix-domain socket and reads the answer. Nil: no process is listening there.
    /// Darwin stops a broken pipe with `SO_NOSIGPIPE`; Linux uses `MSG_NOSIGNAL` per-send without mutating process signal state.
    static func sendUnixSocket(path: String, payload: String, wait: Bool) -> String? {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let name = Array(path.utf8) + [0]
        guard name.count <= MemoryLayout.size(ofValue: a.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &a.sun_path) { $0.copyBytes(from: name) }
        #if canImport(Darwin)
        let s = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        #else
        let s = Glibc.socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #endif
        guard s >= 0 else { return nil }
        defer { close(s) }
        #if canImport(Darwin)
        var on: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        #endif
        // A compiler that hangs must not hold the render: Gradle does it then.
        var most = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &most, socklen_t(MemoryLayout<timeval>.size))
        guard withUnsafePointer(to: &a, { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }) == 0 else { return nil }
        var bytes = Array((payload + "\n").utf8)
        while !bytes.isEmpty {
            #if canImport(Darwin)
            let sent = bytes.withUnsafeBufferPointer { write(s, $0.baseAddress, $0.count) }
            #else
            let sent = bytes.withUnsafeBufferPointer { send(s, $0.baseAddress, $0.count, Int32(MSG_NOSIGNAL)) }
            #endif
            if sent < 0, errno == EINTR { continue }
            guard sent > 0 else { return nil }
            bytes.removeFirst(Int(sent))
        }
        guard wait else { return "" }
        var out = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        while true {
            let got = chunk.withUnsafeMutableBufferPointer { read(s, $0.baseAddress, $0.count) }
            if got < 0, errno == EINTR { continue }
            guard got > 0 else { break }
            out.append(contentsOf: chunk[..<Int(got)])
        }
        return String(decoding: out, as: UTF8.self)
    }
}
