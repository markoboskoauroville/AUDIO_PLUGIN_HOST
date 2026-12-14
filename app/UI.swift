// The window, laid out like Blue Cat's PatchWork (Marko, 5.12.2026: "copy the UI from BlueCat PatchWork, so it looks the
// same, only with the addition of processing power, or whatever addition needs to be there because it's automated").
// Left: the rack as PatchWork draws it (toolbar with power, knob, icon grid, preset display ◀ ▶ and I/O; the body (v10: black
// and warm, no longer PatchWork's blue)
// with IN and OUT meters on the sides and the slot rack in the middle: per slot power, number, editor; empty "+" slots;
// the status bar). Right: what automation adds (processing power and progress, A/B in numbers, loudness and true peak,
// the parameter table of the selected slot with who set each value, the live event log, the installed plugins).
// Everything is drawn here; no artwork is taken from PatchWork.
import SwiftUI

enum PW {   // the PatchWork-like layout, v14 in the audio palette Plates (Lessons kit; audio-design-language.md, ROLE MODEL)
    // Marko, 14.12.2026: "Anything audio is skipping my rule about orange and black background things." and, of LiquidSonics
    // Lustrous Plates Surround, "forget the blue this is a role model". v10-v12 were warm (orange on black), v13 Illusion blue.
    static let toolbar = LinearGradient(colors: [Plates.section, Warm.hex(0x1f2123)], startPoint: .top, endPoint: .bottom)
    static let button = Plates.raised
    static let buttonEdge = Plates.line
    static let cyan = Plates.accent            // the name stays (every call site): the accent, pink-red
    static let cyanDim = Plates.accentDim      // a bypassed slot's name, the flow caps
    static let second = Plates.second        // the second accent: selected slot, open editor, MANUAL values
    static let body = Plates.panelGradient
    static let rack = Plates.well
    static let rackEdge = Plates.line
    static let slot = Plates.panel
    static let slotHead = Plates.section
    static let empty = Warm.hex(0x18191c)
    static let display = Plates.well
    static let status = Plates.section
    static let text = Plates.text
    static let dim = Plates.muted
    static let panel = Plates.bg
    static let card = Plates.panel
    static let green = Plates.ok
    static let amber = Plates.amber
    static let red = Plates.bad
}

/// a card: a section shape on the page with a hairline border (LiquidSonics sections)
extension View {
    func sectionCard() -> some View {
        self.padding(8).background(RoundedRectangle(cornerRadius: 8).fill(PW.card))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(PW.rackEdge, lineWidth: 1))
    }
}

/// a filter field with its own focus ring in the accent
struct WarmField: View {
    let placeholder: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain).font(ui(11)).focused($focused)
            .padding(.horizontal, 7).frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 5).fill(Plates.well))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(focused ? PW.cyan : PW.rackEdge, lineWidth: focused ? 1.5 : 1))
    }
}

func mono(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w, design: .monospaced) }
func ui(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w) }

struct HostView: View {
    @ObservedObject var model: HostModel
    @State private var tab = 0          // 0 events, 1 plugins
    @State private var picking = false

    @State private var pane = 0         // narrow window: 0 the rack, 1 what automation adds

    /// v10 (Marko, 14.12.2026: "Please fix the narrow window"): wide = the rack and the automation side by side; below 1000
    /// points one of them at a time (RACK | AUTOMATION at the top, LESSONS always beside it). Nothing is cut off down to 520.
    static let wide: CGFloat = 1000

