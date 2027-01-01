// Versions of a preview with other settings: theme, screen, font size, language. The project's files are not touched: a
// generated Kotlin file calls the preview, and an init script adds that file to this one build.
import Foundation

public struct Options: Equatable, Sendable {
    public init(themes: [String] = [], screens: [String] = [], fonts: [Double] = [], locales: [String] = []) {
        (self.themes, self.screens, self.fonts, self.locales) = (themes, screens, fonts, locales)
    }
    public var themes: [String] = [], screens: [String] = [], fonts: [Double] = [], locales: [String] = []

    /// The screens of Google's @PreviewScreenSizes, in its order, and three it leaves out: a small phone, that phone held
    /// sideways, and a foldable held sideways, where a row beside a picture has the least room. Google's list also asks for the system bars, but `android preview render`
    /// does not draw them (tried with 1.1.17205650).
    public static let devices: [(name: String, spec: String)] = [
        ("phone", "spec:width=411dp,height=891dp"),
        ("phone-landscape", "spec:width=411dp,height=891dp,orientation=landscape,dpi=420"),
        ("foldable", "spec:width=673dp,height=841dp"),
        ("tablet", "spec:width=1280dp,height=800dp,dpi=240,orientation=portrait"),
        ("tablet-landscape", "spec:width=1280dp,height=800dp,dpi=240"),
        ("desktop", "spec:width=1920dp,height=1080dp,dpi=160"),
        ("small", "spec:width=320dp,height=640dp"),
        ("small-landscape", "spec:width=320dp,height=640dp,orientation=landscape"),
        ("foldable-landscape", "spec:width=673dp,height=841dp,orientation=landscape"),
    ]
    /// Narrow phones, then the first width of each other window size class.
    public static let widths = ["320", "360", "412", "600", "840", "1200", "1600"]
    /// Android's window size classes, each with its first dp:
    /// https://developer.android.com/develop/ui/compose/layouts/adaptive/use-window-size-classes
    static let widthClasses = [("compact", 0), ("medium", 600), ("expanded", 840), ("large", 1200), ("extra-large", 1600)]
    static let heightClasses = [("compact", 0), ("medium", 480), ("expanded", 900)]
    /// The windows on both sides of each limit, where a layout that follows the classes changes.
    public static let breakpoints = widthClasses.dropFirst().flatMap { ["\($0.1 - 1)x800", "\($0.1)x800"] } + ["891x479", "891x480", "411x899", "411x900"]
    /// The sizes of Google's @PreviewFontScale.
    public static let scales = [0.85, 1, 1.15, 1.3, 1.5, 1.8, 2]
    /// More than this is a mistake, not a review.
    public static let most = 120

    public static let help = """
        --dark, --light, --theme light,dark
        --devices  all screens, each with font 1 and 2: the check for a new or changed layout
        --breakpoints  windows on both sides of each limit of Android's window size classes: for a layout that changes at one
        --screen phone,phone-landscape,foldable,foldable-landscape,small,small-landscape,tablet,tablet-landscape,desktop | all | a width in dp: 320,600 | a window: 891x480
        --font 1,2 | all
        --locale ar,en
    """

    public var empty: Bool { themes.isEmpty && screens.isEmpty && fonts.isEmpty && locales.isEmpty }
    private static func plain(_ d: Double) -> String { String(format: "%g", d) }

    /// Takes the options out of a command line.
    public static func take(_ a: inout [String]) throws -> Options {
        var o = Options(), rest: [String] = [], i = 0
        func values(_ flag: String) throws -> [String] {
            i += 1
            guard i < a.count, !a[i].hasPrefix("--") else { throw Settings.Bad(why: "\(flag) needs a value") }
            return a[i].split(separator: ",").map(String.init)
        }
        while i < a.count {
            switch a[i] {
            case "--dark": o.themes.append("dark")
            case "--light": o.themes.append("light")
            case "--devices": (o.screens, o.fonts) = (o.screens + devices.map(\.name), [1, 2])
            case "--breakpoints": o.screens += breakpoints
            case "--theme":
                let v = try values("--theme")
                guard v.allSatisfy(["light", "dark"].contains) else { throw Settings.Bad(why: "--theme takes light and dark") }
                o.themes += v
            case "--screen":
                let v = try values("--screen")
                o.screens += v == ["all"] ? devices.map(\.name) : v
                if let bad = o.screens.first(where: { window($0) == nil }) {
                    throw Settings.Bad(why: "--screen does not know \"\(bad)\". It takes a width in dp, a window such as 891x480, all, or: \(devices.map(\.name).joined(separator: ", "))")
                }
            case "--font":
                let v = try values("--font")
                o.fonts += v == ["all"] ? scales : v.compactMap(Double.init)
                guard v == ["all"] || v.compactMap(Double.init).count == v.count, o.fonts.allSatisfy({ $0 >= 0.5 && $0 <= 4 }) else { throw Settings.Bad(why: "--font takes numbers from 0.5 to 4") }
            case "--locale":
                o.locales += try values("--locale")
                guard o.locales.allSatisfy({ $0.range(of: "^[A-Za-z0-9+-]+$", options: .regularExpression) != nil }) else { throw Settings.Bad(why: "--locale takes codes such as ar or en-GB") }
            default: rest.append(a[i])
            }
            i += 1
        }
        a = rest
        return o
    }

