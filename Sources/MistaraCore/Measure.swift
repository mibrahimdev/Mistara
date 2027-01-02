// Mistara: shows Compose previews and measures their spacing against the scale of the project.
// Input: folders made by `android preview render --component-tree` (PNG + JSON).
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// MARK: model (all lengths in dp)

/// A size in dp. The window's own CGSize is made from it where it draws.
public struct Size: Equatable {
    public var width: Double, height: Double
    init(width: Double, height: Double) { (self.width, self.height) = (width, height) }
}

/// What an element's semantics say, as one comparable text: the same meaning on macOS and Linux,
/// where a bridged NSDictionary does not exist.
struct SemanticsValue: Equatable {
    let canonical: String, count: Int
    init(_ sem: [String: Any]) {
        count = sem.count
        canonical = SemanticsValue.render(sem)
    }
    private static func render(_ v: Any) -> String {
        switch v {
        case let d as [String: Any]: return "{" + d.keys.sorted().map { "\($0)=\(render(d[$0]!))" }.joined(separator: ",") + "}"
        case let a as [Any]: return "[" + a.map(render).joined(separator: ",") + "]"
        case let s as String: return "\"\(s)\""
        case let b as Bool: return b ? "true" : "false"
        case let n as NSNumber: return String(cString: n.objCType) == "c" ? (n.boolValue ? "true" : "false") : "\(n.doubleValue)"
        default: return "\(v)"
        }
    }
}

public struct Box: Hashable {
    public var l, t, r, b: Double
    public var w: Double { r - l }
    public var h: Double { b - t }
    func cut(_ o: Box) -> Box { Box(l: max(l, o.l), t: max(t, o.t), r: min(r, o.r), b: min(b, o.b)) }
    func union(_ o: Box) -> Box { Box(l: min(l, o.l), t: min(t, o.t), r: max(r, o.r), b: max(b, o.b)) }
    public func has(x: Double, y: Double) -> Bool { x >= l && x < r && y >= t && y < b }
}

#if canImport(CoreGraphics)
// The window's geometry, kept out of the core model.
extension Box {
    public var rect: CGRect { CGRect(x: l, y: t, width: w, height: h) }
    public func has(_ p: CGPoint) -> Bool { has(x: p.x, y: p.y) }
}
extension Size {
    public var cgSize: CGSize { CGSize(width: width, height: height) }
}
#endif

struct Pad: Equatable { var l = 0.0, t = 0.0, r = 0.0, b = 0.0 }

public final class Node {
    public let name: String, box: Box, kids: [Node], place: String, label: String
    var pad = Pad()
    /// How much smaller it is drawn than its code asks for: a picture of a screen has a density of its own, which the tree does not say.
    private(set) var scale = 1.0
    public let free: Bool, touch: Box?, clickable: Bool, role: String
    /// It speaks for its parts, and TalkBack stops at it alone.
    let merges: Bool
    /// People can press it or type in it, and TalkBack gets to it.
    let acts: Bool
    /// The same, also when no room is left for it.
    let presses: Bool
    /// The size its code asks for, where it does.
    let asked: (w: Double?, h: Double?)
    /// What is inside can be moved into view.
    let scrolls: Bool, clips: Bool
    /// Material's OutlinedTextField with a label keeps half the label's height free above itself, which grows with the font. The label stands in it.
    private(set) var labelled = false
    private let wraps: Bool
    /// TalkBack does not get to anything inside. `cleared`: it still reads the element itself.
    let clear: Bool, cleared: Bool
    private let named: Bool, meaning: SemanticsValue
    let disabled: Bool
    /// It draws words: a text, or what is typed in a field.
    let writes: Bool
    /// Something that Mistara needs is there, under a name or in a form that it does not know.
    let unread: Bool
    /// What a library drew. `inner`: inside the outermost part of a call to it, where no modifier of the project gets.
    let library: Bool, inner: Bool
    /// It comes from a file with sizes of its own. `keyed`: the project has such files.
    let keyFile: Bool, keyed: Bool

