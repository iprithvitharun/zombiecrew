import AgentKit
import AppKit
import Darwin
import QuartzCore

// Six terminals streaming at once, the Pinned board's worst case, in one engine at a time.
//
// Measured, all in this process (Ghostty's parse and render threads included):
// - main-thread delay: a probe thread asks the main queue for a turn every 10 ms; how long it waits is
//   how long a keypress would wait before the app could even see it.
// - frame gaps: a display link on the window; callbacks later than 1.5 frames are dropped frames for
//   anything the main thread animates (SwiftUI chrome, the grid).
// - CPU and memory footprint.
// - flood only: seconds until every terminal has parsed all of its 20 MB.

struct Options {
    var engine = TerminalEngine.ghostty
    var workload = "agents"
    var tiles = 6
    var seconds = 20.0
    var out: String?

    init() {
        var args = CommandLine.arguments.dropFirst().makeIterator()
        while let arg = args.next() {
            switch arg {
            case "--engine": engine = TerminalEngine(rawValue: args.next() ?? "") ?? .ghostty
            case "--workload": workload = args.next() ?? workload
            case "--tiles": tiles = Int(args.next() ?? "") ?? tiles
            case "--seconds": seconds = Double(args.next() ?? "") ?? seconds
            case "--out": out = args.next()
            default: break
            }
        }
    }
}

nonisolated(unsafe) var probing = false

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

func cpuSeconds() -> Double {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    func secs(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
    return secs(usage.ru_utime) + secs(usage.ru_stime)
}

func footprintMB() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
}

/// CPU time the main thread has used, in seconds.
func mainThreadSeconds(_ port: mach_port_t) -> Double {
    var info = thread_basic_info()
    var count = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            thread_info(port, thread_flavor_t(THREAD_BASIC_INFO), $0, &count)
        }
    }
    guard result == KERN_SUCCESS else { return 0 }
    func secs(_ t: time_value_t) -> Double { Double(t.seconds) + Double(t.microseconds) / 1e6 }
    return secs(info.user_time) + secs(info.system_time)
}

func percentile(_ values: [Double], _ p: Double) -> Double {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * p))]
}

final class Bench: NSObject {
    let options = Options()
    let window: NSWindow
    var terminals: [AgentTerminal] = []
    var delays: [Double] = []
    var frames: [Double] = []
    var exited = 0
    var started = 0.0
    var cpuAtStart = 0.0
    var link: CADisplayLink?
    var peakFootprint = 0.0
    let mainPort = pthread_mach_thread_np(pthread_self())
    var mainAtStart = 0.0

    override init() {
        window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 1280, height: 800), styleMask: [.titled, .closable],
            backing: .buffered, defer: false)
        super.init()
        window.title = "Terminal bench · \(options.engine.rawValue) · \(options.workload)"
        window.level = .floating
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
        window.contentView = content
        let columns = min(3, options.tiles)
        let rows = Int((Double(options.tiles) / Double(columns)).rounded(.up))
        let gap = 8.0
        let width = (1280 - gap * Double(columns + 1)) / Double(columns)
        let height = (800 - gap * Double(rows + 1)) / Double(rows)
        for index in 0..<options.tiles {
            let terminal = AgentTerminal(engine: options.engine)
            terminal.onOutput = {}
            terminal.onExit = { [weak self] _ in self?.exited += 1 }
            let column = index % columns, row = index / columns
            terminal.view.frame = NSRect(
                x: gap + Double(column) * (width + gap), y: gap + Double(row) * (height + gap), width: width,
                height: height)
            content.addSubview(terminal.view)
            terminals.append(terminal)
        }
    }

    func run() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeFirstResponder(terminals.first?.view)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.startWorkload() }
    }

    func startWorkload() {
        let script = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../sim.py")
            .standardized.path
        for (index, terminal) in terminals.enumerated() {
            terminal.start(
                LaunchPlan(
                    executable: "/usr/bin/python3", arguments: ["-I", script, options.workload, String(index + 1)],
                    environment: ["TERM=xterm-256color", "COLORTERM=truecolor", "LANG=en_US.UTF-8"],
                    directory: NSTemporaryDirectory()))
        }
        // Agents: let the processes start before measuring. Flood: measure from the first byte.
        let warmup = options.workload == "flood" ? 0.0 : 2.0
        DispatchQueue.main.asyncAfter(deadline: .now() + warmup) { self.measure() }
    }

    func measure() {
        started = now()
        cpuAtStart = cpuSeconds()
        mainAtStart = mainThreadSeconds(mainPort)
        let link = window.contentView!.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
        probing = true
        Thread.detachNewThread {
            while probing {
                let asked = now()
                DispatchQueue.main.async { MainActor.assumeIsolated { bench.delays.append(now() - asked) } }
                usleep(10_000)
            }
        }
        if options.workload == "flood" {
            Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
                MainActor.assumeIsolated {
                    bench.peakFootprint = max(bench.peakFootprint, footprintMB())
                    let drained = bench.terminals.allSatisfy { $0.pendingOutputBytes == 0 }
                    if (bench.exited == bench.terminals.count && drained) || now() - bench.started > 120_000 {
                        timer.invalidate()
                        bench.finish()
                    }
                }
            }
        } else {
            Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                MainActor.assumeIsolated { bench.peakFootprint = max(bench.peakFootprint, footprintMB()) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + options.seconds) { self.finish() }
        }
    }

    @objc func tick() { frames.append(now()) }

    func finish() {
        let wall = (now() - started) / 1000
        let cpu = cpuSeconds() - cpuAtStart
        let mainCPU = mainThreadSeconds(mainPort) - mainAtStart
        probing = false
        link?.invalidate()
        let intervals = zip(frames.dropFirst(), frames).map { $0 - $1 }
        let nominal = percentile(intervals, 0.5)
        let late = intervals.filter { $0 > nominal * 1.5 }
        let result: [String: Any] = [
            "engine": options.engine.rawValue, "workload": options.workload, "tiles": options.tiles,
            "seconds": (wall * 10).rounded() / 10,
            "main_delay_ms_p50": percentile(delays, 0.5), "main_delay_ms_p95": percentile(delays, 0.95),
            "main_delay_ms_p99": percentile(delays, 0.99), "main_delay_ms_max": delays.max() ?? 0,
            "frames": intervals.count, "frame_ms_nominal": nominal,
            "frames_late_pct": intervals.isEmpty ? 0 : Double(late.count) * 100 / Double(intervals.count),
            "frame_ms_worst": intervals.max() ?? 0,
            "cpu_pct_of_one_core": cpu / wall * 100, "main_thread_busy_pct": mainCPU / wall * 100, "footprint_mb_peak": peakFootprint,
            "footprint_mb_end": footprintMB(),
        ]
        let data = try! JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
        if let out = options.out { try? data.write(to: URL(filePath: out)) }
        terminals.forEach { $0.stop() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exit(0) }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let activity = ProcessInfo.processInfo.beginActivity(
    options: [.userInitiated, .latencyCritical], reason: "Terminal benchmark")
let bench = Bench()
bench.run()
app.run()
