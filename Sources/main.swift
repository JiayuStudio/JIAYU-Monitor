import Cocoa
import SwiftUI
func panelFrame(anchor: NSRect, visible: NSRect, height: CGFloat) -> NSRect {
    let width = min(430, visible.width - 16)
    let h = min(height, visible.height - 16)
    return NSRect(x: max(visible.minX+8, min(anchor.maxX-width, visible.maxX-width-8)),
                  y: max(visible.minY+8, min(anchor.minY-h-6, visible.maxY-h-6)), width: width, height: h)
}
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Monitor()
    var status: NSStatusItem!
    var panel: NSPanel?
    var blinkTimer: Timer?
    var blinkDim = false
    var globalClick: Any?
    var localClick: Any?
    var cleanupWindows: [CleanupMode: NSWindow] = [:]
    var previewWindow: NSWindow?
    func applicationDidFinishLaunching(_ n: Notification) {
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "studio.jiayu.monitor").count <= 1 else { NSApp.terminate(nil); return }
        status = NSStatusBar.system.statusItem(withLength: 80)
        status.button?.target = self; status.button?.action = #selector(statusClicked)
        status.button?.sendAction(on: [.leftMouseUp,.rightMouseUp])
        status.button?.setAccessibilityLabel("JIAYU 系统监控")
        globalClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown]) { [weak self] _ in self?.panel?.orderOut(nil) }
        localClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown,.rightMouseDown,.keyDown]) { [weak self] event in
            if event.type == .keyDown && event.keyCode == 53 { self?.panel?.orderOut(nil) }
            else if event.type != .keyDown && event.window != self?.panel && event.window != self?.status.button?.window { self?.panel?.orderOut(nil) }
            return event
        }
        model.onPanelResize = { [weak self] height in self?.resizePanel(height) }
        model.onUpdate = { [weak self] in self?.render() }; render(); model.start()
        Task { await model.tick(); if CommandLine.arguments.contains("--show-panel") { toggle() } }
        if CommandLine.arguments.contains("--preview") {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 430, height: 430), styleMask: [.titled,.closable], backing: .buffered, defer: false)
            window.title = "JIAYU 系统监控 · 面板预览"
            window.contentViewController = NSHostingController(rootView: Dashboard(model: model, cleanup: { [weak self] mode in self?.showCleanup(mode) }, customize: { [weak self] in self?.showCustomization() }))
            window.isReleasedWhenClosed = false; window.center(); window.makeKeyAndOrderFront(nil); previewWindow = window
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if panel?.isVisible != true { toggle() }; return true
    }
    @objc func statusClicked() {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp || event.modifierFlags.contains(.control) { showCustomization(); return }
        if let button = status.button, let event = NSApp.currentEvent {
            let point = button.convert(event.locationInWindow, from: nil)
            let index = Int(max(0, point.x - 2) / model.itemWidth)
            let visible = model.visible
            if visible.indices.contains(index) { model.acknowledgeCritical(visible[index]) }
        }
        toggle()
    }
    @objc func toggle() {
        guard let button = status.button, let window = button.window else { return }
        if panel?.isVisible == true { panel?.orderOut(nil); return }
        let screen = window.screen ?? NSScreen.main!
        let visible = screen.visibleFrame
        model.panelHeight = min(model.preferredPanelHeight, visible.height - 16)
        if panel == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless,.nonactivatingPanel], backing: .buffered, defer: false)
            p.title = "JIAYU 系统监控"
            p.level = .floating; p.hasShadow = true; p.isOpaque = false
            p.backgroundColor = .windowBackgroundColor; p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            p.contentViewController = NSHostingController(rootView: Dashboard(model: model, cleanup: { [weak self] mode in self?.showCleanup(mode) }, customize: { [weak self] in self?.showCustomization() }))
            p.contentView?.wantsLayer = true; p.contentView?.layer?.cornerRadius = 12; p.contentView?.layer?.masksToBounds = true
            panel = p
        }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let frame = panelFrame(anchor: anchor, visible: visible, height: model.panelHeight)
        panel?.setFrame(frame, display: true); panel?.orderFrontRegardless()
    }
    func resizePanel(_ desired: CGFloat) {
        guard let button = status.button, let window = button.window,
              let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        let frame = panelFrame(anchor: anchor, visible: visible, height: max(180, desired))
        if abs(model.panelHeight - frame.height) > 0.5 { model.panelHeight = frame.height }
        if let panel { panel.setFrame(frame, display: panel.isVisible) }
        if let previewWindow, previewWindow.isVisible { previewWindow.setContentSize(NSSize(width: 430, height: frame.height)) }
    }
    func showCleanup(_ mode: CleanupMode) {
        panel?.orderOut(nil)
        if cleanupWindows[mode] == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 570, height: mode == .memory ? 390 : 450), styleMask: [.titled,.closable,.miniaturizable], backing: .buffered, defer: false)
            w.title = "JIAYU 系统监控 · " + (mode == .memory ? "释放内存" : "清理硬盘")
            w.contentViewController = NSHostingController(rootView: CleanupView(mode: mode)); w.isReleasedWhenClosed = false; w.center(); cleanupWindows[mode] = w
        }
        NSApp.activate(ignoringOtherApps: true); cleanupWindows[mode]?.makeKeyAndOrderFront(nil)
    }
    func render() {
        let shouldBlink = !model.critical.blinking.isEmpty && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if shouldBlink && blinkTimer == nil {
            let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { guard let self else { return }; self.blinkDim.toggle(); self.render() }
            }
            timer.tolerance = 0.05; RunLoop.main.add(timer, forMode: .common); blinkTimer = timer
        } else if !shouldBlink { blinkTimer?.invalidate(); blinkTimer = nil; blinkDim = false }
        let visible = model.visible
        guard let button = status.button else { return }
        if visible.isEmpty {
            status.length = 24; button.image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "系统监控已折叠"); return
        }
        let step = model.itemWidth, textWidth = model.textWidth
        let layout = model.layout, barFont = model.barNSFont
        let width = CGFloat(visible.count) * step
        let values = model.values, alerts = model.alerts.union(model.critical.active), history = model.history
        let blinking = model.critical.blinking, dim = blinkDim
        let image = NSImage(size: NSSize(width: width, height: 20), flipped: false) { _ in
            for (i, m) in visible.enumerated() {
                let x = CGFloat(i) * step
                let alpha: CGFloat = blinking.contains(m) && dim ? 0.3 : 1
                let color: NSColor = alerts.contains(m) ? NSColor.systemRed.withAlphaComponent(alpha) : .labelColor
                let attrs: [NSAttributedString.Key: Any] = [.font: barFont, .foregroundColor: color]
                (m.short as NSString).draw(at: NSPoint(x: x+1,y: 10), withAttributes: attrs)
                let text: String
                if let v = values[m] { text = m == .temperature ? String(format:"%.0f°",v) : m == .io ? String(format:"%.0fM",v) : String(format:"%.0f",v) } else { text = "—" }
                if layout != "charts" { (text as NSString).draw(at: NSPoint(x:x+1,y:0),withAttributes:attrs) }
                if layout == "numbers" { continue }
                let chart = layout == "charts" ? NSRect(x:x+1,y:1,width:step-3,height:8) : NSRect(x:x+textWidth,y:1,width:14,height:18)
                let border = NSBezierPath(roundedRect: chart, xRadius: 2, yRadius: 2)
                (alerts.contains(m) ? NSColor.systemRed.withAlphaComponent(0.8 * alpha) : NSColor.labelColor.withAlphaComponent(0.4)).setStroke()
                border.lineWidth = 0.65; border.stroke()
                let points = Array((history[m] ?? []).suffix(12))
                if points.count > 1 {
                    let p = NSBezierPath(); let ceiling = m == .io ? max(1,points.max() ?? 1) : 100
                    for (j,v) in points.enumerated() { let point = NSPoint(x:chart.minX+2+CGFloat(j)*(chart.width-4)/CGFloat(points.count-1),y:chart.minY+2+CGFloat(min(1,max(0,v/ceiling)))*(chart.height-4)); if j == 0 { p.move(to:point) } else { p.line(to:point) } }
                    (alerts.contains(m) ? NSColor.systemRed.withAlphaComponent(alpha) : NSColor.systemTeal).setStroke(); p.lineWidth = 1.25; p.stroke()
                }
            }; return true
        }
        image.isTemplate = false; button.image = image; button.imagePosition = .imageOnly; button.imageScaling = .scaleNone; status.length = width + 4
        button.toolTip = visible.map { "\($0.label)：\(model.text($0))" }.joined(separator:" · ") + "\n剩余不足 5% 时红色闪烁，点击对应项目停止本次闪烁。\n右键打开自定义菜单。\n点击展开；CPU/GPU/内存为百分比，D 为剩余百分比，IO 为 MiB/s"
        button.setAccessibilityValue(button.toolTip)
    }
}