    /// The dp of a screen: a name, a width, or a width and a height.
    static func window(_ screen: String) -> (width: Int, height: Int?)? {
        let device = devices.first { $0.name == screen }?.spec
        let n = (device?.split { !$0.isNumber } ?? screen.split(separator: "x", omittingEmptySubsequences: false)).map { Int($0) ?? 0 }
        guard (1...(device == nil ? 2 : 3)).contains(n.count), n.allSatisfy((1...4000).contains) else { return nil }
        guard n.count > 1 else { return (n[0], nil) }
        let turned = device?.contains("landscape") == true && n[0] < n[1] || device?.contains("portrait") == true && n[0] > n[1]
        return turned ? (n[1], n[0]) : (n[0], n[1])
    }

    /// Which of the chosen screens is in which window size class, one line for width and one for height.
    public var classes: [String] {
        func line(_ head: String, _ all: [(String, Int)], _ size: (String) -> Int?) -> String? {
            let by = Dictionary(grouping: screens.filter { size($0) != nil }) { s in all.lastIndex { $0.1 <= size(s)! }! }
            return by.isEmpty ? nil : "WINDOW \(head) " + by.sorted { $0.key < $1.key }.map { "\(all[$0.key].0): \($0.value.joined(separator: ", "))" }.joined(separator: " | ")
        }
        return [line("width", Options.widthClasses) { Options.window($0)?.width }, line("height", Options.heightClasses) { Options.window($0)?.height }].compactMap { $0 }
    }

    public var args: [String] {
        var a: [String] = []
        if !themes.isEmpty { a += ["--theme", themes.joined(separator: ",")] }
        if !screens.isEmpty { a += ["--screen", screens.joined(separator: ",")] }
        if !fonts.isEmpty { a += ["--font", fonts.map(Options.plain).joined(separator: ",")] }
        if !locales.isEmpty { a += ["--locale", locales.joined(separator: ",")] }
        return a
    }

    // MARK: versions

    public enum Axis: String, CaseIterable { case theme, screen, font, language }
    public typealias Picks = [Axis: String]

    public func values(_ x: Axis) -> [String] {
        switch x {
        case .theme: themes
        case .screen: screens
        case .font: fonts.map(Options.plain)
        case .language: locales
        }
    }

    /// Every combination of the chosen values.
    public var combinations: [Picks] {
        Axis.allCases.reduce([Picks()]) { all, x in values(x).isEmpty ? all : all.flatMap { p in values(x).map { v in p.merging([x: v]) { $1 } } } }
    }

    static func label(_ p: Picks) -> String {
        Axis.allCases.compactMap { x in p[x].map { v in x == .font ? "font \(v)" : x == .screen && v.first?.isNumber == true ? "\(v) dp" : v } }.joined(separator: " · ")
    }

    /// The settings a preview was written with, changed by the picks.
    func apply(_ p: Picks, to written: [String: String]) -> [String: String] {
        var w = written
        if let t = p[.theme] { w["uiMode"] = "\((Int(w["uiMode"] ?? "") ?? 0) & ~0x30 | (t == "dark" ? 0x20 : 0x10))" }
        if let f = p[.font] { w["fontScale"] = f }
        if let l = p[.language] { w["locale"] = l }
        if let s = p[.screen] {
            if let d = Options.devices.first(where: { $0.name == s }) {
                (w["device"], w["widthDp"], w["heightDp"]) = (d.spec, nil, nil)
            } else if let n = Options.window(s), let h = n.height {
                // Two pixels for each dp, so that no size is rounded over a limit.
                (w["device"], w["widthDp"], w["heightDp"]) = ("spec:width=\(n.width)dp,height=\(h)dp,dpi=320", nil, nil)
            } else { w["widthDp"] = s }
        }
        return w
    }

