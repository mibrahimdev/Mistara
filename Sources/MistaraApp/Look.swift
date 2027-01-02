// The window.
import AppKit
import Combine
import MistaraCore
import SwiftUI

// MARK: look

extension Color {
    init(_ h: UInt32) { self.init(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
    static let paper = Color(0xF4F2EE), side = Color(0xE8E5DE), ink = Color(0x1D1C1A), soft = Color(0x5E5A52), line = Color(0xD6D2CA)
    static let off = Color(0xD3122A), good = Color(0x1D5FD1)
}

struct Stage: View {
    @EnvironmentObject var desk: Desk
    let frame: Frame

    var body: some View {
        GeometryReader { g in
            let s = min((g.size.width - 56) / frame.size.width, (g.size.height - 56) / frame.size.height, 3)
            let size = CGSize(width: frame.size.width * s, height: frame.size.height * s)
            ZStack(alignment: .topLeading) {
                Image(decorative: frame.image, scale: 1).resizable().interpolation(.high)
                if let o = desk.other.flatMap({ id in desk.frames.first { $0.id == id } }) {
                    Image(decorative: o.image, scale: 1).resizable().interpolation(.high)
                        .mask(alignment: .leading) { Rectangle().frame(width: size.width * desk.wipe) }
                    wipeBar(size, o)
                }
                Canvas { c, _ in draw(&c, s) }
            }
            .frame(width: size.width, height: size.height)
            .background(Color.white)
            .overlay(Rectangle().stroke(Color.line))
            .onContinuousHover { h in
                if case .active(let p) = h { desk.hover = CGPoint(x: p.x / s, y: p.y / s) } else { desk.hover = nil }
            }
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                if desk.other != nil { desk.wipe = min(max(d.location.x / size.width, 0), 1) }
            }.onEnded { d in
                if desk.other == nil { desk.pin = desk.pin == nil ? frame.at(CGPoint(x: d.location.x / s, y: d.location.y / s)) : nil }
            })
            .position(x: g.size.width / 2, y: g.size.height / 2)
        }
    }

    func wipeBar(_ size: CGSize, _ o: Frame) -> some View {
        ZStack(alignment: .top) {
            Rectangle().fill(Color.ink).frame(width: 2, height: size.height)
            HStack(spacing: 8) { Text(o.side); Text("|"); Text(frame.side) }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(Color.ink)).fixedSize().offset(y: -22)
        }
        .frame(width: 2).offset(x: size.width * desk.wipe - 1)
    }

    func draw(_ c: inout GraphicsContext, _ s: Double) {
        func r(_ b: Box) -> CGRect { CGRect(x: b.l * s, y: b.t * s, width: b.w * s, height: b.h * s) }
        func tag(_ t: String, _ p: CGPoint, _ col: Color, _ size: Double = 10) { Marks.tag(&c, t, p, col, size, width: frame.size.width * s) }
        desk.marks.draw(&c, frame, s)
        if let f = desk.focus { c.stroke(Path(r(f.box).insetBy(dx: -4, dy: -4)), with: .color(.ink), lineWidth: 2) }
        guard desk.other == nil else { return }
        if let a = desk.pin {
            c.stroke(Path(r(a.box)), with: .color(.good), lineWidth: 2)
            if let h = desk.hover.flatMap(frame.at), h !== a {
                for (from, to) in ruler(a.box, h.box) {
                    let d = abs(to.x - from.x) + abs(to.y - from.y)
                    var p = Path(); p.move(to: CGPoint(x: from.x * s, y: from.y * s)); p.addLine(to: CGPoint(x: to.x * s, y: to.y * s))
                    c.stroke(p, with: .color(.good), lineWidth: 1.5)
                    tag(String(format: "%.1f", d), CGPoint(x: (from.x + to.x) / 2 * s, y: (from.y + to.y) / 2 * s), .good, 11)
                }
            }
        }
        if let h = desk.hover.flatMap(frame.at) {
            c.stroke(Path(r(h.box)), with: .color(.good), lineWidth: 1)
            if desk.pin == nil { tag(String(format: "%.0f × %.0f", h.box.w, h.box.h), CGPoint(x: h.box.rect.midX * s, y: h.box.b * s + 8), .good) }
        }
    }

    /// Distance from the pinned box to the box under the pointer: outside gaps, or the four insets when one holds the other.
    func ruler(_ a: Box, _ b: Box) -> [(CGPoint, CGPoint)] {
        var out: [(CGPoint, CGPoint)] = []
        func seg(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
            if abs(x2 - x1) + abs(y2 - y1) > 0.3 { out.append((CGPoint(x: x1, y: y1), CGPoint(x: x2, y: y2))) }
        }
        let cx = a.rect.midX, cy = a.rect.midY
        if b.l >= a.r { seg(a.r, cy, b.l, cy) } else if b.r <= a.l { seg(b.r, cy, a.l, cy) } else { seg(a.l, cy, b.l, cy); seg(a.r, cy, b.r, cy) }
        if b.t >= a.b { seg(cx, a.b, cx, b.t) } else if b.b <= a.t { seg(cx, b.b, cx, a.t) } else { seg(cx, a.t, cx, b.t); seg(cx, a.b, cx, b.b) }
        return out
    }
}