    init?(_ j: [String: Any], _ q: Double, _ parent: Box?, _ standard: Settings, _ caller: String = "", deep: Bool = false) {
        func box(_ k: String) -> Box? {
            guard let b = j[k] as? [String: Any], let l = b["left"] as? Double, let t = b["top"] as? Double,
                  let r = b["right"] as? Double, let e = b["bottom"] as? Double else { return nil }
            return Box(l: l / q, t: t / q, r: r / q, b: e / q)
        }
        guard let mine = box("bounds") else { return nil }
        name = j["name"] as? String ?? "?"
        self.box = mine
        let s = j["sourceLocation"] as? [String: Any]
        let file = s?["fileName"] as? String ?? ""
        let line = s?["lineNumber"] as? Int
        // What a library draws belongs to the line of the project that called it. It can have a file with a name of the project's:
        // a line after the end of the project's file tells them apart.
        let inLibrary = ["", "Composables.kt", "LazyLayoutItemContentFactory.kt", "AnimatedContent.kt", "ComposeViewAdapter.android.kt"].contains(file) || !standard.files.isEmpty && line ?? 0 > standard.files[file] ?? -1
        let at = inLibrary ? caller : line.map { "\(file):\($0)" } ?? file
        place = at
        keyFile = standard.ownSizes.contains(file)
        keyed = !standard.ownSizes.isEmpty
        let m = j["modifiers"] as? [String: Any] ?? [:], sem = j["semantics"] as? [String: Any] ?? [:]
        free = m["free"] != nil
        touch = box("touchBounds")
        clickable = "\(sem["actions"] ?? "")".range(of: "click", options: .caseInsensitive) != nil
        let words = [sem["contentDescription"], sem["text"]].compactMap { $0 }.map { "\($0)" }
        label = words.first ?? ""
        role = sem["role"] as? String ?? ""
        meaning = SemanticsValue(sem)
        merges = sem["mergingSemantics"] != nil
        named = words.contains { !$0.allSatisfy(\.isWhitespace) }
        disabled = sem["disabled"] != nil
        writes = name.hasSuffix("Text") || sem["editable"] != nil
        library = inLibrary && !standard.files.isEmpty
        inner = library && deep
        // Compose gives a link to TalkBack as part of the text around it, which has the words.
        // A slider has no click: it has a value, and says it.
        presses = (clickable || sem["progress"] != nil && sem["stateDescription"] != nil || "\(sem["actions"] ?? "")".contains("SetText")) && sem["importantForAccessibility"] as? String != "no" && file != "TextLinkScope.kt"
        acts = presses && mine.w > 0 && mine.h > 0
        func dp(_ k: String) -> Double? { (m[k] as? String).flatMap { Double($0.replacingOccurrences(of: ".dp", with: "")) } }
        asked = (dp("width") ?? dp("size"), dp("height") ?? dp("size"))
        scrolls = m["scroll"] != nil || sem["scrollAxis"] != nil
        clips = m["clip"] != nil
        wraps = m["wrapContent"] != nil && m["padding"] == nil
        clear = (m["alpha"] as? String).flatMap(Double.init) == 0
        cleared = standard.cleared.contains(at)
        // Material's slider and progress bar add 10 dp for TalkBack and take them away again: that room is in no layout.
        let unreal = library && sem["progress"] != nil && ["start=10.0.dp, top=0.0.dp, end=10.0.dp, bottom=0.0.dp", "start=0.0.dp, top=10.0.dp, end=0.0.dp, bottom=10.0.dp"].contains(m["padding"] as? String)
        unread = j["name"] == nil
            || m.contains { k, v in k.localizedCaseInsensitiveContains("padding") && (k != "padding" || !((v as? String)?.split(separator: ",").allSatisfy { Double(Node.number($0)) != nil } ?? false)) }
            || sem.contains { k, v in !["actions", "text", "contentDescription"].contains(k) && "\(v)".contains("OnClick") }
            || j.contains { k, v in !["bounds", "touchBounds", "modifiers", "semantics", "sourceLocation", "parameters"].contains(k) && ["left", "padding", "actions", "fileName"].contains { (v as? [String: Any])?[$0] != nil } }
        if let p = m["padding"] as? String, !unreal { pad = Node.padding(p, mine, parent) }
        let below = library && (deep || !m.isEmpty)
        kids = (j["children"] as? [[String: Any]] ?? []).compactMap { Node($0, q, mine.w > 0 ? mine : parent, standard, at, deep: below) }
            // The order of siblings in the tree is not the same from one render to the next.
            .sorted { ($0.box.t, $0.box.l, $0.name, $0.box.b, $0.box.r) < ($1.box.t, $1.box.l, $1.name, $1.box.b, $1.box.r) }
        // Of what stands in the field, only the label has a box without a padding of its own.
        func hasLabel(_ n: Node) -> Bool { n.name == "OutlinedTextFieldLayout" && n.kids.contains(where: \.wraps) || n.kids.contains(where: hasLabel) }
        labelled = library && pad.t > 0 && "\(sem["actions"] ?? "")".contains("SetText") && hasLabel(self)
    }

