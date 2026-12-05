// HostModel: everything the window shows comes from the Python API (aphost). The event stream (server-sent events,
// GET /events) drives the window; the chain and plugin list are re-read when an event says they changed.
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

struct JobView {
    var id = ""
    var input = ""
    var chain: [String] = []
    var pct = 0.0
    var realtime = 0.0
    var peak = -120.0
    var rms = -120.0
    var state = ""
    var result = ""
}

final class HostModel: ObservableObject {
    @Published var online = false
    @Published var status = "connecting"
    @Published var events: [HostEvent] = []
    @Published var chain: [Slot] = []
    @Published var plugins: [PluginRow] = []
    @Published var job = JobView()
    @Published var filter = ""

    static let root = NSHomeDirectory() + "/Developer/AUDIO_PLUGIN_HOST"
    var base: String { Ports.url("aphost", fallback: 8968) }
    private var lastSeq = 0
    private var streaming = false
    private var startedServer = false

    // ---- start
    func start() {
        Task.detached { [weak self] in await self?.connectLoop() }
    }

    private func connectLoop() async {
        while true {
            if await health() {
                await MainActor.run { self.online = true }
                await refreshChain(); await refreshPlugins()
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

    func refreshChain() async {
        guard let d = await getJSON("/chain") as? [String: Any], let arr = d["result"] as? [[String: Any]] else { return }
        let slots = arr.map { s -> Slot in
            let ch = (s["changed"] as? [String: Any] ?? [:]).mapValues { "\($0)" }
            return Slot(id: s["id"] as? Int ?? 0, name: s["name"] as? String ?? "?", bypass: s["bypass"] as? Bool ?? false,
                        paramCount: s["param_count"] as? Int ?? 0, changed: ch)
        }
        await MainActor.run { self.chain = slots }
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

    private func handle(_ e: [String: Any]) async {
        let seq = e["seq"] as? Int ?? 0
        let type = e["type"] as? String ?? "?"
        lastSeq = max(lastSeq, seq)
        let text = HostModel.describe(type, e)
        await MainActor.run {
            switch type {
            case "job.started":
                self.job = JobView(id: e["job"] as? String ?? "", input: (e["input"] as? String ?? "").components(separatedBy: "/").last ?? "",
                                   chain: e["chain"] as? [String] ?? [], state: "running")
            case "job.progress":
                self.job.pct = e["pct"] as? Double ?? 0; self.job.realtime = e["realtime_x"] as? Double ?? 0
                self.job.peak = e["peak_dbfs"] as? Double ?? -120; self.job.rms = e["rms_dbfs"] as? Double ?? -120
            case "job.finished":
                self.job.state = "finished"; self.job.pct = 100; self.job.result = text
            case "job.failed":
                self.job.state = "failed"; self.job.result = text
            default: break
            }
            if type != "job.progress" {
                self.events.insert(HostEvent(id: seq, time: e["t"] as? String ?? "", type: type, text: text), at: 0)
                if self.events.count > 400 { self.events.removeLast(self.events.count - 400) }
            }
        }
        if type.hasPrefix("plugin.") || type.hasPrefix("param.") || type.hasPrefix("chain.") || type.hasPrefix("preset.") || type == "job.finished" || type == "job.failed" {
            await refreshChain()
        }
        if type == "probe.finished" || type == "scan.finished" { await refreshPlugins() }
    }

    static func describe(_ type: String, _ e: [String: Any]) -> String {
        func s(_ k: String) -> String {
            guard let v = e[k], !(v is NSNull) else { return "?" }
            if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
                let d = n.doubleValue
                return d == d.rounded() && abs(d) < 1e9 ? String(Int(d)) : String(format: "%.2f", d)
            }
            return "\(v)"
        }
        switch type {
        case "plugin.opened": return "opened \(s("name")) in slot \(s("id")) (\(s("param_count")) parameters, \(s("seconds")) s)"
        case "plugin.closed": return "closed \(s("name")) (slot \(s("id")))"
        case "plugin.refused": return "refused: \(s("path")) · \(s("error"))"
        case "plugin.bypass": return "\(s("name")) bypass \(s("on"))"
        case "param.changed": return "\(s("plugin")) · \(s("param")): \(s("old")) → \(s("value")) (\(s("text")))"
        case "param.refused": return "\(s("plugin")) refused \(s("errors"))"
        case "job.started": return "processing \((s("input") as NSString).lastPathComponent), \(s("seconds")) s through \((e["chain"] as? [String] ?? []).joined(separator: " → "))"
        case "job.finished": return "done \((s("output") as NSString).lastPathComponent): \(s("seconds")) s in \(s("elapsed_s")) s (\(s("realtime_x"))× realtime)" + (e["lufs"] is NSNumber ? ", \(s("lufs")) LUFS, TP \(s("true_peak_dbtp")) dBTP" : "")
        case "job.guard": return "peak guard lowered the file \(s("gain_db")) dB (no clipping)"
        case "job.failed": return "failed: \(s("error"))"
        case "analyse.finished": return "analysed \((s("path") as NSString).lastPathComponent): \(s("lufs")) LUFS, TP \(s("true_peak_dbtp")) dBTP, LRA \(s("lra"))"
        case "preset.saved": return "preset saved: \(s("name")) (\(s("plugins")) plugins)"
        case "preset.loaded": return "preset opened: \(s("name"))"
        case "probe.finished": return "probe \(s("name").isEmpty ? (s("path") as NSString).lastPathComponent : s("name")): \(s("status")) \(s("note"))"
        case "server.started": return "server started on port \(s("port")), pedalboard \(s("pedalboard"))"
        case "scan.finished": return "found \(s("count")) installed plugins"
        default: return type
        }
    }

    // ---- what the buttons ask (Python does it)
    func open(_ p: PluginRow) { post("/load", ["path": p.path]) }
    func close(_ s: Slot) { post("/close", ["id": s.id]) }
    func toggleBypass(_ s: Slot) { post("/bypass", ["id": s.id, "on": !s.bypass]) }
    func probe(_ p: PluginRow) { post("/probe", ["path": p.path]) }

    // ---- the picture for --shot
    func demo() {
        online = true
        status = "aphost v1 · pedalboard 0.9.26 · 127.0.0.1:8968"
        chain = [Slot(id: 1, name: "RX 11 Voice De-noise", bypass: false, paramCount: 14, changed: ["reduction": "8.0"]),
                 Slot(id: 2, name: "Gullfoss Master", bypass: false, paramCount: 10, changed: ["recover": "25.0", "tame": "35.0"]),
                 Slot(id: 3, name: "Pro-L 2", bypass: false, paramCount: 37, changed: ["true_peak_limiting": "True"])]
        job = JobView(id: "a1b2", input: "catbone_ep1.wav", chain: chain.map { $0.name }, pct: 62, realtime: 13.8,
                      peak: -3.1, rms: -19.4, state: "running")
        events = [HostEvent(id: 3, time: "11:52:04.120", type: "param.changed", text: "Gullfoss Master · tame: 0.0 → 35.0 (35.0)"),
                  HostEvent(id: 2, time: "11:52:03.910", type: "plugin.opened", text: "opened Gullfoss Master in slot 2 (10 parameters, 0.46 s)"),
                  HostEvent(id: 1, time: "11:52:01.002", type: "server.started", text: "server started on port 8968, pedalboard 0.9.26")]
        plugins = [PluginRow(name: "FabFilter Pro-L 2", format: "vst3", path: "/x", vendor: "FabFilter", status: "ok", note: ""),
                   PluginRow(name: "Gullfoss Master", format: "vst3", path: "/y", vendor: "Soundtheory", status: "ok", note: "")]
    }
}
