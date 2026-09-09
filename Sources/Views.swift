import SwiftUI
import Cocoa
import ServiceManagement

struct Sparkline: View {
    let values: [Double]; let color: Color; var ceiling: Double = 100
    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            var path = Path()
            for (i, v) in values.enumerated() {
                let p = CGPoint(x: Double(i) / Double(values.count-1) * size.width, y: size.height * (1-min(1,max(0,v/max(1,ceiling)))))
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        }
    }
}
final class DashboardState: ObservableObject {
    @Published var details = false
    @Published var settings = false
    @Published var loginError = ""
    @Published var loginEnabled = SMAppService.mainApp.status == .enabled
}
private struct DashboardHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
struct Dashboard: View {
    @ObservedObject var model: Monitor
    let cleanup: (CleanupMode) -> Void
    let customize: () -> Void
    @StateObject var ui = DashboardState()
    var body: some View {
        ScrollView {
            content.fixedSize(horizontal: false, vertical: true)
                .background(GeometryReader { geometry in
                    Color.clear.preference(key: DashboardHeightKey.self, value: geometry.size.height)
                })
        }
        .frame(width: 430, height: model.panelHeight)
        .onPreferenceChange(DashboardHeightKey.self) { height in
            guard height > 0 else { return }
            DispatchQueue.main.async { model.contentHeightChanged(height) }
        }
    }
    var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "waveform.path.ecg").foregroundStyle(.cyan)
                Text("JIAYU 系统监控").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { model.collapsed.toggle() } label: { Image(systemName: model.collapsed ? "arrow.up.left.and.arrow.down.right" : "arrow.down.right.and.arrow.up.left") }.help("折叠 / 展开菜单栏")
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }.help("退出")
            }
            if !model.critical.active.isEmpty {
                HStack {
                    Text("剩余不足 5%：" + model.critical.active.map(\.label).sorted().joined(separator: "、")).foregroundStyle(.red)
                    Spacer()
                    if !model.critical.blinking.isEmpty { Button("停止闪烁") { model.acknowledgeCritical() } }
                    else { Text("本次已静音").foregroundStyle(.secondary) }
                }.font(.system(size: 11))
            }
            if !model.alerts.isEmpty {
                Text(model.alerts.map { $0 == .disk ? "磁盘剩余空间不足" : $0 == .memory ? "内存占用 / 压力偏高" : "温度偏高" }.sorted().joined(separator: " · "))
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(.red)
            }
            LazyVGrid(columns: [GridItem(.flexible()),GridItem(.flexible())], spacing: 10) {
                ForEach(Metric.allCases) { m in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack { Text(m.label).foregroundStyle(.secondary); Spacer(); Text(model.text(m)).monospacedDigit().fontWeight(.semibold).foregroundStyle(model.alerts.contains(m) ? .red : .primary) }
                        Sparkline(values: model.history[m] ?? [], color: model.alerts.contains(m) ? .red : m.color, ceiling: m == .io ? max(1, (model.history[m] ?? []).max() ?? 1) : 100).frame(height: 24)
                        Text(subtitle(m)).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                    }.padding(10).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                }
            }
            DisclosureGroup("更多数据", isExpanded: $ui.details) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("内存压力：\(model.pressureText) · 占用率与系统压力分开统计")
                    Text("压缩：\(bytes(model.sample.compressed)) · 交换：\(bytes(model.sample.swap))")
                    Text("CPU 温度：\(temperature(model.cpuTemp)) · GPU 温度：\(temperature(model.gpuTemp))")
                    Text("磁盘读取：\(bytes(model.readRate))/s · 写入：\(bytes(model.writeRate))/s")
                    Text("空间统计：启动数据卷 · IO：所有可读物理磁盘合计")
                    if !model.cores.isEmpty {
                        HStack(alignment: .bottom, spacing: 3) {
                            ForEach(Array(model.cores.enumerated()), id: \.offset) { i, v in
                                RoundedRectangle(cornerRadius: 2).fill(Color.cyan.opacity(0.7)).frame(height: max(2,v*0.28)).help("核心 \(i+1)：\(Int(v))%")
                            }
                        }.frame(height: 30)
                        Text("CPU 各核心负载").foregroundStyle(.secondary)
                    }
                    Text("— 表示当前设备或系统未提供读数。温度使用只读 SMC 接口。").foregroundStyle(.secondary)
                }.font(.system(size: 11)).padding(.top, 6).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { Button("释放内存…") { cleanup(.memory) }; Button("清理硬盘…") { cleanup(.disk) }; Spacer(); Button("自定义…", action: customize); Button { ui.settings.toggle() } label: { Label("更多", systemImage: "slider.horizontal.3") } }
            if ui.settings {
                VStack(alignment: .leading, spacing: 8) {
                    Text("常驻菜单栏项目").fontWeight(.medium)
                    HStack { ForEach(Metric.allCases) { m in Toggle(m.label, isOn: Binding(get: { model.selected.contains(m) }, set: { if $0 { model.selected.insert(m) } else { model.selected.remove(m) } })).toggleStyle(.checkbox) } }
                    Toggle("折叠菜单栏（异常项目仍会自动显示）", isOn: $model.collapsed)
                    HStack {
                        Text("刷新"); Picker("", selection: $model.interval) { Text("1 秒").tag(1.0); Text("2 秒").tag(2.0); Text("5 秒").tag(5.0) }.labelsHidden().frame(width: 85)
                        Text("内存阈值"); Picker("", selection: $model.memoryLimit) { ForEach([75.0,85,90,95], id: \.self) { Text("\(Int($0))%").tag($0) } }.labelsHidden().frame(width: 75)
                    }
                    HStack { Text("磁盘剩余低于"); Picker("", selection: $model.diskLimit) { ForEach([3.0,5,10,15], id: \.self) { Text("\(Int($0))%").tag($0) } }.labelsHidden().frame(width: 75); Text("时提示").foregroundStyle(.secondary) }
                    Picker("菜单字体", selection: $model.fontName) { Text("默认 · 系统字体").tag(""); ForEach(NSFontManager.shared.availableFontFamilies.sorted(), id: \.self) { Text($0).tag($0) } }.frame(maxWidth: 320)
                    Toggle("登录时启动", isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { enabled in
                        do { if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; ui.loginEnabled = SMAppService.mainApp.status == .enabled; ui.loginError = SMAppService.mainApp.status == .requiresApproval ? "请在系统设置中允许登录启动" : "" }
                        catch { ui.loginError = error.localizedDescription }
                    }))
                    if !ui.loginError.isEmpty { Text(ui.loginError).foregroundStyle(.orange); Button("打开登录项设置") { SMAppService.openSystemSettingsLoginItems() } }
                    Text("异常持续 4 秒后显示，恢复 10 秒后隐藏；温度 ≥ 90°C 提示。").font(.system(size: 10)).foregroundStyle(.secondary)
                }.padding(10).background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
            }
            Text("采集代码改编自 inequitas/performancemonitor · MIT").font(.system(size: 9)).foregroundStyle(.tertiary)
        }.font(model.uiFont).padding(16).frame(width: 430)
    }
    func temperature(_ value: Double?) -> String { value.map { String(format: "%.1f°C", $0) } ?? "不可用" }
    func subtitle(_ m: Metric) -> String {
        switch m {
        case .cpu: return "\(ProcessInfo.processInfo.processorCount) 核心 · 实时负载"
        case .gpu: return "GPU 实时利用率"
        case .memory: return "\(bytes(model.sample.used)) / \(bytes(model.sample.total)) · 压力\(model.pressureText)"
        case .temperature: return "CPU / GPU 当前较高平均温度"
        case .io: return "读 \(bytes(model.readRate))/s · 写 \(bytes(model.writeRate))/s"
        case .disk: return "剩余 \(bytes(model.sample.free ?? 0)) / \(bytes(model.sample.capacity ?? 0))"
        }
    }
}
enum CleanupMode: String { case memory, disk }
struct CleanupView: View {
    let mode: CleanupMode
    @StateObject var model = CleanupModel()
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(mode == .memory ? "释放内存" : "清理硬盘").font(.title2.bold())
            if mode == .memory {
            Text("内存由 macOS 自动管理。退出闲置应用可以释放其内存，不进行强制清空或强退。").foregroundStyle(.secondary)
            GroupBox("释放内存 · 选择可退出的应用") {
                ScrollView {
                    VStack {
                        ForEach(model.apps) { app in
                            Toggle(isOn: Binding(get: { model.chosen.contains(app.id) }, set: { if $0 { model.chosen.insert(app.id) } else { model.chosen.remove(app.id) } })) { HStack { Text(app.name); Spacer(); Text(bytes(Double(app.memory))).monospacedDigit().foregroundStyle(.secondary) } }
                        }
                    }.padding(8)
                }.frame(height: 155)
                HStack { Button("刷新应用列表") { model.loadApps() }; Spacer(); Button("退出选中应用并释放内存") { model.releaseMemory() }.disabled(model.chosen.isEmpty) }.padding(6)
                Text("显示主进程驻留内存，不代表退出后保证释放的容量。").font(.caption).foregroundStyle(.secondary)
            }
            }
            if mode == .disk {
            GroupBox("清理旧缓存") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("仅扫描 7 天前的帮助、Quick Look 缩略图和 Xcode 构建缓存；清理会永久删除选中文件。文档、下载、浏览器数据和系统文件不在范围内。").font(.caption).foregroundStyle(.secondary)
                    ForEach(CacheCleaner.roots, id: \.path) { root in
                        let amount = model.plan.files.filter { $0.url.path.hasPrefix(root.path + "/") }.reduce(Int64(0)) { $0+$1.bytes }
                        Toggle("\(root.lastPathComponent) · \(bytes(Double(amount)))", isOn: Binding(get: { model.chosenRoots.contains(root.path) }, set: { if $0 { model.chosenRoots.insert(root.path) } else { model.chosenRoots.remove(root.path) } })).disabled(amount == 0 || model.scanning)
                    }
                    HStack { Button("扫描可清理缓存") { model.scan() }.disabled(model.scanning); Spacer(); Button("清理选中缓存…") { model.clean() }.disabled(model.chosenRoots.isEmpty || model.scanning) }
                    if model.scanning { ProgressView().controlSize(.small) }
                    DisclosureGroup("查看扫描文件（前 100 项）") {
                        ScrollView { VStack(alignment: .leading) { ForEach(Array(model.plan.files.prefix(100))) { Text($0.url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")).font(.system(size: 9)).textSelection(.enabled) } } }.frame(maxHeight: 70)
                    }
                }.padding(6)
            }
            }
            Text(model.message).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.padding(20).frame(width: 570, height: mode == .memory ? 390 : 450).onAppear { if mode == .memory { model.loadApps() } }
    }
}