    private static func number(_ part: Substring) -> String { (part.split(separator: "=").last ?? "").trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".dp", with: "") }
    /// "8.0.dp" or "start=8.0.dp, top=0.0.dp, end=12.0.dp, bottom=0.0.dp". The tree does not say the direction, so
    /// start and end go to the sides where they fit the parent.
    static func padding(_ s: String, _ own: Box, _ parent: Box?) -> Pad {
        var v: [String: Double] = [:]
        for part in s.split(separator: ",") {
            let kv = part.split(separator: "=").map { $0.trimmingCharacters(in: .whitespaces) }
            v[kv.count > 1 ? kv[0] : "all"] = Double(number(part))
        }
        if let a = v["all"] { return Pad(l: a, t: a, r: a, b: a) }
        let start = v["start"] ?? v["left"] ?? v["horizontal"] ?? 0, end = v["end"] ?? v["right"] ?? v["horizontal"] ?? 0
        var p = Pad(l: start, t: v["top"] ?? v["vertical"] ?? 0, r: end, b: v["bottom"] ?? v["vertical"] ?? 0)
        if let q = parent, start != end, v["left"] == nil {
            let ltr = abs(own.l - q.l - start) + abs(q.r - own.r - end), rtl = abs(own.l - q.l - end) + abs(q.r - own.r - start)
            if rtl < ltr { swap(&p.l, &p.r) }
        }
        return p
    }

    /// Whether TalkBack has a name to read: words of its own, or of a part that does not speak for itself (as Compose merges them).
    /// A state such as "checked" is not a name.
    lazy var speaks: Bool = named || !cleared && kids.contains { (!$0.merges || isSame($0)) && $0.speaks }
    /// The tree lists many elements twice: the call, and the layout it makes, with the same meaning and place.
    func isSame(_ kid: Node) -> Bool { means && kid.box == box && kid.meaning == meaning }
    var means: Bool { meaning.count > 0 }

    /// The box with its padding, and with the boxes and paddings of what it holds and does not cut off at its edge.
    lazy var outer: Box = (clips || labelled ? [] : kids).reduce(Box(l: box.l - pad.l, t: box.t - pad.t, r: box.r + pad.r, b: box.b + pad.b)) { $0.union($1.outer) }

    /// Five or more side by side boxes of one height: a row of keys, in a project that has keys.
    lazy var isKeyRow: Bool = {
        let k = solid
        return keyed && k.count >= 5 && k.allSatisfy { abs($0.outer.h - k[0].outer.h) < 0.5 && $0.outer.h >= 30 * scale } && lane(k, across: true) != nil
    }()
    lazy var holdsKeys: Bool = keyFile || isKeyRow || kids.contains { $0.holdsKeys }
    /// The sizes that the code asks for in here, each with the one it got.
    private var sizes: [(asked: Double, got: Double, wide: Bool)] {
        let w = pad.l + pad.r == 0 && box.w > 0 ? asked.w : nil, h = pad.t + pad.b == 0 && box.h > 0 ? asked.h : nil
        return [w.map { ($0, box.w, true) }, h.map { ($0, box.h, false) }].compactMap { $0 }.filter { $0.0 > 0 } + kids.flatMap(\.sizes)
    }
    /// The one scale of all sizes in here. Too little room takes from some of them, or from one side: a scale takes the same part of every width and height.
    private func shrunk(_ px: Double) -> Double? {
        let all = sizes
        guard all.count >= 5, Set(all.map(\.asked)).count > 1, all.contains(where: \.wide), all.contains(where: { !$0.wide }) else { return nil }
        let s = all.map { $0.got / $0.asked }.sorted()[all.count / 2]
        return s < 0.985 && all.count(where: { abs($0.got - $0.asked * s) <= px + 0.01 }) * 20 >= all.count * 17 ? s : nil
    }
    /// Finds the parts that are drawn smaller. Call it once, before anything is measured.
    func findScale(_ px: Double) {
        guard let s = shrunk(px) else { return kids.forEach { $0.findScale(px) } }
        // One part holds it all: what stands beside that part has its full size.
        if let i = kids.firstIndex(where: { $0.shrunk(px) != nil }), kids.indices.allSatisfy({ k in
            k == i || !kids[k].sizes.contains { abs($0.got - $0.asked * s) <= px + 0.01 && abs($0.got - $0.asked) > px + 0.01 }
        }) { return kids.forEach { $0.findScale(px) } }
        func set(_ n: Node) {
            n.scale = s
            n.pad = Pad(l: n.pad.l * s, t: n.pad.t * s, r: n.pad.r * s, b: n.pad.b * s)
            n.kids.forEach(set)
        }
        set(self)
    }
    /// The room that a Material control keeps around itself, up to 48 dp, on each side. The tree shows it only as a wider gap.
    var room: (x: Double, y: Double) {
        if library, touch != nil || presses { return (max(0, 24 - box.w / scale / 2), max(0, 24 - box.h / scale / 2)) }
        return kids.lazy.filter { $0.box == self.box }.map(\.room).first { $0.x > 0 || $0.y > 0 } ?? (0, 0)
    }
    var solid: [Node] { kids.filter { $0.name != "Spacer" && $0.outer.w > 0.5 && $0.outer.h > 0.5 } }
}

