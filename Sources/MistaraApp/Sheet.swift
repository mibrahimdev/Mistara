// Many previews on one canvas, and the panel that chooses their options.
import AppKit
import MistaraCore
import SwiftUI

/// The red grid, the gaps, the touch areas and what TalkBack has no name for, in one picture. `grid`: its step in dp, nil for no grid.
struct Marks {
    var grid: Double?, all = false, touch = false, talk = false

    /// What is wrong in a picture, of the kinds that are on.
    func count(_ f: Frame) -> Int { f.report.off.count + f.report.unfit.count + (touch ? f.report.targets.count : 0) + (talk ? f.report.silent.count : 0) }

    @MainActor static func tag(_ c: inout GraphicsContext, _ t: String, _ p: CGPoint, _ col: Color, _ size: Double = 10, width: Double) {
        let x = c.resolve(Text(t).font(.system(size: size, weight: .bold)).foregroundStyle(.white)), m = x.measure(in: CGSize(width: 400, height: 40))
        let w = m.width + 6, at = CGPoint(x: min(max(p.x, w / 2), max(width - w / 2, w / 2)), y: p.y)
        c.fill(Path(roundedRect: CGRect(x: at.x - w / 2, y: at.y - m.height / 2, width: w, height: m.height), cornerRadius: 3), with: .color(col))
        c.draw(x, at: at)
    }

    @MainActor func draw(_ c: inout GraphicsContext, _ frame: Frame, _ s: Double) {
        func r(_ b: Box) -> CGRect { CGRect(x: b.l * s, y: b.t * s, width: b.w * s, height: b.h * s) }
        let width = frame.size.width * s
        if let grid {
            var p = Path()
            for x in stride(from: 0, through: frame.size.width, by: grid) { p.move(to: CGPoint(x: x * s, y: 0)); p.addLine(to: CGPoint(x: x * s, y: frame.size.height * s)) }
            for y in stride(from: 0, through: frame.size.height, by: grid) { p.move(to: CGPoint(x: 0, y: y * s)); p.addLine(to: CGPoint(x: width, y: y * s)) }
            c.stroke(p, with: .color(.off.opacity(0.28)), lineWidth: 0.5)
        }
        let list = frame.report.spaces.filter { all || $0.grade == .off }
        func colour(_ g: Grade) -> Color { g == .off ? .off : g == .good ? .good : .soft }
        for x in list { c.fill(Path(r(x.box)), with: .color(colour(x.grade).opacity(x.grade == .off ? 0.45 : 0.2))) }
        for x in list.sorted(by: { ($0.grade == .off ? 1 : 0) < ($1.grade == .off ? 1 : 0) }) where x.grade != .key {
            Marks.tag(&c, x.grade == .off ? "\(x.text) ✕" : x.text, CGPoint(x: x.box.rect.midX * s, y: x.box.rect.midY * s), colour(x.grade), width: width)
        }
        for t in frame.report.unfit {
            c.stroke(Path(r(t.box)), with: .color(.off), lineWidth: 2)
            Marks.tag(&c, "cut", CGPoint(x: min(t.box.rect.midX, frame.size.width - 12) * s, y: max(t.box.t * s, 8)), .off, width: width)
        }
        if touch {
            for t in frame.report.targets {
                c.stroke(Path(r(t.box)), with: .color(.off), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                Marks.tag(&c, String(format: "%.0f × %.0f", t.box.w, t.box.h), CGPoint(x: t.box.rect.midX * s, y: max(t.box.t * s, 8)), .off, width: width)
            }
        }
        if talk {
            for t in frame.report.silent {
                c.stroke(Path(r(t.box)), with: .color(.off), lineWidth: 2)
                Marks.tag(&c, "no name", CGPoint(x: t.box.rect.midX * s, y: t.box.b * s - 8), .off, width: width)
            }
        }
    }
}

/// Side by side, and on to the next line when the width is full.
struct Flow: Layout {
    var gap = 24.0
    /// The height of a line whose views stand in its middle, for a row of controls. Nil: the tallest view, from the top.
    var row: Double?

    private func place(_ width: Double, _ views: Subviews) -> (size: CGSize, at: [CGPoint]) {
        var x = 0.0, y = 0.0, line = 0.0, widest = 0.0, at: [CGPoint] = []
        for v in views {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { (x, y, line) = (0, y + line + gap, 0) }
            at.append(CGPoint(x: x, y: y + (row.map { ($0 - s.height) / 2 } ?? 0)))
            (x, line, widest) = (x + s.width + gap, row ?? max(line, s.height), max(widest, x + s.width))
        }
        return (CGSize(width: widest, height: y + line), at)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { place(proposal.width ?? .infinity, subviews).size }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, p) in zip(subviews, place(bounds.width, subviews).at) { v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified) }
    }
}

/// One picture with its name above it.
struct Tile: View {
    let frame: Frame, marks: Marks, scale: Double