if CommandLine.arguments.contains("--self-test") {
    func check(_ value: Bool, _ message: String) { precondition(value,message); print("PASS \(message)") }
    check(AlertRule.triggered(.memory,value:86,pressure:1,memoryLimit:85,diskLimit:5),"memory threshold")
    check(AlertRule.triggered(.memory,value:30,pressure:4,memoryLimit:85,diskLimit:5),"real pressure overrides occupancy")
    check(AlertRule.triggered(.disk,value:4.9,pressure:1,memoryLimit:85,diskLimit:5),"low disk")
    check(!AlertRule.triggered(.disk,value:nil,pressure:1,memoryLimit:85,diskLimit:5),"missing reading not zero")
    var reminder = CriticalReminder()
    reminder.update(memoryUsed: 95, diskFree: 5)
    check(reminder.active.isEmpty,"critical strictly below five percent")
    reminder.update(memoryUsed: 96, diskFree: 4)
    check(reminder.blinking == [.memory,.disk],"both low resources blink independently")
    reminder.acknowledge(.memory)
    check(reminder.blinking == [.disk] && reminder.active.contains(.memory),"click silences only clicked item and keeps red state")
    reminder.update(memoryUsed: 97, diskFree: 3)
    check(!reminder.blinking.contains(.memory),"acknowledgement survives continued low readings")
    reminder.update(memoryUsed: nil, diskFree: nil)
    check(!reminder.blinking.contains(.memory),"missing samples do not rearm")
    reminder.update(memoryUsed: 90, diskFree: 20)
    reminder.update(memoryUsed: 96, diskFree: 4)
    check(reminder.blinking == [.memory,.disk],"recovery rearms a new episode")
    reminder.acknowledge()
    check(reminder.blinking.isEmpty,"panel acknowledge all")
    let bounds = NSRect(x: -1440,y: -200,width:1440,height:850)
    let frame = panelFrame(anchor:NSRect(x:-80,y:650,width:70,height:24),visible:bounds,height:460)
    check(bounds.contains(frame) && frame.maxY <= bounds.maxY,"panel stays below menu bar on offset screen")
    let small = NSRect(x:0,y:0,width:800,height:360)
    check(small.contains(panelFrame(anchor:NSRect(x:790,y:360,width:20,height:24),visible:small,height:460)),"panel constrained on small screen")
    let io = ioDelta([1:(300,500),2:(9999,9999)],[1:(100,100)],2)
    check(io.0 == 100 && io.1 == 200,"IO elapsed and hotplug")
    check(ioDelta([1:(10,10)],[1:(100,100)],2).0 == 0,"IO reset")
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer { try? FileManager.default.removeItem(at:root) }
    let old=root.appendingPathComponent("old"), fresh=root.appendingPathComponent("new"), link=root.appendingPathComponent("link")
    try Data("test".utf8).write(to:old); try Data("keep".utf8).write(to:fresh)
    try FileManager.default.setAttributes([.modificationDate:Date(timeIntervalSinceNow:-8*86400)],ofItemAtPath:old.path)
    try FileManager.default.createSymbolicLink(at:link,withDestinationURL:old)
    check(CacheCleaner.eligible(link,roots:[root],now:Date()) == nil,"symlink exclusion")
    let plan=CacheCleaner.scan(roots:[root]); check(plan.files.count == 1,"only old regular cache files")
    let result=CacheCleaner.remove(plan.files,roots:[root]); check(result.0 == 4 && FileManager.default.fileExists(atPath:fresh.path),"delete selected fixture only")
    print("PASS all checks")
} else if CommandLine.arguments.contains("--sample") {
    Task { @MainActor in
        let m=Monitor()
        for _ in 0..<3 { await m.tick(); print("CPU=\(m.text(.cpu)) GPU=\(m.text(.gpu)) RAM=\(m.text(.memory)) pressure=\(m.pressureText) temp=\(m.text(.temperature)) read=\(bytes(m.readRate))/s write=\(bytes(m.writeRate))/s free=\(m.text(.disk))"); try? await Task.sleep(nanoseconds:2_000_000_000) }
        exit(0)
    }; RunLoop.main.run()
} else {
    let app=NSApplication.shared; app.setActivationPolicy(.accessory)
    MainActor.assumeIsolated { let delegate=AppDelegate(); app.delegate=delegate; app.run() }
}
