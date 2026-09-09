import Cocoa
import ServiceManagement

@MainActor extension AppDelegate {
    @objc func showCustomization() {
        panel?.orderOut(nil)
        let menu = NSMenu()
        menu.font = model.menuNSFont
        func row(_ parent: NSMenu, _ title: String, _ kind: String, _ value: String = "", checked: Bool = false) {
            let item = NSMenuItem(title: title, action: #selector(customizeAction(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = ["kind":kind,"value":value]; item.state = checked ? .on : .off; parent.addItem(item)
        }
        func submenu(_ title: String) -> NSMenu {
            let child = NSMenu(title:title); child.font = model.menuNSFont
            let item = NSMenuItem(title:title, action:nil, keyEquivalent:""); item.submenu = child; menu.addItem(item); return child
        }
        let layout = submenu("菜单栏布局")
        for (value,title) in [("compact","双行数值 + 曲线"),("numbers","仅双行数值"),("charts","仅标签 + 曲线")] {
            row(layout,title,"layout",value,checked:model.layout == value)
        }
        row(layout,"折叠为单图标","collapse",checked:model.collapsed)
        let metrics = submenu("常驻显示项目")
        for metric in Metric.allCases { row(metrics,metric.label,"metric",metric.rawValue,checked:model.selected.contains(metric)) }
        let refresh = submenu("刷新间隔")
        for seconds in [1.0,2,3,5] { row(refresh,"\(Int(seconds)) 秒","interval",String(seconds),checked:model.interval == seconds) }
        let fonts = submenu("菜单与面板字体")
        row(fonts,"默认 · 系统字体","font","",checked:model.fontName.isEmpty)
        for name in NSFontManager.shared.availableFontFamilies.sorted() { row(fonts,name,"font",name,checked:model.fontName == name) }
        let size = submenu("菜单与面板字号")
        for value in [11.0,12,13,14,15] { row(size,"\(Int(value)) pt","fontSize",String(value),checked:model.fontSize == value) }
        let barFonts = submenu("菜单栏数字字体")
        row(barFonts,"默认 · 等宽数字","barFont","",checked:model.barFontName.isEmpty)
        for name in NSFontManager.shared.availableFontFamilies.sorted() { row(barFonts,name,"barFont",name,checked:model.barFontName == name) }
        let thresholds = submenu("提醒阈值")
        for value in [75.0,85,90,95] { row(thresholds,"内存占用 ≥ \(Int(value))%","memory",String(value),checked:model.memoryLimit == value) }
        thresholds.addItem(.separator())
        for value in [3.0,5,10,15] { row(thresholds,"磁盘剩余 < \(Int(value))%","disk",String(value),checked:model.diskLimit == value) }
        row(menu,"停止本次闪烁","silence")
        menu.addItem(.separator())
        let service = SMAppService.mainApp
        row(menu,"登录时启动","login",checked:service.status == .enabled)
        if service.status == .requiresApproval { row(menu,"在系统设置中允许启动…","loginSettings") }
        row(menu,"关于 JIAYU 系统监控","about")
        row(menu,"退出","quit")
        if let button = status.button { menu.popUp(positioning:nil,at:NSPoint(x:0,y:0),in:button) }
    }
    @objc func customizeAction(_ sender: NSMenuItem) {
        guard let data = sender.representedObject as? [String:String], let kind = data["kind"] else { return }
        let value = data["value"] ?? ""
        switch kind {
        case "layout": model.layout = value
        case "collapse": model.collapsed.toggle()
        case "metric": if let m = Metric(rawValue:value) { if model.selected.contains(m) { model.selected.remove(m) } else { model.selected.insert(m) } }
        case "interval": model.interval = Double(value) ?? 2
        case "font": model.fontName = value
        case "fontSize": model.fontSize = Double(value) ?? 12
        case "barFont": model.barFontName = value
        case "memory": model.memoryLimit = Double(value) ?? 85
        case "disk": model.diskLimit = Double(value) ?? 5
        case "silence": model.acknowledgeCritical()
        case "login":
            do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } }
            catch { let alert=NSAlert(); alert.messageText="无法修改登录启动"; alert.informativeText=error.localizedDescription; alert.runModal() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        case "loginSettings": SMAppService.openSystemSettingsLoginItems()
        case "about":
            let alert=NSAlert(); alert.messageText="JIAYU 系统监控 1.0.3"
            alert.informativeText="轻量原生菜单栏监控\nCPU / GPU / 内存 / 温度 / 磁盘读写与空间\n\n采集代码改编自 inequitas/performancemonitor（MIT）。SMC 结构和传感器知识来源也包括 exelban/stats（MIT）。\n\n公开版不内置第三方字体，使用系统字体并支持选择本机字体。\n\n右键菜单栏打开自定义设置，左键打开监控面板。"
            alert.runModal()
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }
}
