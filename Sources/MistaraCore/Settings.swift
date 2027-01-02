// What a project calls standard: `mistara.json` beside its gradlew. Every key is optional.
import Foundation

public struct Settings: Codable, Equatable, Sendable {
    public init() {}
    /// The allowed gaps, in dp.
    public var scale: [Double] = [2, 4, 8, 12, 16, 20, 24, 28, 32]
    /// The least size of a touch area: Android's minimum is 48 dp.
    public var touch = 48.0
    /// The Gradle module to render through. It must depend on the modules that hold the previews.
    public var module = ":app"
    /// Kotlin files with sizes of their own, such as the keys of a keyboard: their gaps are not judged,
    /// and neither are rows of five or more boxes of one height, which are taken for keys.
    public var ownSizes: [String] = []
    /// The least height of a touch area in these files.
    public var ownTouch = 48.0
    /// A wider gap is free space, not a chosen gap.
    public var widestGap = 32.0
    /// The languages to choose from in the window. Arabic also shows the layout from right to left.
    public var locales: [String] = ["en", "ar"]
    /// Gaps off the scale that somebody approved: they are not listed again.
    public var accepted: [Accepted] = []
    public struct Accepted: Codable, Equatable, Sendable { public let file: String, space: Double, why: String }
    /// Not a key: the project's own Kotlin files, each with its number of lines. A render leaves them beside its pictures.
    public var files: [String: Int] = [:]
    /// Not a key: the places ("Card.kt:12") where the project takes everything inside away from TalkBack. A tree does not show that.
    public var cleared: Set<String> = []
    /// Not a key: the places where a row spreads its parts over the room there is (`Arrangement.SpaceBetween`), so nobody chose the gap.
    public var spread: Set<String> = []
    enum CodingKeys: String, CodingKey { case scale, touch, module, ownSizes, ownTouch, widestGap, locales, accepted }

    static let file = "mistara.json", names = "files.txt", silence = "cleared.txt", spreads = "spread.txt"
    struct Bad: Error { let why: String }
    /// The largest dp that makes sense for a gap or a touch area.
    private static let most = 1000.0

    /// The defaults, with the keys of the file on top. A key it does not know is an error, so a typing mistake is not silent.
    static func read(_ u: URL) throws -> Settings {
        do {
            guard let mine = try JSONSerialization.jsonObject(with: Data(contentsOf: u)) as? [String: Any],
                  var all = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Settings())) as? [String: Any] else { throw Bad(why: "not a JSON object") }
            for (k, v) in mine {
                guard all[k] != nil else { throw Bad(why: "unknown key \"\(k)\". Keys: \(all.keys.sorted().joined(separator: ", "))") }
                all[k] = v
            }
            let s = try JSONDecoder().decode(Settings.self, from: JSONSerialization.data(withJSONObject: all))
            guard !s.scale.isEmpty, s.scale.allSatisfy({ $0 > 0 && $0 <= most }) else { throw Bad(why: "\"scale\" needs numbers above 0, up to \(Int(most))") }
            for (k, v) in [("touch", s.touch), ("ownTouch", s.ownTouch), ("widestGap", s.widestGap)] where !(0...most).contains(v) { throw Bad(why: "\"\(k)\" needs a number from 0 to \(Int(most))") }
            guard s.module.range(of: #"^:[^\s'"\\]*$"#, options: .regularExpression) != nil else { throw Bad(why: "\"module\" needs the path of a Gradle module, such as \":app\"") }
            return s
        } catch let e as Bad {
            throw Bad(why: "\(u.path): \(e.why)")
        } catch DecodingError.typeMismatch(_, let c) {
            throw Bad(why: "\(u.path): \"\(c.codingPath.first?.stringValue ?? "?")\" has the wrong type")
        } catch DecodingError.keyNotFound(let k, let c) {
            throw Bad(why: "\(u.path): \"\(c.codingPath.first?.stringValue ?? "?")\" needs \"\(k.stringValue)\" in each entry")
        } catch {
            throw Bad(why: "\(u.path): \(error.localizedDescription)")
        }
    }

    static func of(tree: String) throws -> Settings {
        let own = URL(fileURLWithPath: tree).appending(path: file)
        return FileManager.default.fileExists(atPath: own.path) ? try read(own) : Settings()
    }

    /// For pictures: the nearest mistara.json above them. A render leaves the settings of its project there.
    static func above(_ dir: URL) -> Settings {
        var d = dir.standardizedFileURL
        while d.path != "/" {
            let u = d.appending(path: file)
            if FileManager.default.fileExists(atPath: u.path) {
                do {
                    var s = try read(u)
                    func lines(_ name: String) -> Set<String> { Set((try? String(contentsOf: d.appending(path: name), encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []) }
                    // "Card.kt 120". A list from before the numbers has only the name.
                    s.files = Dictionary(lines(names).map { l in l.range(of: #" \d+$"#, options: .regularExpression).map { (String(l[..<$0.lowerBound]), Int(l[$0].dropFirst()) ?? .max) } ?? (l, .max) }, uniquingKeysWith: max)
                    s.cleared = lines(silence)
                    s.spread = lines(spreads)
                    return s
                } catch {
                    FileHandle.standardError.write(Data("\((error as? Bad)?.why ?? "\(error)")\nThe defaults are used.\n".utf8))
                    return Settings()
                }
            }
            d.deleteLastPathComponent()
        }
        return Settings()
    }
}