    /// Two previews with the same key give the same picture. What is not set has its default.
    static func key(_ p: [String: String]) -> [String: String] {
        var k = p
        (k["name"], k["group"]) = (nil, nil)
        let mode = Int(p["uiMode"] ?? "") ?? 0
        k["uiMode"] = "\(mode & 0x30 == 0 ? mode | 0x10 : mode)"
        k["fontScale"] = plain(Double(p["fontScale"] ?? "") ?? 1)
        k["locale"] = p["locale"].flatMap { $0.isEmpty ? nil : $0 } ?? "en"
        return k
    }

    struct Version { let preview: String, title: String, picks: Picks, params: [String: String]; var control: Axis? }

    /// The versions of one preview function. `written`: its annotations, each with the settings it has.
    /// A control is the first version with one option left as written: it shows if that option does anything.
    func versions(_ preview: String, _ written: [[String: String]]) -> [Version] {
        var out: [Version] = [], seen = Set<[String: String]>()
        for w in written {
            for p in combinations {
                let params = apply(p, to: w)
                if seen.insert(Options.key(params)).inserted { out.append(Version(preview: preview, title: w["name"] ?? "", picks: p, params: params)) }
            }
        }
        if let w = written.first, let p = combinations.first {
            for x in Axis.allCases where p[x] != nil {
                var q = p
                q[x] = nil
                out.append(Version(preview: preview, title: w["name"] ?? "", picks: q, params: apply(q, to: w), control: x))
            }
        }
        return out
    }

    /// The options that do nothing on a preview: every picture is the same as the control. `picture` gives a version's bytes.
    static func idle(_ v: [Version], _ picture: (Int) -> Data?) -> [Axis] {
        v.indices.compactMap { c in
            guard let x = v[c].control, let plain = picture(c) else { return nil }
            let others = v.indices.filter { i in v[i].control == nil && v[i].title == v[c].title && key(v[i].params) != key(v[c].params) && Axis.allCases.allSatisfy { $0 == x || v[i].picks[$0] == v[c].picks[$0] } }
            return !others.isEmpty && others.allSatisfy { picture($0) == plain } ? x : nil
        }
    }

    /// The pictures of versions in the order of the plan: by preview, then as chosen. Others keep their order.
    public static func sorted(_ frames: [Frame], _ previews: [String]) -> [Frame] {
        func rank(_ f: Frame) -> (Int, Substring) { (previews.firstIndex { f.file.hasPrefix($0 + "_") } ?? .max, f.png.deletingPathExtension().lastPathComponent.suffix(10)) }
        return frames.first?.folder.contains("/options/") == true ? frames.sorted { rank($0) < rank($1) } : frames
    }

    // MARK: the generated file

    static let package = "mistara.options", file = "MistaraOptions"
    /// What the generated file writes for an element without any room, where a text has what is wrong with it.
    static let noRoom = "no room at all"
    private static let ints: Set = ["apiLevel", "widthDp", "heightDp", "uiMode", "wallpaper"], flags: Set = ["showSystemUi", "showBackground"], texts: Set = ["locale", "device"]