    var body: some View {
        let w = frame.size.width * scale, h = frame.size.height * scale, wrong = marks.count(frame)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(frame.title).font(.system(size: 12, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                if wrong > 0 { Text("\(wrong)").font(.system(size: 10, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 5).background(Capsule().fill(Color.off)) }
                Text(String(format: "%.0f × %.0f", frame.size.width, frame.size.height)).font(.system(size: 10)).foregroundStyle(Color.soft).fixedSize()
            }.frame(width: max(w, 150), alignment: .leading)
            Image(decorative: frame.image, scale: 1).resizable().interpolation(.high).frame(width: w, height: h)
                .overlay { Canvas { c, _ in marks.draw(&c, frame, scale) } }.clipped()
                .background(Color.white).overlay(Rectangle().stroke(Color.line))
        }
    }
}

/// The sheet in the window. A click opens the picture alone.
struct Sheet: View {
    @EnvironmentObject var desk: Desk
    let frames: [Frame]

    var body: some View {
        GeometryReader { g in
            let room = g.size.width - 48
            ScrollView {
                Flow { ForEach(frames) { f in
                    Tile(frame: f, marks: desk.marks, scale: min(desk.zoom, room / f.size.width))
                        .contentShape(Rectangle()).onTapGesture { desk.sheet = false; desk.pick(f.id) }.accessibilityAddTraits(.isButton)
                } }.frame(maxWidth: .infinity, alignment: .topLeading).padding(24)
            }
        }
    }
}

/// The sheet as one picture, for a ticket.
@MainActor enum SheetPicture {
    static func save(_ frames: [Frame], title: String, marks: Marks = Marks(touch: true, talk: true), scale: Double = 1, to u: URL) -> Bool {
        // About as wide as high, and never narrower than the widest picture.
        let widest = frames.map(\.size.width).max() ?? 0, area = frames.reduce(0) { $0 + ($1.size.width + 24) * ($1.size.height + 60) }
        let room = max(1400, widest * scale, area.squareRoot() * 1.2 * scale)
        let view = VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 18, weight: .semibold))
            Flow { ForEach(frames) { Tile(frame: $0, marks: marks, scale: scale) } }
        }.frame(maxWidth: room, alignment: .topLeading).padding(24).background(Color.paper).foregroundStyle(Color.ink).environment(\.colorScheme, .light)
        let r = ImageRenderer(content: view)
        r.proposedSize = ProposedViewSize(width: room + 48, height: nil)
        // Sharp, but within what a picture can hold.
        var size = CGSize.zero
        r.render { s, _ in size = s }
        r.scale = min(2, 14_000 / max(size.width, size.height, 1), (120_000_000 / max(size.width * size.height, 1)).squareRoot())
        guard !frames.isEmpty, let i = r.cgImage, let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { return false }
        return (try? d.write(to: u)) != nil
    }
}

/// The options, one line for each kind. Several can be on: then every combination is rendered.
struct OptionsPanel: View {
    @EnvironmentObject var desk: Desk
    static let names = ["phone": "Phone", "phone-landscape": "Phone, landscape", "foldable": "Foldable", "tablet": "Tablet", "tablet-landscape": "Tablet, landscape", "desktop": "Desktop",
                        "small": "Small phone", "small-landscape": "Small phone, landscape", "foldable-landscape": "Foldable, landscape"]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            line("Theme") {
                chip("Light", \.themes, "light"); chip("Dark", \.themes, "dark")
            }
            line("Screen") {
                ForEach(Options.widths, id: \.self) { chip("\($0) dp", \.screens, $0) }
                ForEach(Options.devices, id: \.name) { chip(Self.names[$0.name] ?? $0.name, \.screens, $0.name).help(Options(screens: [$0.name]).classes.joined(separator: "\n")) }
                all("screens", Options.devices.map(\.name))
                all("breakpoints", Options.breakpoints)
            }
            line("Font") { ForEach(Options.scales, id: \.self) { chip(String(format: "%g", $0), \.fonts, $0) } }
            line("Language") { ForEach(desk.locales, id: \.self) { chip(Locale(identifier: "en").localizedString(forIdentifier: $0) ?? $0, \.locales, $0) } }
        }.font(.system(size: 12)).padding(.horizontal, 16).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func all(_ name: String, _ screens: [String]) -> some View {
        let on = screens.allSatisfy(desk.options.screens.contains)
        return Button("\(on ? "No" : "All") \(name)") {
            desk.options.screens.removeAll(where: screens.contains)
            if !on { desk.options.screens += screens }
        }.buttonStyle(.link).padding(.vertical, 3)
    }

    private func line(_ name: String, @ViewBuilder _ chips: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(name).foregroundStyle(Color.soft).frame(width: 64, alignment: .leading).padding(.top, 3)
            Flow(gap: 6) { chips() }
        }
    }

    private func chip<V: Equatable>(_ name: String, _ path: WritableKeyPath<Options, [V]>, _ value: V) -> some View {
        let on = desk.options[keyPath: path].contains(value)
        return Button { if on { desk.options[keyPath: path].removeAll { $0 == value } } else { desk.options[keyPath: path].append(value) } } label: {
            Text(name).foregroundStyle(on ? .white : Color.ink).padding(.horizontal, 9).padding(.vertical, 3)
                .background(Capsule().fill(on ? Color.good : Color.side)).contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }
}
