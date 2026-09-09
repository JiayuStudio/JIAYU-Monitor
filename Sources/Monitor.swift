import Cocoa
import SwiftUI
import IOKit

// Mach / IOKit readers adapted from inequitas/performancemonitor (MIT).
enum Metric: String, CaseIterable, Identifiable {
    case cpu, gpu, memory, temperature, io, disk
    var id: String { rawValue }
    var label: String { switch self { case .cpu: return "CPU"; case .gpu: return "GPU"; case .memory: return "内存"; case .temperature: return "温度"; case .io: return "读写"; case .disk: return "空间" } }
    var short: String { switch self { case .memory: return "M"; case .temperature: return "T"; case .io: return "IO"; case .disk: return "D"; default: return label } }
    var color: Color { switch self { case .cpu: return .cyan; case .gpu: return .purple; case .memory: return .mint; case .temperature: return .orange; case .io: return .blue; case .disk: return .teal } }
}
struct SystemSample {
    var memory: Double?, used = 0.0, total = 0.0, compressed = 0.0, swap = 0.0
    var pressure: Int32 = 0
    var free: Double?, capacity: Double?
    var counters: [UInt64: (UInt64, UInt64)] = [:]
    var ioAvailable = false
}
func systemSample() -> SystemSample {
    var s = SystemSample()
    var vm = vm_statistics64(); var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
    let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
    let result = withUnsafeMutablePointer(to: &vm) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) } }
    if result == KERN_SUCCESS {
        let page = Double(vm_kernel_page_size)
        s.total = Double(ProcessInfo.processInfo.physicalMemory)
        // Exclude file-backed pages; count compressed physical pages once.
        let occupied = Double(vm.active_count) + Double(vm.inactive_count) + Double(vm.wire_count) + Double(vm.compressor_page_count) - Double(vm.external_page_count) - Double(vm.purgeable_count)
        s.used = min(s.total, max(0, occupied * page)); s.memory = s.used / s.total * 100
        s.compressed = Double(vm.compressor_page_count) * page
    }
    var swap = xsw_usage(); var size = MemoryLayout<xsw_usage>.size
    if sysctlbyname("vm.swapusage", &swap, &size, nil, 0) == 0 { s.swap = Double(swap.xsu_used) }
    size = MemoryLayout<Int32>.size
    _ = sysctlbyname("kern.memorystatus_vm_pressure_level", &s.pressure, &size, nil, 0)
    var fs = statfs()
    if statfs("/System/Volumes/Data", &fs) == 0 { s.free = Double(fs.f_bavail) * Double(fs.f_bsize); s.capacity = Double(fs.f_blocks) * Double(fs.f_bsize) }
    var iterator: io_iterator_t = 0
    if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS {
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
                  let read = stats["Bytes (Read)"] as? NSNumber, let write = stats["Bytes (Write)"] as? NSNumber else { continue }
            var id: UInt64 = 0; guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else { continue }
            s.counters[id] = (read.uint64Value, write.uint64Value); s.ioAvailable = true
        }
    }
    return s
}
func ioDelta(_ now: [UInt64: (UInt64, UInt64)], _ previous: [UInt64: (UInt64, UInt64)], _ elapsed: Double) -> (Double, Double) {
    guard elapsed > 0 && elapsed < 30 else { return (0, 0) }
    var read = 0.0, write = 0.0
    for (id, pair) in now { if let old = previous[id] { read += pair.0 >= old.0 ? Double(pair.0-old.0) : 0; write += pair.1 >= old.1 ? Double(pair.1-old.1) : 0 } }
    return (read/elapsed, write/elapsed)
}
func bytes(_ value: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(max(0,value)), countStyle: .binary) }
struct AlertRule {
    static func triggered(_ m: Metric, value: Double?, pressure: Int32, memoryLimit: Double, diskLimit: Double) -> Bool {
        if m == .memory && (pressure == 2 || pressure == 4) { return true }
        guard let value else { return false }
        switch m { case .memory: return value >= memoryLimit; case .disk: return value < diskLimit; case .temperature: return value >= 90; default: return false }
    }
}
struct CriticalReminder {
    private(set) var active = Set<Metric>()
    private(set) var acknowledged = Set<Metric>()
    var blinking: Set<Metric> { active.subtracting(acknowledged) }
    mutating func update(memoryUsed: Double?, diskFree: Double?) {
        for (metric, remaining) in [(Metric.memory, memoryUsed.map { 100 - $0 }), (.disk, diskFree)] {
            guard let remaining, remaining.isFinite else { continue }
            if remaining < 5 { active.insert(metric) }
            else { active.remove(metric); acknowledged.remove(metric) }
        }
    }
    mutating func acknowledge(_ metric: Metric? = nil) {
        if let metric { if active.contains(metric) { acknowledged.insert(metric) } }
        else { acknowledged.formUnion(active) }
    }
}
@MainActor final class Monitor: ObservableObject {
    @Published var panelHeight: CGFloat = 460
    var preferredPanelHeight: CGFloat = 460
    var onPanelResize: ((CGFloat) -> Void)?
    func contentHeightChanged(_ height: CGFloat) {
        let desired = ceil(height) + 2
        guard abs(desired - preferredPanelHeight) > 1 else { return }
        preferredPanelHeight = desired; onPanelResize?(desired)
    }
    @Published var values: [Metric: Double] = [:]
    @Published var history: [Metric: [Double]] = [:]
    @Published var alerts = Set<Metric>()
    @Published var critical = CriticalReminder()
    func acknowledgeCritical(_ metric: Metric? = nil) { critical.acknowledge(metric); onUpdate?() }
    @Published var sample = SystemSample()
    @Published var cpuTemp: Double?
    @Published var gpuTemp: Double?
    @Published var readRate = 0.0
    @Published var writeRate = 0.0
    @Published var cores: [Double] = []
    @Published var selected: Set<Metric> { didSet { UserDefaults.standard.set(selected.map(\.rawValue), forKey: "metrics"); onUpdate?() } }
    @Published var collapsed: Bool { didSet { UserDefaults.standard.set(collapsed, forKey: "collapsed"); onUpdate?() } }
    @Published var memoryLimit: Double { didSet { UserDefaults.standard.set(memoryLimit, forKey: "memoryLimit") } }
    @Published var diskLimit: Double { didSet { UserDefaults.standard.set(diskLimit, forKey: "diskLimit") } }
    @Published var interval: Double { didSet { UserDefaults.standard.set(interval, forKey: "interval"); start() } }
    @Published var fontName: String { didSet { UserDefaults.standard.set(fontName, forKey: "font"); onUpdate?() } }
    @Published var fontSize: Double { didSet { UserDefaults.standard.set(fontSize, forKey: "fontSize"); onUpdate?() } }
    @Published var barFontName: String { didSet { UserDefaults.standard.set(barFontName, forKey: "barFont"); onUpdate?() } }
    @Published var layout: String { didSet { UserDefaults.standard.set(layout, forKey: "layout"); onUpdate?() } }
    var menuNSFont: NSFont { NSFont(name: fontName, size: fontSize) ?? .systemFont(ofSize: fontSize) }
    var uiFont: Font { Font(menuNSFont) }
    var barNSFont: NSFont { NSFont(name: barFontName, size: 8) ?? .monospacedDigitSystemFont(ofSize: 8, weight: .medium) }
    var textWidth: CGFloat { max(22, ceil((["CPU","999M","100"] as [NSString]).map { $0.size(withAttributes: [.font: barNSFont]).width }.max() ?? 22) + 2) }
    var itemWidth: CGFloat { layout == "compact" ? textWidth + 16 : max(26,textWidth + 2) }
    var onUpdate: (() -> Void)?
    let cpu = CPUSampler(), gpu = GPUSampler()
    let smc = SMCReader()
    var timer: Timer?, busy = false
    var previous = SystemSample(), previousTime = ProcessInfo.processInfo.systemUptime
    var breachSince: [Metric: Double] = [:], clearSince: [Metric: Double] = [:]
    init() {
        let d = UserDefaults.standard
        selected = Set((d.stringArray(forKey: "metrics") ?? ["cpu", "memory"]).compactMap(Metric.init(rawValue:)))
        collapsed = d.bool(forKey: "collapsed")
        memoryLimit = d.object(forKey: "memoryLimit") == nil ? 85 : d.double(forKey: "memoryLimit")
        diskLimit = d.object(forKey: "diskLimit") == nil ? 5 : d.double(forKey: "diskLimit")
        interval = d.object(forKey: "interval") == nil ? 2 : d.double(forKey: "interval")
        fontName = d.string(forKey: "font") ?? ""
        fontSize = d.object(forKey: "fontSize") == nil ? 12 : max(11,min(15,d.double(forKey: "fontSize")))
        barFontName = d.string(forKey: "barFont") ?? ""
        layout = ["compact","numbers","charts"].contains(d.string(forKey:"layout") ?? "") ? d.string(forKey:"layout")! : "compact"
    }
    var visible: [Metric] { Metric.allCases.filter { alerts.contains($0) || critical.active.contains($0) || (!collapsed && selected.contains($0)) } }
    var pressureText: String { switch sample.pressure { case 1: return "正常"; case 2: return "警告"; case 4: return "严重"; default: return "不可用" } }
    func text(_ m: Metric) -> String {
        guard let v = values[m] else { return "—" }
        switch m { case .temperature: return String(format: "%.0f°", v); case .io: return String(format: "%.1f MiB/s", v); default: return String(format: "%.0f%%", v) }
    }
    func start() {
        timer?.invalidate()
        let t = Timer(timeInterval: max(1, interval), repeats: true) { [weak self] _ in Task { @MainActor in await self?.tick() } }
        t.tolerance = 0.3; RunLoop.main.add(t, forMode: .common); timer = t
    }
    func tick() async {
        guard !busy else { return }; busy = true; defer { busy = false }
        let c = await cpu.sample(); let g = await gpu.usage()
        let reader = smc
        let (raw, temps) = await Task.detached(priority: .utility) { (systemSample(), reader.averageCPUGPUTemperatures()) }.value
        let now = ProcessInfo.processInfo.systemUptime
        let rates = ioDelta(raw.counters, previous.counters, now - previousTime)
        readRate = rates.0; writeRate = rates.1; previous = raw; previousTime = now; sample = raw
        values[.cpu] = c?.usagePercent; cores = c?.perCore ?? []; values[.gpu] = g
        values[.memory] = raw.memory; cpuTemp = temps.cpu; gpuTemp = temps.gpu
        values[.temperature] = [temps.cpu, temps.gpu].compactMap{$0}.max()
        values[.io] = raw.ioAvailable ? (readRate + writeRate) / 1_048_576 : nil
        values[.disk] = raw.free.flatMap { free in raw.capacity.flatMap { $0 > 0 ? free / $0 * 100 : nil } }
        critical.update(memoryUsed: values[.memory], diskFree: values[.disk])
        for m in Metric.allCases {
            if let v = values[m] { history[m, default: []].append(v); if history[m]!.count > 60 { history[m]!.removeFirst() } }
            let breach = AlertRule.triggered(m, value: values[m], pressure: raw.pressure, memoryLimit: memoryLimit, diskLimit: diskLimit)
            if breach { clearSince[m] = nil; if breachSince[m] == nil { breachSince[m] = now }; if now - breachSince[m]! >= 4 { alerts.insert(m) } }
            else { breachSince[m] = nil; if clearSince[m] == nil { clearSince[m] = now }; if now - clearSince[m]! >= 10 { alerts.remove(m) } }
        }
        onUpdate?()
    }
}