struct Window: View {
    @EnvironmentObject var desk: Desk
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 260).background(Color.side)
            VStack(spacing: 0) {
                bar
                Divider().overlay(Color.line)
                if desk.tree != nil, desk.choosing { OptionsPanel(); Divider().overlay(Color.line) }
                if let s = desk.rendering {
                    TimelineView(.periodic(from: .now, by: 0.1)) { t in
                        Text(desk.started.map { "Rendering \(s.name)  " + String(format: "%.1f s", max(0, t.date.timeIntervalSince($0))) } ?? "\(s.name) waits for another render").font(.system(size: 11, weight: .semibold).monospacedDigit()).padding(.top, 8)
                    }
                } else if !desk.note.isEmpty { Text(desk.note).font(.system(size: 11)).lineLimit(6).textSelection(.enabled).padding(.top, 8).padding(.horizontal, 16) }
                if desk.sheet, !desk.tiles.isEmpty { Sheet(frames: desk.tiles) } else if let f = desk.frame { Stage(frame: f) } else {
                    Text(desk.loading ? "Reading the renders…" : desk.tree != nil ? desk.listed && desk.sources.isEmpty ? "This project has no @Preview functions that Mistara can list." : "Press play beside a file to render its previews." : "Open your project, the folder with gradlew. Or drop a folder of renders here.").foregroundStyle(Color.soft).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                status
            }.background(Color.paper)
            findings.frame(width: 250).background(Color.side)
        }
        .foregroundStyle(Color.ink).environment(\.colorScheme, .light)
        .onReceive(tick) { _ in desk.watch(); desk.refresh() }
        .task { await desk.begin() }
        .dropDestination(for: URL.self) { u, _ in if let f = u.first { desk.open(f) }; return !u.isEmpty }
    }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Mistara").font(.system(size: 15, weight: .semibold))
                    Text("renders on \(desk.machine.host ?? "this Mac")").font(.system(size: 10)).foregroundStyle(Color.soft)
                }
                Spacer()
                Button("Open…") { desk.choose() }.keyboardShortcut("o")
            }.padding(12)
            Menu(desk.tree.map { ($0 as NSString).lastPathComponent } ?? "Choose a worktree") {
                ForEach(desk.near, id: \.self) { t in Button((t as NSString).lastPathComponent) { desk.open(URL(fileURLWithPath: t)) } }
                if desk.team.host != nil || desk.near.isEmpty {
                    Section(desk.team.host.map { "On \($0)" } ?? "") { ForEach(desk.far, id: \.self) { t in Button((t as NSString).lastPathComponent) { desk.open(tree: t, on: desk.team) } } }
                }
            }.padding(.horizontal, 12).padding(.bottom, 8)
            TextField("Search frames", text: $desk.search).textFieldStyle(.roundedBorder).padding(.horizontal, 12).padding(.bottom, 8)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if desk.tree != nil { ForEach((desk.sources.filter { !desk.frames(of: $0).isEmpty } + desk.sources.filter { desk.frames(of: $0).isEmpty }).filter { s in desk.search.isEmpty || "\(s.id) \(s.previews)".localizedCaseInsensitiveContains(desk.search) }) { file($0) } }
                    else { ForEach(desk.shown, id: \.0) { folder, frames in
                        Text(folder).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.soft).lineLimit(1).truncationMode(.middle).padding(.horizontal, 12).padding(.top, 8)
                        ForEach(frames) { row($0) }
                    } }
                }.padding(.bottom, 12)
            }
        }
    }

    func file(_ s: Source) -> some View {
        let done = desk.frames(of: s)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(s.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Text("\(s.module) · \(s.previews.count) preview\(s.previews.count == 1 ? "" : "s")").font(.system(size: 10)).foregroundStyle(Color.soft)
                }
                Spacer(minLength: 0)
                if desk.rendering == s { ProgressView().controlSize(.small) }
                else { Button { desk.render(s) } label: { Image(systemName: "play.fill") }.buttonStyle(.borderless).accessibilityLabel("Render \(s.name)") }
            }.padding(.horizontal, 12).padding(.top, 8).contentShape(Rectangle()).onTapGesture { desk.source = s; if let f = done.first { desk.pick(f.id) } }
            ForEach(done) { row($0) }
            let versions = desk.versions(of: s)
            if !versions.isEmpty {
                Text("With options").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.soft).padding(.horizontal, 12).padding(.top, 4)
                ForEach(versions) { row($0) }
            }
        }
    }

    func row(_ f: Frame) -> some View {
        Button { desk.pick(f.id) } label: {
            HStack(spacing: 8) {
                Image(decorative: f.image, scale: 1).resizable().scaledToFit().frame(width: 36, height: 36)
                Text(f.title).font(.system(size: 12)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if f.root == nil { Text("picture").font(.system(size: 10)).foregroundStyle(Color.soft) }
                else if desk.marks.count(f) == 0 { Text("✓").foregroundStyle(Color.good) }
                else { Text("\(desk.marks.count(f))").font(.system(size: 11, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 6).background(Capsule().fill(Color.off)) }
            }
            .padding(.horizontal, 8).padding(.vertical, 4).contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 8).fill(f.id == desk.picked ? Color.white : .clear))
        }.buttonStyle(.plain).padding(.horizontal, 6)
    }

    var bar: some View {
        Flow(gap: 10, row: 24) {
            Toggle("Grid", isOn: $desk.grid).keyboardShortcut("g").help("Show or hide the red grid (⌘G)")
            Picker("", selection: $desk.step) { Text("4 dp").tag(4.0); Text("8 dp").tag(8.0) }.pickerStyle(.segmented).frame(width: 96).labelsHidden().disabled(!desk.grid)
            Toggle("All spaces", isOn: $desk.allSpaces).keyboardShortcut("a", modifiers: [.command, .shift])
            Toggle("Touch", isOn: $desk.touch).keyboardShortcut("t").help("Mark touch areas that are too small (⌘T)")
            Toggle("TalkBack", isOn: $desk.talk).keyboardShortcut("b").help("Mark what people can press and TalkBack has no name for (⌘B)")
            if desk.tree != nil {
                Toggle("Live", isOn: $desk.live).help("Render again when a Kotlin file is saved")
                Toggle("Options", isOn: $desk.choosing).toggleStyle(.button).keyboardShortcut("o", modifiers: [.command, .shift]).help("Theme, screen, font and language of the open preview (⇧⌘O)")
                Button(desk.options.empty ? "Render" : "Render \(desk.options.combinations.count) version\(desk.options.combinations.count == 1 ? "" : "s")") { if let s = desk.source { desk.render(s, one: !desk.options.empty) } }
                    .keyboardShortcut("r").disabled(desk.source == nil || desk.rendering != nil)
            }
            Toggle("Sheet", isOn: $desk.sheet).keyboardShortcut("s", modifiers: [.command, .shift]).help("All pictures of this file, or of the last options, on one sheet (⇧⌘S)")
            if desk.sheet {
                Slider(value: $desk.zoom, in: 0.2...2).frame(width: 70).help("Size")
                Button("Save…") { desk.saveSheet() }.disabled(desk.tiles.isEmpty)
            } else if !desk.twins.isEmpty {
                Picker("Compare", selection: $desk.other) {
                    Text("off").tag(String?.none)
                    ForEach(desk.twins) { Text($0.side).tag(String?.some($0.id)) }
                }.frame(width: 150)
            }
        }.toggleStyle(.switch).controlSize(.small).tint(Color.good).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 10).frame(maxWidth: .infinity, alignment: .leading)
    }

    var status: some View {
        HStack {
            if let h = desk.hover.flatMap({ p in desk.frame?.at(p) }) {
                Text(h.name).bold(); Text(h.place); Text(String(format: "%.1f × %.1f dp", h.box.w, h.box.h))
            } else if desk.pin != nil { Text("Point at another element to read the distance. Click to let go.") }
            else if desk.sheet { Text("Click a picture to open it alone.") }
            else { Text(desk.other == nil ? "Point at an element for its size. Click it, then point at another for the distance." : "Drag across the picture to compare.") }
            Spacer()
            if desk.sheet { Text("\(desk.tiles.count) pictures") } else if let f = desk.frame { Text(String(format: "%.0f × %.0f dp", f.size.width, f.size.height)) }
        }.font(.system(size: 11)).foregroundStyle(Color.soft).padding(.horizontal, 16).frame(height: 28)
    }

    var findings: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if desk.sheet {
                    let all = desk.tiles, off = Dictionary(grouping: all.flatMap { f in f.report.off.map { (f, $0) } }) { "\($1.text)|\($1.name), \($1.kind)|\($1.place)" }
                    Text(off.isEmpty ? "All spaces on the scale" : "\(off.count) off the scale").font(.system(size: 15, weight: .semibold))
                    ForEach(off.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }, id: \.key) { key, hits in
                        let part = key.components(separatedBy: "|"), n = Set(hits.map(\.0.id)).count
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(part[0]).font(.system(size: 13, weight: .bold)).foregroundStyle(Color.off).frame(width: 34, alignment: .trailing)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(part[1]).font(.system(size: 12))
                                Text("\(part[2]) · \(n) of \(all.count)").font(.system(size: 11)).foregroundStyle(Color.soft)
                            }
                        }.padding(6)
                    }
                    let cut = all.filter { !$0.report.unfit.isEmpty }
                    if !cut.isEmpty {
                        Text("Cut off or squeezed in \(cut.count) of \(all.count)").font(.system(size: 13, weight: .semibold)).padding(.top, 8)
                        ForEach(cut) { Text($0.title).font(.system(size: 11)) }
                    }
                    if desk.touch {
                        let small = all.filter { !$0.report.targets.isEmpty }
                        Text(small.isEmpty ? "All touch sizes are fine" : "Touch areas too small in \(small.count) of \(all.count)").font(.system(size: 13, weight: .semibold)).padding(.top, 8)
                        ForEach(small) { Text($0.title).font(.system(size: 11)) }
                    }
                    if desk.talk {
                        let silent = all.filter { !$0.report.silent.isEmpty }
                        Text(silent.isEmpty ? "TalkBack has a name for everything" : "TalkBack has no name in \(silent.count) of \(all.count)").font(.system(size: 13, weight: .semibold)).padding(.top, 8)
                        ForEach(silent) { Text($0.title).font(.system(size: 11)) }
                    }
                } else if let f = desk.frame {
                    let off = f.report.off
                    Text(f.root == nil ? "Picture only" : off.isEmpty ? "All spaces on the scale" : "\(off.count) off the scale").font(.system(size: 15, weight: .semibold))
                    Text(f.root == nil ? "No component tree, so only the grid works." : "Scale: \(f.standard.scale.map { String(format: "%g", $0) }.joined(separator: ", ")) dp." + (f.standard.ownSizes.isEmpty ? "" : " Files with their own sizes are not judged.")).font(.system(size: 11)).foregroundStyle(Color.soft)
                    if !f.strange.isEmpty { Text("Not as Mistara knows it: \(f.strange.joined(separator: ", ")). Some checks can miss things.").font(.system(size: 11)).foregroundStyle(Color.off) }
                    ForEach(off) { x in
                        Button { desk.focus = desk.focus?.id == x.id ? nil : x } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(x.text).font(.system(size: 13, weight: .bold)).foregroundStyle(Color.off).frame(width: 34, alignment: .trailing)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("\(x.name), \(x.kind)").font(.system(size: 12))
                                    Text(x.place).font(.system(size: 11)).foregroundStyle(Color.soft)
                                }
                                Spacer(minLength: 0)
                            }.padding(6).contentShape(Rectangle()).background(RoundedRectangle(cornerRadius: 8).fill(desk.focus?.id == x.id ? Color.white : .clear))
                        }.buttonStyle(.plain)
                    }
                    if !f.report.unfit.isEmpty {
                        Text("\(f.report.unfit.count) do not fit").font(.system(size: 13, weight: .semibold)).padding(.top, 8)
                        ForEach(f.report.unfit) { t in Text("\(t.name): \(t.why)\n\(t.place)").font(.system(size: 11)) }
                    }
                    if desk.touch {
                        Text(f.report.targets.isEmpty ? "All touch sizes are fine" : "\(f.report.targets.count) touch areas too small").font(.system(size: 13, weight: .semibold)).padding(.top, 8)
                        ForEach(f.report.targets) { t in Text(String(format: "%.0f × %.0f  ", t.box.w, t.box.h) + "\(t.name)\n\(t.place)").font(.system(size: 11)) }
                    }
                    if desk.talk {
                        Text(f.report.silent.isEmpty ? "TalkBack has a name for everything" : "TalkBack has no name for \(f.report.silent.count)").font(.system(size: 13, weight: .semibold)).padding(.top, 8)
                        ForEach(f.report.silent) { t in Text("\(t.name)\n\(t.place)").font(.system(size: 11)) }
                    }
                }
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

