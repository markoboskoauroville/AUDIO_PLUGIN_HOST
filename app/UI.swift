// The window: one title row, then what runs now (the job with its meters, the chain), the live event stream, and
// behind one switch the installed plugins. Simple first: the chain and the stream are the first screen.
import SwiftUI

enum Palette {
    static let bg = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let panel = Color(red: 0.11, green: 0.11, blue: 0.13)
    static let line = Color.white.opacity(0.08)
    static let text = Color.white.opacity(0.9)
    static let dim = Color.white.opacity(0.5)
    static let green = Color(red: 0.35, green: 0.85, blue: 0.5)
    static let amber = Color(red: 0.98, green: 0.72, blue: 0.25)
    static let red = Color(red: 0.95, green: 0.35, blue: 0.35)
    static let blue = Color(red: 0.4, green: 0.7, blue: 1.0)
}

func mono(_ s: CGFloat, _ w: Font.Weight = .regular) -> Font { .system(size: s, weight: w, design: .monospaced) }

struct HostView: View {
    @ObservedObject var model: HostModel
    @State private var showPlugins = false

    var body: some View {
        VStack(spacing: 0) {
            titleRow
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    jobPanel
                    chainPanel
                }
                .frame(width: 400)
                if showPlugins { pluginsPanel } else { eventsPanel }
            }
            .padding(12)
        }
        .background(Palette.bg)
        .foregroundColor(Palette.text)
    }

    var titleRow: some View {
        HStack(spacing: 10) {
            Circle().fill(model.online ? Palette.green : Palette.red).frame(width: 9, height: 9)
            Text("Audio Plugin Host").font(.system(size: 15, weight: .semibold))
            Text(model.status).font(mono(11)).foregroundColor(Palette.dim)
            Spacer()
            Picker("", selection: $showPlugins) {
                Text("EVENTS").tag(false)
                Text("PLUGINS (\(model.plugins.count))").tag(true)
            }
            .pickerStyle(.segmented).frame(width: 240)
            Text("v\(VERSION)").font(mono(11)).foregroundColor(Palette.dim)
        }
        .padding(.leading, 78).padding(.trailing, 14).frame(height: 38)
        .background(Palette.panel)
    }

    // ---- the running job and its meters
    var jobPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("PROCESSING").font(mono(11, .bold)).foregroundColor(Palette.dim)
                Spacer()
                Text(model.job.state.uppercased()).font(mono(11, .bold))
                    .foregroundColor(model.job.state == "running" ? Palette.amber : model.job.state == "failed" ? Palette.red : Palette.green)
            }
            if model.job.id.isEmpty {
                Text("Nothing processed yet. Python sends files here: aphost process IN.wav").font(mono(11)).foregroundColor(Palette.dim)
            } else {
                Text(model.job.input).font(mono(12, .semibold)).lineLimit(1)
                ProgressView(value: model.job.pct, total: 100).tint(Palette.blue)
                HStack {
                    Text(String(format: "%.0f %%", model.job.pct))
                    Spacer()
                    Text(String(format: "%.1f× realtime", model.job.realtime))
                }.font(mono(11)).foregroundColor(Palette.dim)
                Meter(label: "PEAK", db: model.job.peak)
                Meter(label: "RMS", db: model.job.rms)
                if !model.job.result.isEmpty { Text(model.job.result).font(mono(10)).foregroundColor(Palette.dim).lineLimit(3) }
            }
        }
        .padding(10).background(Palette.panel).cornerRadius(8)
    }

    // ---- the open chain
    var chainPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("CHAIN (\(model.chain.count) open)").font(mono(11, .bold)).foregroundColor(Palette.dim)
            if model.chain.isEmpty {
                Text("No plugin open. Python opens them: aphost load \"Pro-L 2\"").font(mono(11)).foregroundColor(Palette.dim)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(model.chain.enumerated()), id: \.element.id) { i, s in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text("\(i + 1)").font(mono(11, .bold)).foregroundColor(Palette.dim).frame(width: 16)
                                Text(s.name).font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(s.bypass ? Palette.dim : Palette.text).strikethrough(s.bypass)
                                Spacer()
                                Text("#\(s.id) · \(s.paramCount) p").font(mono(10)).foregroundColor(Palette.dim)
                                Button(s.bypass ? "BYPASSED" : "ACTIVE") { model.toggleBypass(s) }
                                    .buttonStyle(.plain).font(mono(10, .bold))
                                    .foregroundColor(s.bypass ? Palette.amber : Palette.green)
                                Button("✕") { model.close(s) }.buttonStyle(.plain).foregroundColor(Palette.dim)
                            }
                            if !s.changed.isEmpty {
                                Text(s.changed.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: " · "))
                                    .font(mono(10)).foregroundColor(Palette.blue).lineLimit(3).padding(.leading, 22)
                            }
                        }
                        .padding(8).background(Color.white.opacity(0.04)).cornerRadius(6)
                    }
                }
            }
        }
        .padding(10).frame(maxHeight: .infinity, alignment: .top).background(Palette.panel).cornerRadius(8)
    }

    // ---- the live stream
    var eventsPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("LIVE (every action of the host, newest first)").font(mono(11, .bold)).foregroundColor(Palette.dim)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(model.events) { e in
                        HStack(alignment: .top, spacing: 8) {
                            Text(e.time).font(mono(10)).foregroundColor(Palette.dim).frame(width: 86, alignment: .leading)
                            Text(e.type).font(mono(10, .bold)).foregroundColor(colour(e.type)).frame(width: 110, alignment: .leading)
                            Text(e.text).font(mono(11)).textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.panel).cornerRadius(8)
    }

    func colour(_ t: String) -> Color {
        if t.contains("failed") || t.contains("refused") { return Palette.red }
        if t.hasPrefix("job") { return Palette.amber }
        if t.hasPrefix("param") { return Palette.blue }
        if t.hasPrefix("plugin") || t.hasPrefix("preset") { return Palette.green }
        return Palette.dim
    }

    // ---- installed plugins
    var pluginsPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("INSTALLED (double-click opens into the chain)").font(mono(11, .bold)).foregroundColor(Palette.dim)
                Spacer()
                TextField("filter", text: $model.filter).textFieldStyle(.roundedBorder).frame(width: 180)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(model.plugins.filter { model.filter.isEmpty || $0.name.localizedCaseInsensitiveContains(model.filter) }) { p in
                        HStack(spacing: 8) {
                            Text(p.format.uppercased()).font(mono(10)).foregroundColor(Palette.dim).frame(width: 36, alignment: .leading)
                            Text(p.name).font(.system(size: 12))
                            Text(p.vendor).font(mono(10)).foregroundColor(Palette.dim)
                            Spacer()
                            Text(p.status.isEmpty ? "not probed" : p.status).font(mono(10, .bold))
                                .foregroundColor(p.status == "ok" ? Palette.green : p.status.isEmpty ? Palette.dim : Palette.amber)
                            Button("probe") { model.probe(p) }.buttonStyle(.plain).font(mono(10)).foregroundColor(Palette.blue)
                        }
                        .padding(.vertical, 3).contentShape(Rectangle())
                        .onTapGesture(count: 2) { model.open(p) }
                        .help(p.note.isEmpty ? p.path : p.note)
                    }
                }
            }
        }
        .padding(10).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Palette.panel).cornerRadius(8)
    }
}

struct Meter: View {
    let label: String
    let db: Double
    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(mono(10, .bold)).foregroundColor(Palette.dim).frame(width: 36, alignment: .leading)
            GeometryReader { g in
                let f = max(0, min(1, (db + 60) / 60))
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.white.opacity(0.06))
                    Rectangle().fill(db > -1 ? Palette.red : db > -6 ? Palette.amber : Palette.green).frame(width: g.size.width * f)
                }
            }
            .frame(height: 8).cornerRadius(2)
            Text(String(format: "%.1f dB", db)).font(mono(10)).foregroundColor(Palette.dim).frame(width: 60, alignment: .trailing)
        }
    }
}
