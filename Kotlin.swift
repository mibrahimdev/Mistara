// What Mistara needs to know of Kotlin's grammar to name a preview as the renderer does. It reads text: no build, no compiler.
import Foundation

enum Kotlin {
    /// The code with its comments as spaces, and the inside of its texts as underscores, so that no brace or annotation in them counts.
    /// Every line stays where it is, and ends with a line feed alone.
    static func bare(_ d: Data) -> String {
        let s = [UInt8](d), quote = UInt8(ascii: "\""), slash = UInt8(ascii: "\\"), tick = UInt8(ascii: "'")
        var out = s.map { $0 == 13 ? UInt8(ascii: " ") : $0 < 128 ? $0 : UInt8(ascii: "_") }
        func has(_ t: StaticString, _ i: Int) -> Bool { i + t.utf8CodeUnitCount <= s.count && (0..<t.utf8CodeUnitCount).allSatisfy { s[i + $0] == t.utf8Start[$0] } }
        /// The end of the comment, text or character that starts here, or nil.
        func end(_ i: Int) -> Int? {
            if has("//", i) { return s[i...].firstIndex(of: 10) ?? s.count }
            if has("/*", i) {
                var deep = 1, j = i + 2
                while j < s.count, deep > 0 { if has("/*", j) { deep += 1; j += 2 } else if has("*/", j) { deep -= 1; j += 2 } else { j += 1 } }
                return j
            }
            if s[i] == tick { return (s[(i + 1)...].dropFirst(i + 1 < s.count && s[i + 1] == slash ? 2 : 1).prefix(8).firstIndex(of: tick)).map { $0 + 1 } }
            guard s[i] == quote else { return nil }
            let long = has("\"\"\"", i)
            var j = i + (long ? 3 : 1)
            while j < s.count {
                if long, has("\"\"\"", j) { j += 3; while j < s.count, s[j] == quote { j += 1 }; return j }
                if !long, s[j] == quote || s[j] == 10 { return j + 1 }
                if !long, s[j] == slash { j += 2; continue }
                if has("${", j) {
                    var deep = 1
                    j += 2
                    while j < s.count, deep > 0 {
                        if let e = end(j) { j = e; continue }
                        deep += s[j] == UInt8(ascii: "{") ? 1 : s[j] == UInt8(ascii: "}") ? -1 : 0
                        j += 1
                    }
                    continue
                }
                j += 1
            }
            return s.count
        }
        var i = 0
        while i < s.count {
            guard let e = end(i) else { i += 1; continue }
            let fill = UInt8(ascii: s[i] == UInt8(ascii: "/") ? " " : "_")
            for k in i..<min(e, s.count) where s[k] != 10 { out[k] = fill }
            i = e
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// For each place in `bare` code, the classes and objects around it, the outermost first: none at the top of a file. Nil where nothing
    /// can call a preview: in a function or an interface, or in a class that cannot be made without arguments.
    static func owners(_ code: String, _ places: [Int]) -> [[String]?] {
        struct Scope { let name: String?; var head = "", args: [String] = [], deep = 0 }
        let decl = try! NSRegularExpression(pattern: #"(?m)^[ \t]*(?:@[\w.:]+(?:\(\d+\))?\s+)*((?:\w+[ \t]+)*?)(class|interface|object|fun|val|var|init|constructor|get|set)\b[ \t]*(\w+)?(?:<[^{]*?>)?[ \t]*(?:(?:private |internal |protected )?constructor)?(?:\((\d+)\))?"#)
        /// The name of the class or object whose body starts here, if the renderer can make one.
        func opens(_ s: Scope) -> String? {
            guard s.deep == 0, let m = decl.matches(in: s.head, range: NSRange(s.head.startIndex..., in: s.head)).last else { return nil }
            func part(_ i: Int) -> String? { Range(m.range(at: i), in: s.head).map { String(s.head[$0]) } }
            let words = (part(1) ?? "").split(whereSeparator: \.isWhitespace)
            guard let kind = part(2), ["class", "object"].contains(kind), let name = part(3) ?? (words.contains("companion") ? "Companion" : nil) else { return nil }
            if words.contains(where: ["abstract", "sealed", "enum", "inner", "annotation"].contains) { return nil }
            // Kotlin makes a class without arguments when each of them has a default.
            let args = part(4).flatMap(Int.init).map { s.args[$0] } ?? ""
            return args.split(separator: ",").allSatisfy { $0.contains("=") || $0.allSatisfy(\.isWhitespace) } ? name : nil
        }
        var stack = [Scope(name: "")], out = [[String]?](repeating: nil, count: places.count), next = places.enumerated().sorted { $0.element < $1.element }[...]
        for (i, c) in code.utf8.enumerated() {
            while let p = next.first, p.element <= i { out[p.offset] = stack.contains { $0.name == nil } ? nil : stack.dropFirst().map { $0.name! }; next.removeFirst() }
            let top = stack.count - 1, ch = Character(UnicodeScalar(c))
            switch ch {
            case "{": stack.append(Scope(name: opens(stack[top])))
            case "}":
                if stack.count > 1 { stack.removeLast() }
                // The body of a declaration ends it. A function in its arguments does not.
                if stack[stack.count - 1].deep == 0 { stack[stack.count - 1].head = ""; stack[stack.count - 1].args = [] }
            case "(":
                if stack[top].deep == 0 { stack[top].head += "(\(stack[top].args.count))"; stack[top].args.append("") }
                stack[top].deep += 1
            case ")": stack[top].deep = max(0, stack[top].deep - 1)
            default: if stack[top].deep == 0 { stack[top].head.append(ch) } else if stack[top].deep == 1 { stack[top].args[stack[top].args.count - 1].append(ch) }
            }
        }
        return out
    }

    /// The class that Kotlin makes of a file: its name, or the one in `@file:JvmName`.
    static func fileClass(_ name: String, _ d: Data) -> String {
        let t = String(decoding: d.prefix(20_000), as: UTF8.self)
        if let r = t.range(of: #"(?m)^@file:\s*(?:\[[^\]]*?)?(?:kotlin\.jvm\.)?JvmName\(\s*(?:name\s*=\s*)?"\w+""#, options: .regularExpression) {
            return String(t[r].dropLast().split(separator: "\"").last!)
        }
        let plain = String(name.map { $0.isLetter || $0.isNumber || $0 == "_" ? $0 : "_" })
        return plain.prefix(1).uppercased() + plain.dropFirst() + "Kt"
    }
}