/// The nodes in order, if they stand in one row (across) or one column without covering each other.
func lane(_ n: [Node], across: Bool) -> [Node]? {
    let s = n.sorted { across ? $0.outer.l < $1.outer.l : $0.outer.t < $1.outer.t }
    for (a, b) in zip(s, s.dropFirst()) where (across ? b.outer.l - a.outer.r : b.outer.t - a.outer.b) < -0.5 { return nil }
    return s.count > 1 ? s : nil
}

/// The rows (or the columns, of a grid that runs sideways or has cells of any height) of a grid. Nil when it does not look like one:
/// parts that stand free in a box have gaps too, and nobody chose those.
func grid(_ n: Node) -> (lines: [[Node]], across: Bool)? {
    for across in [true, false] {
        var lines: [[Node]] = [], end = -Double.infinity
        for k in n.solid.sorted(by: { across ? $0.outer.t < $1.outer.t : $0.outer.l < $1.outer.l }) {
            if (across ? k.outer.t : k.outer.l) < end - 0.5 { lines[lines.count - 1].append(k) } else { lines.append([k]) }
            end = max(end, across ? k.outer.b : k.outer.r)
        }
        let long = lines.filter { $0.count > 1 }.map { lane($0, across: across) }
        guard lines.count > 1, let first = long.first, let first, !long.contains(where: { $0 == nil }) else { continue }
        // A cell of a later line starts, or ends, where one of the first line does.
        let even = long.count > 1 && lines.joined().allSatisfy { k in first.contains { f in
            across ? abs(f.outer.l - k.outer.l) < 1 || abs(f.outer.r - k.outer.r) < 1 : abs(f.outer.t - k.outer.t) < 1 || abs(f.outer.b - k.outer.b) < 1
        } }
        if n.scrolls || n.name.hasPrefix("Flow") || even { return (lines.map { lane($0, across: across) ?? $0 }, across) }
    }
    return nil
}

public enum Grade { case good, off, key }

public struct Space: Identifiable, Hashable {
    public let id = UUID()
    public let box: Box, value: Double, kind: String, name: String, place: String, grade: Grade
    public var text: String { value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value) }
}

public struct Target: Identifiable {
    public let id = UUID()
    public let box: Box, name: String, place: String
    public var why = ""
}

public struct Report {
    public var spaces: [Space] = [], targets: [Target] = []
    /// What people can press or type in, and TalkBack has no name for.
    public var silent: [Target] = []
    /// What people can press, and the window or the room around it leaves only a part of.
    public var cut: [Target] = []
    /// Texts that break inside a word, end in "…" or are cut. Nil: this render did not ask the texts.
    public var texts: [Target]?
    public var unfit: [Target] { cut + (texts ?? []) }
    /// Gaps off the scale that the project accepts.
    public var accepted = 0
    public var off: [Space] { spaces.filter { $0.grade == .off } }
}

