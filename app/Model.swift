// HostModel: everything the window shows comes from the Python API (aphost). The event stream (server-sent events,
// GET /events) drives the window; the chain, a slot's parameters, the presets and the plugin list are re-read when an
// event says they changed. The buttons only ask the API; Python does the work.
import AppKit
import Foundation
import SwiftUI

struct HostEvent: Identifiable {
    let id: Int
    let time: String
    let type: String
    let text: String
}

struct Slot: Identifiable {
    let id: Int
    let name: String
    let bypass: Bool
    let paramCount: Int
    let changed: [String: String]
    let sources: [String: String]
    let editorOpen: Bool
    let latency: Int
    var passthrough: Bool = false        // settings changed, sound unchanged: not activated / activated after load
}

struct ParamRow: Identifiable {
    var id: String { name }
    let name: String
    let value: String
    let units: String
    let source: String
}

struct PluginRow: Identifiable {
    var id: String { path }
    let name: String
    let format: String
    let path: String
    let vendor: String
    let status: String
    let note: String
}

struct Measure {
    var lufs: Double? = nil
    var tp: Double? = nil
    var lra: Double? = nil
    var ltas: [(Int, Double)] = []
}

struct JobView {
    var id = ""
    var input = ""
    var chain: [String] = []
    var pct = 0.0
    var realtime = 0.0
    var peak = -120.0
    var rms = -120.0
    var inPeak = -120.0
    var inRms = -120.0
    var state = ""
    var result = ""
    var before = Measure()
    var after = Measure()
}

final class HostModel: ObservableObject {
    @Published var online = false
    @Published var status = "connecting"
    @Published var events: [HostEvent] = []
    @Published var chain: [Slot] = []
    @Published var plugins: [PluginRow] = []
    @Published var job = JobView()
    @Published var filter = ""
    @Published var presets: [String] = []
    @Published var presetName = "Default"
    @Published var selected: Int? = nil          // the slot whose parameter table is shown
    @Published var params: [ParamRow] = []
    @Published var paramsOf = ""

    static let root = NSHomeDirectory() + "/Developer/AUDIO_PLUGIN_HOST"
    private var cachedBase: String? = nil
    var base: String {
        if let b = cachedBase { return b }
        let b = Ports.url("aphost", fallback: 8968); cachedBase = b; return b
    }
    private var lastSeq = 0
    private var startedServer = false

    // ---- start
    func start() {
        Task.detached { [weak self] in await self?.connectLoop() }
    }

    private func connectLoop() async {
        while true {
            cachedBase = nil
            if await health() {
                await MainActor.run { self.online = true }
                await refreshChain(); await refreshPlugins(); await refreshPresets()
                await stream()                      // returns when the connection drops
                await MainActor.run { self.online = false; self.status = "connection lost, reconnecting" }
            } else {
                await MainActor.run { self.online = false }
                if !startedServer { startServer() }
            }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
        }
    }

    /// the Python server, detached, when it does not answer (the same as `aphost up`)
    private func startServer() {
        startedServer = true
        let py = HostModel.root + "/.venv/bin/python"
        let srv = HostModel.root + "/host/aphost_server.py"
        guard FileManager.default.isExecutableFile(atPath: py) else {
            DispatchQueue.main.async { self.status = "Python host not installed: run ~/Developer/AUDIO_PLUGIN_HOST/install.sh" }
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "mkdir -p '\(HostModel.root)/state'; nohup '\(py)' -u '\(srv)' >> '\(HostModel.root)/state/server.log' 2>&1 &"]
        p.currentDirectoryURL = URL(fileURLWithPath: HostModel.root)
        try? p.run()
        DispatchQueue.main.async { self.status = "starting the Python host" }
    }

    // ---- HTTP
    private func getJSON(_ path: String, timeout: Double = 5) async -> Any? {
        guard let u = URL(string: base + path) else { return nil }
        var r = URLRequest(url: u); r.timeoutInterval = timeout
        guard let (d, _) = try? await URLSession.shared.data(for: r) else { return nil }
        return try? JSONSerialization.jsonObject(with: d)
    }