    var body: some View {
        GeometryReader { g in
            if g.size.width >= HostView.wide {
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 28)             // the window's own buttons sit here (no second title)
                        rackColumn
                    }
                    .frame(width: min(650, max(480, g.size.width * 0.5)))
                    automation(lessons: true)
                }
            } else {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 28)                     // the window's own buttons sit here
                    narrowHead
                    if pane == 0 { rackColumn } else { automation(lessons: false) }
                }
            }
        }
        .background(Plates.bg)
        .foregroundColor(PW.text)
        .tint(PW.cyan)
        .sheet(isPresented: $picking) { picker }
    }

    var rackColumn: some View {
        VStack(spacing: 0) {
            toolbar
            rackBody
            statusBar
        }
    }

    var narrowHead: some View {
        HStack(spacing: 8) {
            HStack(spacing: 0) {
                ForEach(Array(["RACK", "AUTOMATION"].enumerated()), id: \.offset) { i, t in
                    Button(action: { pane = i }) {
                        Text(t).font(mono(10, .bold)).tracking(1)
                            .foregroundColor(pane == i ? Plates.onAccent : PW.dim)
                            .padding(.horizontal, 10).frame(height: 22)
                            .background(pane == i ? PW.cyan : Color.clear)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).focusable(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(PW.rackEdge))
            Spacer(minLength: 4)
            lessonsButton
        }
        .padding(.horizontal, 10).frame(height: 32).background(Plates.section)
    }

    var lessonsButton: some View {
        Button(action: { Lessons.open() }) {
            HStack(spacing: 5) {
                Image(systemName: "book.closed").font(ui(10, .semibold))
                Text("LESSONS").font(mono(10, .bold))
            }
            .foregroundColor(PW.cyan).padding(.horizontal, 8).frame(height: 20)
            .background(PW.button).cornerRadius(4).overlay(RoundedRectangle(cornerRadius: 4).stroke(PW.buttonEdge))
            .fixedSize()
        }.buttonStyle(.plain).help("Lessons: one page at a time, concepts from the books, read aloud on request (⌘L)")
    }

    // ================= PatchWork: toolbar
    var toolbar: some View {
        HStack(spacing: 10) {
            Button(action: {}) {
                Image(systemName: "power").font(ui(16, .bold)).foregroundColor(model.online ? PW.cyan : PW.dim)
                    .frame(width: 34, height: 34).background(PW.button).cornerRadius(5)
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(PW.buttonEdge))
            }.buttonStyle(.plain).help(model.online ? "the Python host answers" : "the Python host is not answering")
            VStack(spacing: 1) {
                Text("Speed").font(ui(9)).foregroundColor(PW.dim)
                Knob(value: min(1, model.job.realtime / 50)).frame(width: 26, height: 26)
                Text(model.job.realtime > 0 ? String(format: "%.1f×", model.job.realtime) : "—").font(mono(9, .semibold)).foregroundColor(PW.cyan)   // the value under the knob in the accent (audio-design-language.md)
            }
            .help("processing power: how many times faster than realtime the last job ran")
            iconGrid
            presetDisplay
            Logo().frame(width: 46, height: 46)
        }
        .padding(.horizontal, 10).frame(height: 64).background(PW.toolbar)
    }

    var iconGrid: some View {
        let items: [(String, String, () -> Void)] = [
            ("list.bullet", "installed plugins", { tab = 1 }), ("gearshape", "open the sandbox folder (outputs)", { model.openSandbox() }),
            ("arrow.clockwise", "rescan the plugin folders", { model.rescan() }), ("plus.rectangle", "open a plugin into the chain", { picking = true }),
            ("square.and.arrow.down", "save the chain as a preset", { model.savePreset() }), ("folder", "open the presets folder", { model.openPresets() }),
            ("text.alignleft", "the live event log", { tab = 0 }), ("macwindow", "open the selected plugin's own window", {
                if let id = model.selected, let s = model.chain.first(where: { $0.id == id }) { model.editor(s) } }),
            ("slider.horizontal.3", "show the parameters of the first plugin", { if let s = model.chain.first { model.select(s) } }),
            ("xmark.square", "close every plugin", { model.chain.forEach { model.close($0) } }),
        ]
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 3), count: 5), spacing: 3) {
            ForEach(0..<items.count, id: \.self) { i in
                Button(action: items[i].2) {
                    Image(systemName: items[i].0).font(ui(10, .semibold)).foregroundColor(PW.cyan)
                        .frame(width: 22, height: 18).background(PW.button).cornerRadius(3)
                        .overlay(RoundedRectangle(cornerRadius: 3).stroke(PW.buttonEdge))
                }.buttonStyle(.plain).help(items[i].1)
            }
        }
        .frame(width: 125)
    }

    var presetDisplay: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Button("◀") { model.stepPreset(-1) }.buttonStyle(.plain).foregroundColor(PW.text)
                Spacer()
                Text(model.presetName).font(ui(13, .semibold))
                Spacer()
                Button("▶") { model.stepPreset(1) }.buttonStyle(.plain).foregroundColor(PW.text)
            }
            HStack {
                Text("I/O").font(ui(11, .bold)).foregroundColor(PW.cyan)
                Text(model.job.state.isEmpty ? "\(model.chain.count) open · file in → file out" : "\(model.job.state) · \(model.job.input)")
                    .font(ui(10)).foregroundColor(PW.dim).lineLimit(1)
                Spacer()
                Image(systemName: "waveform.circle").foregroundColor(PW.cyan).font(ui(12))
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5).frame(maxWidth: .infinity)
        .background(PW.display).cornerRadius(4).overlay(RoundedRectangle(cornerRadius: 4).stroke(PW.rackEdge))
    }

    // ================= PatchWork: the body (charcoal with a pink glow) with meters and the rack
    var rackBody: some View {
        HStack(alignment: .top, spacing: 0) {
            SideMeter(title: "IN", peak: model.job.inPeak, rms: model.job.inRms)
            Spacer(minLength: 0)
            rack.padding(.vertical, 16)
            Spacer(minLength: 0)
            SideMeter(title: "OUT", peak: model.job.peak, rms: model.job.rms)
        }
        .padding(.horizontal, 8).frame(maxHeight: .infinity).background(ZStack { PW.body; Plates.glow })
    }

    var rack: some View {
        let empties = max(0, 8 - model.chain.count)
        return VStack(spacing: 0) {
            HStack { Spacer(); Image(systemName: "line.3.horizontal").foregroundColor(PW.cyan).font(ui(11)) }
                .padding(.horizontal, 6).frame(height: 18)
            ScrollView {
                VStack(spacing: 0) {
                    flowCap("IN")
                    ForEach(Array(model.chain.enumerated()), id: \.element.id) { i, s in
                        slotView(i, s)
                        flowLine(active: !s.bypass)
                    }
                    ForEach(0..<empties, id: \.self) { _ in
                        Button(action: { picking = true }) {
                            Text("+").font(ui(16, .light)).foregroundColor(PW.dim)
                                .frame(maxWidth: .infinity).frame(height: 38).background(PW.empty)
                        }.buttonStyle(.plain)
                        Rectangle().fill(Color.black.opacity(0.35)).frame(height: 2)
                    }
                    flowCap("OUT")
                }
            }
        }
        .frame(width: 300)
        .background(PW.rack)
        .overlay(RoundedRectangle(cornerRadius: 3).stroke(PW.rackEdge, lineWidth: 3))
        .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
    }

    func flowCap(_ t: String) -> some View {
        HStack(spacing: 4) { Image(systemName: "arrow.down").font(ui(8, .bold)); Text(t).font(ui(8, .bold)) }
            .foregroundColor(PW.cyanDim).frame(height: 14)
    }

    func flowLine(active: Bool) -> some View {   // the signal flow between two slots
        ZStack {
            Rectangle().fill(Color.black.opacity(0.35)).frame(height: 10)
            Rectangle().fill(active ? PW.cyan : PW.dim).frame(width: 2, height: 10)
        }
    }

    func slotView(_ i: Int, _ s: Slot) -> some View {
        let sel = model.selected == s.id
        let manual = s.sources.values.filter { $0 == "manual" }.count
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: { model.toggleBypass(s) }) {
                    Image(systemName: "power").font(ui(10, .bold)).foregroundColor(s.bypass ? PW.dim : PW.cyan).frame(maxWidth: .infinity)
                }.buttonStyle(.plain).help(s.bypass ? "bypassed: click to activate" : "active: click to bypass")
                Divider().frame(height: 14)
                Text("\(i + 1)").font(ui(11, .semibold)).foregroundColor(PW.cyan).frame(maxWidth: .infinity)
                Divider().frame(height: 14)
                Button(action: { model.select(s) }) {
                    Image(systemName: "slider.horizontal.3").font(ui(10)).foregroundColor(sel ? PW.second : PW.cyan).frame(maxWidth: .infinity)
                }.buttonStyle(.plain).help("the parameter table: values and who set them")
                Divider().frame(height: 14)
                Button(action: { model.editor(s) }) {
                    Image(systemName: s.editorOpen ? "macwindow.badge.plus" : "macwindow").font(ui(11))
                        .foregroundColor(s.editorOpen ? PW.second : PW.cyan).frame(maxWidth: .infinity)
                }.buttonStyle(.plain).help(s.editorOpen ? "its window is open: click to close it (your changes come back as manual)"
                                                      : "open the plugin's own window with the values set by Python")
                Divider().frame(height: 14)
                Button(action: { model.close(s) }) {
                    Image(systemName: "xmark").font(ui(9, .bold)).foregroundColor(PW.dim).frame(maxWidth: .infinity)
                }.buttonStyle(.plain).help("close this plugin")
            }
            .frame(height: 20).background(PW.slotHead)
            Button(action: { model.select(s) }) {
                VStack(spacing: 1) {
                    Text(s.name).font(ui(13, .bold)).foregroundColor(s.bypass ? PW.cyanDim : PW.cyan).strikethrough(s.bypass)
                    Text("\(s.changed.count) set" + (manual > 0 ? " · \(manual) by hand" : "") + (s.latency > 0 ? " · \(String(format: "%.1f", Double(s.latency) / 48)) ms" : ""))
                        .font(ui(9)).foregroundColor(PW.dim)
                    if s.passthrough {
                        Text("PASSES THROUGH UNCHANGED").font(ui(8, .bold)).foregroundColor(Plates.onAccent)
                            .padding(.horizontal, 5).padding(.vertical, 1).background(PW.amber).cornerRadius(2)
                            .help("its settings change nothing: not activated, or activated after the host loaded it. Click to restart the host.")
                            .onTapGesture { model.restartHost() }
                    }
                }
                .frame(maxWidth: .infinity).frame(minHeight: 34)
            }.buttonStyle(.plain)
        }
        .background(sel ? PW.slot.opacity(0.6) : PW.slot)
        .overlay(Rectangle().stroke(sel ? PW.second.opacity(0.8) : Color.clear, lineWidth: 1))
    }

    var statusBar: some View {
        HStack {
            Text(model.status).font(ui(10)).foregroundColor(PW.dim).lineLimit(1)
            Spacer()
            Text("Audio Plugin Host (Mantra) v\(VERSION)").font(ui(10)).foregroundColor(PW.dim)
            Spacer()
            Text(String(format: "%.1f ms", model.totalLatencyMs)).font(ui(10)).foregroundColor(PW.text)
            Text(model.job.state == "running" ? String(format: "%.0f%%", model.job.pct) : "").font(ui(10)).foregroundColor(PW.amber)
                .frame(width: 40, height: 14).background(PW.display).cornerRadius(2)
        }
        .padding(.horizontal, 10).frame(height: 24).background(PW.status)
    }

    // ================= what automation adds
    func automation(lessons: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if lessons {                                  // v6: the Lessons window (kit lessons-window)
                HStack { Spacer(); lessonsButton }.frame(height: 20)
            }
            processing
            abPanel
            paramTable
            HStack {
                Picker("", selection: $tab) {
                    Text("EVENTS").tag(0)
                    Text("PLUGINS (\(model.plugins.count))").tag(1)
                }.pickerStyle(.segmented).frame(width: 240)
                Spacer()
                if tab == 1 { WarmField(placeholder: "filter", text: $model.filter).frame(width: 150) }
            }
            if tab == 0 { eventLog } else { pluginList }
        }
        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(PW.panel)
    }

    var processing: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("PROCESSING").font(mono(10, .bold)).foregroundColor(PW.dim)
                Text(model.job.input).font(mono(11, .semibold)).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(model.job.state.isEmpty ? "IDLE" : model.job.state.uppercased()).font(mono(10, .bold))
                    .foregroundColor(model.job.state == "running" ? PW.amber : model.job.state == "failed" ? PW.red : PW.green)
            }
            ProgressView(value: model.job.pct, total: 100).tint(PW.cyan)
            HStack(spacing: 14) {
                Text(String(format: "%.0f %%", model.job.pct))
                Text(String(format: "power %.1f× realtime", model.job.realtime))
                Text(model.job.chain.joined(separator: " → ")).lineLimit(1)
            }.font(mono(10)).foregroundColor(PW.dim)
        }
        .sectionCard()
    }

    var abPanel: some View {
        let b = model.job.before, a = model.job.after
        func f(_ v: Double?, _ u: String) -> String { v.map { String(format: "%.1f %@", $0, u) } ?? "—" }
        return VStack(alignment: .leading, spacing: 5) {
            Text("A / B  (input against output, measured, never played)").font(mono(10, .bold)).foregroundColor(PW.dim)
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("").font(mono(10))
                    Text("LOUDNESS").font(mono(10)).foregroundColor(PW.dim)
                    Text("TRUE PEAK").font(mono(10)).foregroundColor(PW.dim)
                    Text("LRA").font(mono(10)).foregroundColor(PW.dim)
                }
                VStack(alignment: .trailing, spacing: 3) {
                    Text("A in").font(mono(10, .bold)).foregroundColor(PW.dim)
                    Text(f(b.lufs, "LUFS")).font(mono(11)); Text(f(b.tp, "dBTP")).font(mono(11)); Text(f(b.lra, "LU")).font(mono(11))
                }
                VStack(alignment: .trailing, spacing: 3) {
                    Text("B out").font(mono(10, .bold)).foregroundColor(PW.cyan)
                    Text(f(a.lufs, "LUFS")).font(mono(11)).foregroundColor(PW.cyan)
                    Text(f(a.tp, "dBTP")).font(mono(11)).foregroundColor((a.tp ?? -99) > -1.0 ? PW.red : PW.cyan)
                    Text(f(a.lra, "LU")).font(mono(11)).foregroundColor(PW.cyan)
                }
                LoudnessBar(lufs: a.lufs, tp: a.tp).frame(width: 46, height: 62)
                LTASView(a: b.ltas, b: a.ltas).frame(maxWidth: .infinity).frame(height: 62)
            }
        }
        .sectionCard()
    }

    var paramTable: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("PARAMETERS").font(mono(10, .bold)).foregroundColor(PW.dim)
                Text(model.selected == nil ? "select a slot (its middle or ⚙︎ icon)" : model.paramsOf).font(mono(11, .semibold))
                    .lineLimit(1).truncationMode(.middle).layoutPriority(-1)
                Spacer(minLength: 4)
                Text("set by: API / MANUAL / default").font(mono(9)).foregroundColor(PW.dim).fixedSize()
            }
            if !model.params.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(model.params) { p in
                            HStack(spacing: 8) {
                                Text(p.name).font(mono(10)).frame(minWidth: 110, maxWidth: 220, alignment: .leading).lineLimit(1)
                                Text(p.value).font(mono(10, .semibold)).frame(width: 90, alignment: .trailing)
                                Text(p.units).font(mono(10)).foregroundColor(PW.dim).frame(width: 30, alignment: .leading)
                                Text(p.source.uppercased()).font(mono(9, .bold))
                                    .foregroundColor(p.source == "manual" ? PW.second : p.source == "api" ? PW.cyan : PW.dim)
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }.frame(height: 110)
            }
        }
        .sectionCard()
    }

    var eventLog: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(model.events) { e in
                    HStack(alignment: .top, spacing: 8) {
                        Text(e.time).font(mono(10)).foregroundColor(PW.dim).frame(width: 84, alignment: .leading)
                        Text(e.type).font(mono(10, .bold)).foregroundColor(colour(e.type)).frame(width: 104, alignment: .leading)
                        Text(e.text).font(mono(10)).textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    func colour(_ t: String) -> Color {
        if t.contains("failed") || t.contains("refused") { return PW.red }
        if t.hasPrefix("job") { return PW.amber }
        if t.hasPrefix("param") { return PW.cyan }
        if t.hasPrefix("editor") { return PW.second }
        if t.hasPrefix("plugin") || t.hasPrefix("preset") { return Plates.accentLight }
        return PW.dim
    }

    var pluginList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(model.plugins.filter { model.filter.isEmpty || $0.name.localizedCaseInsensitiveContains(model.filter) }) { p in
                    pluginRow(p).onTapGesture(count: 2) { model.open(p) }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    func pluginRow(_ p: PluginRow) -> some View {
        HStack(spacing: 8) {
            Text(p.format.uppercased()).font(mono(9)).foregroundColor(PW.dim).frame(width: 34, alignment: .leading)
            Text(p.name).font(ui(11))
            Text(p.vendor).font(mono(9)).foregroundColor(PW.dim)
            Spacer()
            Text(p.status.isEmpty ? "not probed" : p.status).font(mono(9, .bold))
                .foregroundColor(p.status == "ok" ? PW.green : p.status.isEmpty ? PW.dim : PW.amber)
            Button("probe") { model.probe(p) }.buttonStyle(.plain).font(mono(9)).foregroundColor(PW.cyan)
        }
        .padding(.vertical, 2).contentShape(Rectangle()).help(p.note.isEmpty ? p.path : p.note)
    }

    // the "+" of an empty slot: pick a plugin to open
    var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Open a plugin into the chain").font(ui(14, .semibold))
                Spacer()
                WarmField(placeholder: "filter", text: $model.filter).frame(width: 180)
                Button("Done") { picking = false }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(model.plugins.filter { $0.status != "crashed" && $0.status != "refused" && $0.format == "vst3"
                        && (model.filter.isEmpty || $0.name.localizedCaseInsensitiveContains(model.filter)) }) { p in
                        Button(action: { model.open(p); picking = false }) { pluginRow(p) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14).frame(width: 560, height: 480).background(PW.panel).foregroundColor(PW.text).tint(PW.cyan)
    }
}

// ---------- drawn parts
struct Knob: View {
    let value: Double          // 0..1
    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2
            ZStack {
                Circle().fill(PW.button).overlay(Circle().stroke(Color.black.opacity(0.7)))
                Circle().trim(from: 0, to: 0.75 * value).rotation(.degrees(135))
                    .stroke(PW.cyan, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).padding(2)
                Rectangle().fill(PW.text).frame(width: 2, height: r * 0.55)
                    .offset(y: -r * 0.3).rotationEffect(.degrees(-135 + 270 * value))
            }
        }
    }
}