/// One px of the picture is the tolerance, because Compose rounds each edge to a whole px.
func measure(_ root: Node, px: Double, _ size: Size, _ standard: Settings) -> Report {
    var out = Report(), seen = Set<String>(), told = Set<ObjectIdentifier>()
    /// `room`: how much of the space may be room that a control keeps for its touch area.
    func add(_ b: Box, _ v: Double, _ kind: String, _ n: Node, keys: Bool, exact: Bool, room: Double = 0) {
        guard v > 0.5, b.w > 0, b.h > 0 else { return }
        guard seen.insert(String(format: "%.1f %.1f %.1f %.1f", b.l, b.t, b.r, b.b)).inserted else { return }
        let v = v / n.scale, slack = exact ? 0.05 : px / n.scale + 0.01
        let near = standard.scale.min { abs($0 - v) < abs($1 - v) }!, plain = abs(near - v) <= slack
        let fits = plain || room > 0 && ([0] + standard.scale).contains { abs($0 - (v - room)) <= slack }
        let known = fits || keys ? nil : standard.accepted.first { n.place.hasPrefix($0.file + ":") && abs($0.space - v) <= slack }
        if known != nil { out.accepted += 1 }
        let whole = abs(v - v.rounded()) <= slack ? v.rounded() : (v * 10).rounded() / 10
        out.spaces.append(Space(box: b, value: plain ? near : known?.space ?? whole, kind: kind, name: n.name, place: n.place,
                                grade: keys ? .key : fits || known != nil ? .good : .off))
    }
    // Touch areas can lie over each other: Compose gives a small element 48 dp, also where a neighbour has the same place.
    // A press there goes to the nearer element, so each one keeps the part up to the middle between them.
    var areas: [(node: Node, area: Box, path: [ObjectIdentifier])] = []
    func collect(_ n: Node, _ path: [ObjectIdentifier]) {
        if n.clickable, n.box.w > 0, n.box.h > 0, let t = n.touch, t.w > 0, t.h > 0 { areas.append((n, t, path)) }
        n.kids.forEach { collect($0, path + [ObjectIdentifier(n)]) }
    }
    collect(root, [])
    func share(_ n: Node, _ whole: Box) -> Box {
        guard let path = areas.first(where: { $0.node === n })?.path else { return whole }
        var t = whole
        let a = n.outer
        for x in areas where x.node !== n && !path.contains(ObjectIdentifier(x.node)) && !x.path.contains(ObjectIdentifier(n)) {
            let b = x.node.outer, over = whole.cut(x.area)
            // Drawn over each other: which one gets the press is not a question of distance.
            guard over.w > px + 0.01, over.h > px + 0.01, a.cut(b).w <= px || a.cut(b).h <= px else { continue }
            if b.l >= a.r - px { t.r = min(t.r, max(a.r, (a.r + b.l) / 2)) } else if b.r <= a.l + px { t.l = max(t.l, min(a.l, (b.r + a.l) / 2)) }
            else if b.t >= a.b - px { t.b = min(t.b, max(a.b, (a.b + b.t) / 2)) } else if b.b <= a.t + px { t.t = max(t.t, min(a.t, (b.b + a.t) / 2)) }
        }
        return t
    }
    /// `call`: the element as the project's own line calls it, `by`: the call around that. `heard`: TalkBack gets here.
    /// `owner`: the nearest pressable element around or over this one. `loose`: inside something that scrolls.
    func walk(_ n: Node, _ inKeys: Bool, _ call: Node, by: Node?, _ heard: Bool, again: Bool = false, owner: Node? = nil, loose: Bool = false) {
        let by = call.place == n.place ? by : call, call = call.place == n.place ? call : n, heard = heard && !n.clear
        let keys = inKeys || n.keyFile || n.isKeyRow, b = n.box, p = n.pad
        // The spaces inside a part of a library are not the project's to choose.
        if b.w > 0 || b.h > 0, !n.inner {
            if !n.labelled { add(Box(l: b.l - p.l, t: b.t - p.t, r: b.r + p.r, b: b.t), p.t, "padding top", n, keys: keys, exact: true) }
            add(Box(l: b.l - p.l, t: b.b, r: b.r + p.r, b: b.b + p.b), p.b, "padding bottom", n, keys: keys, exact: true)
            add(Box(l: b.l - p.l, t: b.t, r: b.l, b: b.b), p.l, "padding left", n, keys: keys, exact: true)
            add(Box(l: b.r, t: b.t, r: b.r + p.r, b: b.b), p.r, "padding right", n, keys: keys, exact: true)
        }
        if !n.free, !standard.spread.contains(n.place), n.solid.count > 1 {
            /// The gaps in a row (across) or a column. Each step is one element, or a whole line of a grid.
            func gaps(_ steps: [[Node]], across: Bool) {
                for (a, c) in zip(steps, steps.dropFirst()) {
                    // In a list, and between two elements of the project, the space is the project's again.
                    guard !n.inner || n.scrolls || !(a + c).contains(where: \.library) else { continue }
                    let x = a.dropFirst().reduce(a[0].outer) { $0.union($1.outer) }, y = c.dropFirst().reduce(c[0].outer) { $0.union($1.outer) }
                    let gap = across
                        ? Box(l: x.r, t: min(x.t, y.t), r: y.l, b: max(x.b, y.b)) : Box(l: min(x.l, y.l), t: x.b, r: max(x.r, y.r), b: y.t)
                    let v = across ? gap.w : gap.h
                    func room(_ s: [Node]) -> Double { s.map { across ? $0.room.x : $0.room.y }.max()! }
                    if v / n.scale <= standard.widestGap { add(gap, v, "gap", n, keys: keys || (a + c).allSatisfy(\.holdsKeys), exact: false, room: room(a) + room(c)) }
                }
            }
            if let row = lane(n.solid, across: true) { gaps(row.map { [$0] }, across: true) }
            else if let column = lane(n.solid, across: false) { gaps(column.map { [$0] }, across: false) }
            else if let g = grid(n) {
                g.lines.forEach { gaps($0.map { [$0] }, across: g.across) }
                gaps(g.lines, across: !g.across)
            }
        }
        // A list cuts the touch box of a row at its edge: the row's own box says how big it is when scrolled into view.
        // The tree gives no touch box to an element whose touch area is not larger than itself with its padding.
        // One that the edge of the picture cuts is not judged.
        // Nor one in a picture of a screen: drawn smaller, and kept from TalkBack.
        if n.clickable, n.scale == 1 || heard && !n.cleared, b.l > -px, b.t > -px, b.r < size.width + px, b.b < size.height + px, case let cut = n.touch ?? n.outer, cut.w > 0, cut.h > 0, case let t = share(n, cut.union(n.outer)) {
            let least = (keys ? standard.ownTouch : standard.touch) - px - 0.01
            if t.h < least || (!keys && t.w < least) { out.targets.append(Target(box: t, name: n.label.isEmpty ? n.name : n.label, place: n.place)) }
        }
        if heard, !again, n.acts, !n.speaks { out.silent.append(Target(box: n.touch ?? b, name: n.role.isEmpty || n.role == call.name ? call.name : "\(call.name), \(n.role)",
                                                                         place: n.place + (by.map { $0.place.isEmpty ? "" : ", in \($0.name) \($0.place)" } ?? ""))) }
        let mine = n.presses && !again ? n : owner, loose = loose || n.scrolls
        if let mine, !told.contains(ObjectIdentifier(mine)) {
            let w = b.w + p.l + p.r, h = b.h + p.t + p.b
            // Less than three quarters: a preview that shows a screen a little smaller is fine.
            var squeezed = [(w, n.asked.w), (h, n.asked.h)].contains { v, a in a.map { v < $0 * n.scale * 0.75 } ?? false }
            // The tree gives the first size of a Material part. The project can give it another: a 24 dp IconButton still "asks for" 40x40.
            // Too little room rarely takes the same share of both sides.
            if n.library, let x = n.asked.w, let y = n.asked.h, x > 0, y > 0, abs(w / x - h / y) * x <= px + 0.01 { squeezed = false }
            // A touch area may pass the edge a little, because it is larger than what is drawn.
            let seen = b.cut(Box(l: 0, t: 0, r: size.width, b: size.height)), part = n === mine && n.acts && !loose ? min(max(seen.w, 0) / b.w, max(seen.h, 0) / b.h) : 1
            if squeezed || part < 2 / 3 {
                told.insert(ObjectIdentifier(mine))
                let name = mine.label.isEmpty ? mine.name : mine.label
                out.cut.append(Target(box: b, name: name, place: n.place, why: squeezed
                    ? String(format: "%.0fx%.0f, asks for %.0fx%.0f", w, h, n.asked.w.map { $0 * n.scale } ?? w, n.asked.h.map { $0 * n.scale } ?? h) : String(format: "%.0f %% is inside the window", part * 100)))
            }
        }
        // A touch layer: an empty pressable element that lies over what is drawn, as its sibling and not around it.
        let layers = n.kids.filter { $0.presses && $0.kids.isEmpty }
        for k in n.kids {
            let x = (k.box.l + k.box.r) / 2, y = (k.box.t + k.box.b) / 2
            let layer = layers.first { $0 !== k && $0.box.l <= x && x <= $0.box.r && $0.box.t <= y && y <= $0.box.b }
            walk(k, keys, call, by: by, heard && !n.cleared, again: n.isSame(k), owner: mine ?? layer, loose: loose)
        }
    }
    walk(root, false, root, by: nil, true)
    return out
}