    func post(_ path: String, _ body: [String: Any]) {
        guard let u = URL(string: base + path) else { return }
        var r = URLRequest(url: u); r.httpMethod = "POST"; r.timeoutInterval = 120
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        URLSession.shared.dataTask(with: r).resume()
    }

    private func health() async -> Bool {
        guard let d = await getJSON("/health", timeout: 1.5) as? [String: Any], d["ok"] as? Bool == true else { return false }
        let v = d["version"] as? Int ?? 0, pb = d["pedalboard"] as? String ?? "?", port = d["port"] as? Int ?? 0
        await MainActor.run { self.status = "aphost v\(v) · pedalboard \(pb) · 127.0.0.1:\(port)" }
        return true
    }

    static func str(_ v: Any?) -> String {
        guard let v = v, !(v is NSNull) else { return "" }
        if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            let d = n.doubleValue
            return d == d.rounded() && abs(d) < 1e9 ? String(Int(d)) : String(format: "%.2f", d)
        }
        return "\(v)"
    }

    func refreshChain() async {
        guard let d = await getJSON("/chain") as? [String: Any], let arr = d["result"] as? [[String: Any]] else { return }
        let slots = arr.map { s -> Slot in
            Slot(id: s["id"] as? Int ?? 0, name: s["name"] as? String ?? "?", bypass: s["bypass"] as? Bool ?? false,
                 paramCount: s["param_count"] as? Int ?? 0,
                 changed: (s["changed"] as? [String: Any] ?? [:]).mapValues { HostModel.str($0) },
                 sources: s["sources"] as? [String: String] ?? [:], editorOpen: s["editor_open"] as? Bool ?? false,
                 latency: s["latency_samples"] as? Int ?? 0, passthrough: s["passthrough"] as? Bool ?? false)
        }
        await MainActor.run { self.chain = slots }
        if let sel = await MainActor.run(body: { self.selected }) {
            if slots.contains(where: { $0.id == sel }) { await refreshParams(sel) }
            else { await MainActor.run { self.selected = nil; self.params = [] } }
        }
    }

    func refreshParams(_ sid: Int) async {
        guard let d = await getJSON("/params?id=\(sid)") as? [String: Any], let r = d["result"] as? [String: Any],
              let arr = r["params"] as? [[String: Any]] else { return }
        let rows = arr.map { p in
            ParamRow(name: p["name"] as? String ?? "", value: (p["text"] as? String) ?? HostModel.str(p["value"]),
                     units: p["units"] as? String ?? "", source: p["source"] as? String ?? "")
        }
        // the ones set by the API or by hand first, then the rest
        let order = ["manual": 0, "api": 1, "preset": 2, "default": 3]
        let sorted = rows.enumerated().sorted { (a, b) in
            let oa = order[a.element.source] ?? 4, ob = order[b.element.source] ?? 4
            return oa != ob ? oa < ob : a.offset < b.offset
        }.map { $0.element }
        await MainActor.run { self.params = sorted; self.paramsOf = r["name"] as? String ?? "" }
    }

    func refreshPlugins() async {
        guard let d = await getJSON("/plugins", timeout: 20) as? [String: Any], let arr = d["result"] as? [[String: Any]] else { return }
        let rows = arr.map { p -> PluginRow in
            let pr = p["probe"] as? [String: Any] ?? [:]
            return PluginRow(name: p["name"] as? String ?? "?", format: p["format"] as? String ?? "",
                             path: p["path"] as? String ?? "", vendor: p["vendor"] as? String ?? "",
                             status: pr["status"] as? String ?? "", note: (pr["note"] as? String) ?? (pr["error"] as? String) ?? "")
        }
        await MainActor.run { self.plugins = rows }
    }

    func refreshPresets() async {
        guard let d = await getJSON("/presets") as? [String: Any], let arr = d["result"] as? [[String: Any]] else { return }
        let names = arr.compactMap { $0["name"] as? String }
        await MainActor.run { self.presets = names }
    }

    // ---- the event stream
    private func stream() async {
        guard let u = URL(string: base + "/events?since=\(lastSeq)") else { return }
        var r = URLRequest(url: u); r.timeoutInterval = 3600
        guard let (bytes, _) = try? await URLSession.shared.bytes(for: r) else { return }
        do {
            for try await line in bytes.lines {
                guard line.hasPrefix("data: "),
                      let d = line.dropFirst(6).data(using: .utf8),
                      let e = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
                await handle(e)
            }
        } catch {}
    }

    static func measure(_ any: Any?) -> Measure {
        guard let m = any as? [String: Any] else { return Measure() }
        var out = Measure(lufs: (m["lufs"] as? NSNumber)?.doubleValue, tp: (m["true_peak_dbtp"] as? NSNumber)?.doubleValue,
                          lra: (m["lra"] as? NSNumber)?.doubleValue)
        if let l = m["ltas"] as? [String: Any] {
            out.ltas = l.compactMap { k, v in (Int(k).map { ($0, (v as? NSNumber)?.doubleValue ?? 0) }) }.sorted { $0.0 < $1.0 }
        }
        return out
    }

    private func handle(_ e: [String: Any]) async {
        let seq = e["seq"] as? Int ?? 0
        let type = e["type"] as? String ?? "?"
        lastSeq = max(lastSeq, seq)
        let text = HostModel.describe(type, e)
        func dbl(_ k: String) -> Double { (e[k] as? NSNumber)?.doubleValue ?? -120 }
        await MainActor.run {
            switch type {
            case "job.started":
                self.job = JobView(id: e["job"] as? String ?? "", input: (e["input"] as? String ?? "").components(separatedBy: "/").last ?? "",
                                   chain: e["chain"] as? [String] ?? [], state: "running")
            case "job.progress":
                self.job.pct = (e["pct"] as? NSNumber)?.doubleValue ?? 0; self.job.realtime = (e["realtime_x"] as? NSNumber)?.doubleValue ?? 0
                self.job.peak = dbl("peak_dbfs"); self.job.rms = dbl("rms_dbfs")
                self.job.inPeak = dbl("in_peak_dbfs"); self.job.inRms = dbl("in_rms_dbfs")
            case "job.finished":
                self.job.state = "finished"; self.job.pct = 100; self.job.result = text
                self.job.realtime = (e["realtime_x"] as? NSNumber)?.doubleValue ?? self.job.realtime
                self.job.before = HostModel.measure(e["before"])
                var a = HostModel.measure(e["after"])
                if a.lufs == nil { a.lufs = (e["lufs"] as? NSNumber)?.doubleValue; a.tp = (e["true_peak_dbtp"] as? NSNumber)?.doubleValue }
                self.job.after = a
            case "job.failed":
                self.job.state = "failed"; self.job.result = text
            case "preset.loaded", "preset.saved":
                self.presetName = e["name"] as? String ?? self.presetName
            default: break
            }
            if type != "job.progress" {
                self.events.insert(HostEvent(id: seq, time: e["t"] as? String ?? "", type: type, text: text), at: 0)
                if self.events.count > 400 { self.events.removeLast(self.events.count - 400) }
            }
        }
        if type.hasPrefix("plugin.") || type.hasPrefix("param.") || type.hasPrefix("chain.") || type.hasPrefix("preset.")
            || type.hasPrefix("editor.") || type == "job.finished" || type == "job.failed" {
            await refreshChain()
        }
        if type.hasPrefix("preset.") { await refreshPresets() }
        if type == "probe.finished" || type == "scan.finished" { await refreshPlugins() }
    }

    static func describe(_ type: String, _ e: [String: Any]) -> String {
        func s(_ k: String) -> String { let v = str(e[k]); return v.isEmpty ? "?" : v }
        switch type {
        case "plugin.opened": return "opened \(s("name")) in slot \(s("id")) (\(s("param_count")) parameters, \(s("seconds")) s)"
        case "plugin.closed": return "closed \(s("name")) (slot \(s("id")))"
        case "plugin.refused": return "refused: \(s("error"))"
        case "plugin.bypass": return "\(s("name")) bypass \(s("on"))"
        case "param.changed":
            let by = (e["source"] as? String) == "manual" ? " by hand" : ""
            return "\(s("plugin")) · \(s("param")): \(s("old")) → \(s("value")) (\(s("text")))\(by)"
        case "param.refused": return "\(s("plugin")) refused \(s("errors"))"
        case "plugin.passthrough": return "\(s("name")) passes through unchanged: not activated, or activated after the host loaded it (aphost restart)"
        case "editor.opened": return "window of \(s("name")) opened (slot \(s("id")))"
        case "editor.closed": return "window of \(s("name")) closed: \(s("changed")) changed by hand"
        case "job.started": return "processing \((s("input") as NSString).lastPathComponent), \(s("seconds")) s through \((e["chain"] as? [String] ?? []).joined(separator: " → "))"
        case "job.finished": return "done \((s("output") as NSString).lastPathComponent): \(s("seconds")) s in \(s("elapsed_s")) s (\(s("realtime_x"))× realtime)" + (e["lufs"] is NSNumber ? ", \(s("lufs")) LUFS, TP \(s("true_peak_dbtp")) dBTP" : "")
        case "job.guard": return "peak guard lowered the file \(s("gain_db")) dB (no clipping)"
        case "job.failed": return "failed: \(s("error"))"
        case "analyse.finished": return "analysed \((s("path") as NSString).lastPathComponent): \(s("lufs")) LUFS, TP \(s("true_peak_dbtp")) dBTP, LRA \(s("lra"))"
        case "preset.saved": return "preset saved: \(s("name")) (\(s("plugins")) plugins)"
        case "preset.loaded": return "preset opened: \(s("name"))"
        case "probe.finished": return "probe \(str(e["name"]).isEmpty ? (s("path") as NSString).lastPathComponent : s("name")): \(s("status"))"
        case "server.started": return "server started on port \(s("port")), pedalboard \(s("pedalboard"))"
        case "scan.finished": return "found \(s("count")) installed plugins"
        default: return type
        }
    }

    // ---- what the buttons ask (Python does it)
    func open(_ p: PluginRow) { post("/load", ["path": p.path]) }
    func close(_ s: Slot) { post("/close", ["id": s.id]) }
    func toggleBypass(_ s: Slot) { post("/bypass", ["id": s.id, "on": !s.bypass]) }
    func editor(_ s: Slot) { post(s.editorOpen ? "/editor/close" : "/editor", ["id": s.id]) }
    func probe(_ p: PluginRow) { post("/probe", ["path": p.path]) }
    /// a fresh host process with the same chain (a plugin activated after the host loaded it needs one)
    func restartHost() {
        Task.detached {
            let py = HostModel.root + "/.venv/bin/python"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: py)
            p.arguments = ["-I", "-c", "import sys; sys.path.insert(0, '\(HostModel.root)/host'); from aphost_client import Host; Host().restart()"]
            try? p.run(); p.waitUntilExit()
        }
    }
    func select(_ s: Slot) {
        selected = (selected == s.id) ? nil : s.id
        if let id = selected { Task { await refreshParams(id) } } else { params = [] }
    }
    func rescan() { Task { _ = await getJSON("/plugins?rescan=1", timeout: 30); await refreshPlugins() } }
    func savePreset() {
        let f = DateFormatter(); f.dateFormat = "dd.MM. HH.mm"
        post("/presets/save", ["name": "chain \(f.string(from: Date()))"])
    }
    func stepPreset(_ d: Int) {
        guard !presets.isEmpty else { return }
        let i = presets.firstIndex(of: presetName) ?? (d > 0 ? -1 : presets.count)
        let n = presets[(i + d + presets.count) % presets.count]
        post("/presets/load", ["name": n])
    }
    func openSandbox() { NSWorkspace.shared.open(URL(fileURLWithPath: HostModel.root + "/sandbox")) }
    func openPresets() { NSWorkspace.shared.open(URL(fileURLWithPath: HostModel.root + "/presets")) }
    var totalLatencyMs: Double { Double(chain.filter { !$0.bypass }.reduce(0) { $0 + $1.latency }) / 48.0 }

    // ---- the picture for --shot
    func demo() {
        online = true
        status = "aphost v2 · pedalboard 0.9.26 · 127.0.0.1:8968"
        presetName = "Svemir voice"
        presets = ["Svemir voice"]
        chain = [Slot(id: 1, name: "RX 11 Voice De-noise", bypass: false, paramCount: 14, changed: ["reduction": "8"], sources: ["reduction": "api"], editorOpen: false, latency: 1024),
                 Slot(id: 2, name: "Gullfoss Master", bypass: false, paramCount: 10, changed: ["recover": "20", "tame": "20", "brighten": "-20"], sources: ["recover": "api", "tame": "manual"], editorOpen: true, latency: 0),
                 Slot(id: 3, name: "ALFA EQ", bypass: false, paramCount: 427, changed: ["out_trim_db": "-6"], sources: ["out_trim_db": "api"], editorOpen: false, latency: 0, passthrough: true),
                 Slot(id: 4, name: "Pro-L 2", bypass: false, paramCount: 37, changed: ["true_peak_limiting": "True"], sources: ["true_peak_limiting": "api", "gain": "api"], editorOpen: false, latency: 3330)]
        selected = 2
        paramsOf = "Gullfoss Master"
        params = [ParamRow(name: "tame", value: "20.0", units: "%", source: "manual"),
                  ParamRow(name: "recover", value: "20.0", units: "%", source: "api"),
                  ParamRow(name: "brighten", value: "-20.0", units: "%", source: "api"),
                  ParamRow(name: "bias", value: "0.0", units: "%", source: "default"),
                  ParamRow(name: "boost_db", value: "0.0", units: "dB", source: "default")]
        let bands = [40, 63, 100, 160, 250, 400, 630, 1000, 1600, 2500, 4000, 6300, 10000, 16000]
        job = JobView(id: "a1b2", input: "catbone_ep1.wav", chain: chain.filter { !$0.bypass }.map { $0.name }, pct: 62, realtime: 13.8,
                      peak: -3.1, rms: -19.4, inPeak: -6.2, inRms: -23.0, state: "running", result: "",
                      before: Measure(lufs: -23.4, tp: -4.1, lra: 6.2, ltas: bands.enumerated().map { ($0.element, -Double($0.offset) * 1.6 + 4) }),
                      after: Measure(lufs: -19.0, tp: -1.0, lra: 4.1, ltas: bands.enumerated().map { ($0.element, -Double($0.offset) * 1.3 + 3) }))
        events = [HostEvent(id: 5, time: "11:52:06.410", type: "editor.opened", text: "window of Gullfoss Master opened (slot 2)"),
                  HostEvent(id: 4, time: "11:52:05.002", type: "job.started", text: "processing catbone_ep1.wav, 1520 s through RX 11 Voice De-noise → Gullfoss Master → Pro-L 2"),
                  HostEvent(id: 3, time: "11:52:04.120", type: "param.changed", text: "Gullfoss Master · tame: 0 → 20 (20.0)"),
                  HostEvent(id: 2, time: "11:52:03.910", type: "plugin.opened", text: "opened Gullfoss Master in slot 2 (10 parameters, 0.46 s)"),
                  HostEvent(id: 1, time: "11:52:01.002", type: "server.started", text: "server started on port 8968, pedalboard 0.9.26")]
        plugins = [PluginRow(name: "FabFilter Pro-L 2", format: "vst3", path: "/x", vendor: "FabFilter", status: "ok", note: ""),
                   PluginRow(name: "Gullfoss Master", format: "vst3", path: "/y", vendor: "Soundtheory", status: "ok", note: "")]
    }
}