struct Logo: View {        // our own mark: the six-pointed star around a waveform
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(Color.black.opacity(0.35))
            Star6().stroke(PW.cyan, lineWidth: 1.6).padding(7)
            Image(systemName: "waveform").font(ui(13, .bold)).foregroundColor(.white)
        }
    }
}

struct Star6: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for k in 0..<2 {
            let a0 = -Double.pi / 2 + Double(k) * .pi / 3      // up triangle, then the down one (60° turned)
            for j in 0..<3 {
                let a = a0 + Double(j) * 2 * .pi / 3
                let pt = CGPoint(x: c.x + R * CGFloat(cos(a)), y: c.y + R * CGFloat(sin(a)))
                if j == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
        }
        return p
    }
}

struct SideMeter: View {   // the vertical IN / OUT meters of the rack's sides
    let title: String
    let peak: Double
    let rms: Double
    var body: some View {
        VStack(spacing: 6) {
            Knob(value: 0.5).frame(width: 22, height: 22).help("level 0 dB (the host never changes gain here)")
            HStack(spacing: 3) { bar(peak); bar(rms) }
            Text(title).font(ui(9, .bold)).foregroundColor(PW.cyan)
            Text(peak > -119 ? String(format: "%.0f", peak) : "-∞").font(mono(9, .semibold)).foregroundColor(PW.cyan)
        }
        .padding(.vertical, 10).frame(width: 40)
    }
    func bar(_ db: Double) -> some View {
        GeometryReader { g in
            let f = max(0, min(1, (db + 60) / 60))
            ZStack(alignment: .bottom) {
                Rectangle().fill(Color.black.opacity(0.65))
                Rectangle().fill(LinearGradient(colors: [Plates.bar, Plates.accent, Plates.accent, Plates.amber, Plates.bad], startPoint: .bottom, endPoint: .top))
                    .mask(Rectangle().frame(height: g.size.height * f).frame(maxHeight: .infinity, alignment: .bottom))
                VStack(spacing: 0) { ForEach(0..<20, id: \.self) { _ in Spacer(); Rectangle().fill(Color.black.opacity(0.5)).frame(height: 1) } }
            }
        }
        .frame(width: 8).cornerRadius(1)
    }
}