public final class Frame: Identifiable {
    public let id: String, file: String, title: String, folder: String, png: URL
    /// The picture as the window draws it. CoreGraphics only; the command line reads `bitmap`.
    #if canImport(CoreGraphics)
    public let image: CGImage
    #endif
    let bitmap: Bitmap
    public let size: Size, perDp: Double
    public let root: Node?, report: Report, standard: Settings
    /// What the tree says at all: its density, a text, and the words of a text.
    let dense: Bool, hasText: Bool, hasMeaning: Bool
    /// What is not as `android` wrote it when Mistara was made. Then a check can find nothing and mean nothing.
    public let strange: [String]
    /// The folder of the project in the cache.
    public var home: String { String(folder.prefix { $0 != "/" }) }
    /// Whose picture this is: "feature-a", or "feature-a, before".
    public var side: String {
        let c = folder.components(separatedBy: "/")
        guard c.count > 1, ["now", "before", "options"].contains(c[1]) else { return c[0] }
        return (c[0].components(separatedBy: "~").first ?? c[0]) + (c[1] == "before" ? ", before" : "")
    }

    init?(_ png: URL, under base: URL, _ standard: Settings) {
        let json = png.deletingPathExtension().appendingPathExtension("json")
        let j = (try? Data(contentsOf: json)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        guard let bitmap = Bitmap(path: png, cropWidth: j?["width"] as? Int, cropHeight: j?["height"] as? Int) else { return nil }
        // shortcut: a picture with no tree is read as 420 dpi, a common phone density.
        let dpi = (j?["densityDpi"] as? Double).flatMap { $0 > 0 ? $0 : nil }, q = (dpi ?? 420) / 160
        // A very large picture is saved smaller than the tree says.
        perDp = (j?["width"] as? Double).map { $0 > Double(bitmap.width) ? q * Double(bitmap.width) / $0 : q } ?? q
        self.png = png
        id = png.path
        file = png.lastPathComponent
        self.bitmap = bitmap
        #if canImport(CoreGraphics)
        image = bitmap.cgImage
        #endif
        size = Size(width: Double(bitmap.width) / perDp, height: Double(bitmap.height) / perDp)
        let tops = (j?["components"] as? [[String: Any]]) ?? (j?["components"] as? [String: Any]).map { [$0] } ?? []
        let top = tops.first.flatMap { Node($0, q, nil, standard) }, all = size
        root = top
        func any(_ n: Node, _ has: (Node) -> Bool) -> Bool { has(n) || n.kids.contains { any($0, has) } }
        dense = dpi != nil
        hasText = top.map { any($0) { $0.name.hasSuffix("Text") && $0.box.w > 0 } } ?? false
        hasMeaning = top.map { any($0) { $0.name.hasSuffix("Text") && !$0.label.isEmpty } } ?? false
        strange = top.map { t in [("one element and nothing in it", t.kids.isEmpty), ("parts it cannot read", any(t, \.unread))].filter(\.1).map(\.0) } ?? []
        top?.findScale(1 / q)
        var found = top.map { measure($0, px: 1 / q, all, standard) } ?? Report()
        if let lines = try? String(contentsOf: png.deletingPathExtension().appendingPathExtension("txt"), encoding: .utf8) {
            let all = Frame.texts(lines, q, top)
            found.texts = all.filter { !$0.why.hasPrefix(Options.noRoom) }
            found.cut += all.filter { $0.why.hasPrefix(Options.noRoom) }
        }
        report = found
        self.standard = standard
        folder = Frame.under(base, png.deletingLastPathComponent())
        title = (j?["title"] as? String) ?? Frame.nice(file)
    }

    /// The texts that do not fit and the buttons without room, as Options wrote them, each with its place in the tree.
    static func texts(_ lines: String, _ q: Double, _ root: Node?) -> [Target] {
        lines.split(separator: "\n").compactMap { line in
            let part = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init), at = part.prefix(4).compactMap(Double.init).map { $0 / q }
            guard part.count == 6, at.count == 4 else { return nil }
            let box = Box(l: at[0], t: at[1], r: at[2], b: at[3])
            var best: (far: Double, node: Node)?
            if part[4] == Options.noRoom {
                func around(_ n: Node) {
                    // The tree gives the box inside the padding of a layout, and Compose the one around it.
                    func distance(_ p: Pad) -> Double {
                        abs(n.box.l - p.l - box.l) + abs(n.box.t - p.t - box.t) + abs(n.box.r + p.r - box.r) + abs(n.box.b + p.b - box.b)
                    }
                    let far = [Pad(), n.pad].map(distance).min()!
                    if !n.place.isEmpty, far < 1 || far <= best?.far ?? .infinity { best = (far, n) }
                    n.kids.forEach(around)
                }
                root.map(around)
                return Target(box: box, name: part[5], place: best?.node.place ?? "", why: part[4] + (best.map { ", in \($0.node.name)" } ?? ""))
            }
            func walk(_ n: Node) {
                let far = abs(n.box.l - box.l) + abs(n.box.t - box.t) + abs(n.box.r - box.r) + abs(n.box.b - box.b)
                // The same words; or the same box, where TalkBack reads more than is drawn.
                if !n.label.isEmpty, far < 1 || n.label.split(whereSeparator: \.isWhitespace).joined(separator: " ") == part[5].trimmingCharacters(in: .whitespaces) {
                    if far <= best?.far ?? .infinity { best = (far, n) }
                }
                n.kids.forEach(walk)
            }
            root.map(walk)
            return Target(box: box, name: "\"\(part[5])\"", place: best?.node.place ?? "", why: part[4])
        }
    }