    private static func literal(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "$", with: "\\$") + "\"" }

    static func annotation(_ p: [String: String]) -> String {
        p.sorted { $0.key < $1.key }.compactMap { k, v in
            if ints.contains(k), let n = Int(v) { return "\(k) = \(n)" }
            if flags.contains(k), let b = Bool(v) { return "\(k) = \(b)" }
            if k == "fontScale", let d = Double(v) { return "\(k) = \(d)f" }
            if k == "backgroundColor", let n = Int64(v) { return "\(k) = \(n)L" }
            if texts.contains(k) { return "\(k) = \(literal(v))" }
            return nil
        }.joined(separator: ", ")
    }

    /// `calls`: the class and function of a preview, and the settings to call it with. `texts`: the folder where each version, V0.txt and
    /// so on, writes the texts that do not fit. Only a text itself knows its lines: the tree has its whole words, and no letter that is missing.
    static func kotlin(_ calls: [(type: String, name: String, params: [String: String])], package: String, texts: String) -> String {
        """
        // Generated by Mistara for one build. It is not part of the project.
        @file:Suppress("ALL")

        package \(package)

        import androidx.compose.runtime.Composable
        import androidx.compose.runtime.Composer
        import androidx.compose.runtime.currentComposer
        import androidx.compose.runtime.remember
        import androidx.compose.ui.Modifier
        import androidx.compose.ui.draw.drawBehind
        import androidx.compose.ui.layout.Layout
        import androidx.compose.ui.layout.positionInRoot
        import androidx.compose.ui.node.RootForTest
        import androidx.compose.ui.platform.LocalView
        import androidx.compose.ui.semantics.SemanticsActions
        import androidx.compose.ui.semantics.SemanticsNode
        import androidx.compose.ui.semantics.SemanticsProperties
        import androidx.compose.ui.semantics.getOrNull
        import androidx.compose.ui.text.TextLayoutResult
        import androidx.compose.ui.text.TextMeasurer
        import androidx.compose.ui.text.style.Hyphens
        import androidx.compose.ui.tooling.preview.Preview
        import androidx.compose.ui.unit.TextUnit

        /** By name, because most previews are private, and may be in a module that this one does not compile against. */
        @Composable
        private fun Call(type: String, name: String, texts: String) {
            val preview = Class.forName(type).getDeclaredMethod(name, Composer::class.java, Int::class.javaPrimitiveType)
            preview.isAccessible = true
            preview.invoke(remember { owner(preview) }, currentComposer, 0)
            val root = (LocalView.current as? RootForTest)?.semanticsOwner ?: return
            // Drawn after the preview, when every text has its lines. It takes no room.
            Layout(modifier = Modifier.drawBehind { java.io.File(texts).writeText((misfits(root.unmergedRootSemanticsNode) + roomless(root.unmergedRootSemanticsNode)).joinToString("\\n")) }) { _, _ -> layout(0, 0) {} }
        }

        /** An object, or a new one of a class: only a function at the top of a file needs none. */
        private fun owner(preview: java.lang.reflect.Method): Any? {
            if (java.lang.reflect.Modifier.isStatic(preview.modifiers)) return null
            val type = preview.declaringClass
            // Kotlin keeps an object in a field of its own, and a companion object in one of the class around it.
            return listOfNotNull(type, type.enclosingClass).flatMap { it.declaredFields.toList() }.firstOrNull { it.type == type && java.lang.reflect.Modifier.isStatic(it.modifiers) }
                ?.apply { isAccessible = true }?.get(null) ?: type.getDeclaredConstructor().apply { isAccessible = true }.newInstance()
        }

        /** One line for each text that does not fit: left, top, right and bottom in px, what is wrong, and the text. */
        private fun misfits(node: SemanticsNode): List<String> {
            val all = mutableListOf<TextLayoutResult>()
            if (node.size.width > 0 && node.size.height > 0 && !faded(node)) node.config.getOrNull(SemanticsActions.GetTextLayoutResult)?.action?.invoke(all)
            val at = node.positionInRoot
            return all.mapNotNull { t -> misfit(measured(t, node))?.let { listOf(at.x, at.y, at.x + node.size.width, at.y + node.size.height, it, t.layoutInput.text.text.replace(Regex("\\\\s+"), " ")).joinToString("\\t") } } +
                node.children.flatMap(::misfits)
        }

        /** One line for each element that people can press and that got no room: `android` leaves it out of the tree. The box is that of the nearest layout around it that has room. */
        private fun roomless(node: SemanticsNode): List<String> {
            val says = node.config
            if (says.any { it.key.name == "HideFromAccessibility" || it.key.name == "InvisibleToUser" }) return emptyList()
            val pressed = SemanticsActions.OnClick in says || SemanticsActions.SetText in says || SemanticsActions.SetProgress in says
            if (pressed && node.layoutInfo.isPlaced && (node.size.width == 0 || node.size.height == 0) && !faded(node)) {
                val around = generateSequence(node.layoutInfo.parentInfo) { it.parentInfo }.firstOrNull { it.width > 0 && it.height > 0 } ?: return emptyList()
                val at = around.coordinates.positionInRoot()
                val name = words(node) ?: says.getOrNull(SemanticsProperties.Role)?.toString() ?: "Element"
                return listOf(listOf(at.x, at.y, at.x + around.width, at.y + around.height, "\(noRoom)", name.replace(Regex("\\\\s+"), " ")).joinToString("\\t"))
            }
            // The parts of a text are its links, and one on a line that is cut has no size. The text says that it is cut.
            return if (SemanticsProperties.Text in says) emptyList() else node.children.flatMap(::roomless)
        }

        private fun words(node: SemanticsNode): String? =
            (node.config.getOrNull(SemanticsProperties.ContentDescription)?.joinToString(" ") ?: node.config.getOrNull(SemanticsProperties.Text)?.joinToString(" ") { it.text })
                ?.takeIf { it.isNotBlank() } ?: node.children.firstNotNullOfOrNull(::words)

        /** Whether a layer around the text has no opacity. Compose knows and does not say it in public: without an answer the text is checked. */
        private fun faded(node: SemanticsNode) = runCatching {
            node.javaClass.methods.first { it.name.startsWith("isTransparent") }.invoke(node) as Boolean
        }.getOrDefault(false)

        /** The lines as they are drawn. A text whose style sets no size answers with lines of a wrong size: these are measured again. With autosize the answer has the size that was chosen. */
        private fun measured(given: TextLayoutResult, node: SemanticsNode): TextLayoutResult {
            val t = given.layoutInput
            if (t.style.fontSize != TextUnit.Unspecified || autoSized(node)) return given
            return TextMeasurer(t.fontFamilyResolver, node.layoutInfo.density, t.layoutDirection)
                .measure(t.text, t.style, t.overflow, t.softWrap, t.maxLines, t.placeholders, t.constraints)
        }

        /** Whether the text chooses its own size. Only its modifier knows: without an answer the text is measured again. */
        private fun autoSized(node: SemanticsNode) = node.layoutInfo.getModifierInfo().any { info ->
            runCatching { info.modifier.javaClass.getDeclaredField("autoSize").apply { isAccessible = true }.get(info.modifier) }.getOrNull() != null
        }

        private fun misfit(t: TextLayoutResult): String? {
            val text = t.layoutInput.text.text
            if (t.layoutInput.style.hyphens != Hyphens.Auto) {
                for (line in 0 until t.lineCount - 1) {
                    val end = t.getLineEnd(line)
                    if (end in 1 until text.length && joined(text[end - 1]) && joined(text[end])) {
                        val from = text.take(end).indexOfLast { !joined(it) } + 1
                        return "breaks as " + text.substring(from, end) + " / " + text.substring(end).takeWhile(::joined)
                    }
                }
            }
            if ((0 until t.lineCount).any(t::isLineEllipsized)) return "ends in …"
            if (t.multiParagraph.didExceedMaxLines) return "is cut after " + t.lineCount + (if (t.lineCount == 1) " line" else " lines")
            // A box a little lower than its line cuts nothing: the room above and below the letters is empty.
            val low = t.getLineBaseline(t.lineCount - 1) > t.size.height
            // One dp more than the box is the empty room beside the last letter.
            val wide = (0 until t.lineCount).any { t.getLineRight(it) - t.getLineLeft(it) > t.size.width + t.layoutInput.density.density }
            return if (t.hasVisualOverflow && (low || wide)) "is cut" else null
        }

        /** Whether a letter belongs to a word, in a script that has spaces between words. */
        private fun joined(c: Char) = (c.isLetterOrDigit() || Character.getType(c) == Character.NON_SPACING_MARK.toInt()) &&
            Character.UnicodeScript.of(c.code).name !in setOf("HAN", "HIRAGANA", "KATAKANA", "THAI", "LAO", "KHMER", "MYANMAR")

        """ + calls.enumerated().map { i, c in "\n@Preview(\(annotation(c.params)))\n@Composable\ninternal fun V\(i)() = Call(\(literal(c.type)), \"\(c.name)\", \(literal("\(texts)/V\(i).txt")))\n" }.joined()
    }

    static func script(module: String, folder: String) -> String {
        func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'") + "'" }
        return """
        // Generated by Mistara: adds its file to the build that renders versions.
        gradle.beforeProject { p ->
            if (p.path == \(quoted(module))) ['com.android.application', 'com.android.library'].each { id ->
                p.pluginManager.withPlugin(id) {
                    p.androidComponents.onVariants(p.androidComponents.selector().all()) { v -> v.sources.kotlin?.addStaticSourceDirectory(\(quoted(folder))) }
                }
            }
        }

        """
    }
}