struct LoudnessBar: View { // output loudness against -16 LUFS / -14 LUFS marks and the true peak
    let lufs: Double?
    let tp: Double?
    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let y = { (v: Double) -> CGFloat in h * CGFloat(1 - max(0, min(1, (v + 36) / 36))) }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.black.opacity(0.6))
                if let l = lufs { Rectangle().fill(PW.cyan).frame(width: g.size.width / 2 - 2, height: h - y(l)).offset(y: y(l)) }
                if let t = tp { Rectangle().fill(t > -1 ? PW.red : PW.amber).frame(width: g.size.width / 2 - 2, height: 3).offset(x: g.size.width / 2, y: y(t)) }
                Rectangle().fill(Color.white.opacity(0.6)).frame(height: 1).offset(y: y(-16))
                Text("-16").font(mono(7)).foregroundColor(PW.dim).offset(x: 1, y: y(-16) - 9)
            }
        }
        .cornerRadius(2).help("pink: integrated loudness of B; bar: true peak; line: -16 LUFS")
    }
}

struct LTASView: View {    // A grey, B pink: the spectrum shape (1/3 octave, normalised) before and after
    let a: [(Int, Double)]
    let b: [(Int, Double)]
    var body: some View {
        GeometryReader { g in
            let all = (a + b).map { $0.1 }
            let lo = (all.min() ?? -30) - 2, hi = (all.max() ?? 5) + 2
            let pt = { (i: Int, n: Int, v: Double) -> CGPoint in
                CGPoint(x: g.size.width * CGFloat(i) / CGFloat(max(1, n - 1)), y: g.size.height * CGFloat(1 - (v - lo) / max(1, hi - lo)))
            }
            ZStack {
                Rectangle().fill(Color.black.opacity(0.6))
                Path { p in for (i, v) in a.enumerated() { let q = pt(i, a.count, v.1); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } } }
                    .stroke(PW.dim, lineWidth: 1.2)
                Path { p in for (i, v) in b.enumerated() { let q = pt(i, b.count, v.1); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } } }
                    .stroke(PW.cyan, lineWidth: 1.6)
                if a.isEmpty && b.isEmpty { Text("LTAS A / B after a job").font(mono(9)).foregroundColor(PW.dim) }
            }
        }
        .cornerRadius(2)
    }
}