    static func under(_ base: URL, _ u: URL) -> String {
        let a = base.resolvingSymlinksInPath().path, b = u.resolvingSymlinksInPath().path
        return b.hasPrefix(a) ? String(b.dropFirst(a.count)).trimmingCharacters(in: ["/"]) : b
    }

    static func nice(_ f: String) -> String {
        let s = f.replacingOccurrences(of: ".png", with: "").replacingOccurrences(of: "_[0-9a-f]{8}_[0-9]+$", with: "", options: .regularExpression)
        guard let cut = s.range(of: "^[\\w.]*?Previews?_|^(?:\\w+\\.)*Preview[A-Za-z0-9]+_", options: .regularExpression) else { return s }
        // A preview with no name of its own has only a number there: then the function says more.
        let name = s[cut.upperBound...]
        return name.allSatisfy(\.isNumber) ? String(s[..<cut.upperBound].dropLast()) : String(name)
    }

    public static func load(_ base: URL) -> [Frame] {
        let all = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        let pngs = all.filter { $0.pathExtension == "png" }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        let standards = Dictionary(uniqueKeysWithValues: Set(pngs.map { $0.deletingLastPathComponent() }).map { ($0, Settings.above($0)) })
        var out = [Frame?](repeating: nil, count: pngs.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: pngs.count) { i in
            let f = Frame(pngs[i], under: base, standards[pngs[i].deletingLastPathComponent()]!)
            lock.withLock { out[i] = f }
        }
        return out.compactMap { $0 }
    }

    public func at(x: Double, y: Double) -> Node? {
        var best: Node?
        func walk(_ n: Node) {
            if n.box.has(x: x, y: y), n.box.w * n.box.h <= (best.map { $0.box.w * $0.box.h } ?? .infinity) { best = n }
            n.kids.forEach(walk)
        }
        root.map(walk)
        return best
    }

    #if canImport(CoreGraphics)
    public func at(_ p: CGPoint) -> Node? { at(x: p.x, y: p.y) }
    #endif
}

