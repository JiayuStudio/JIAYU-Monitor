import Cocoa
import SwiftUI

struct CacheFile: Identifiable {
    var id: String { url.path }
    let url: URL, bytes: Int64, modified: Date, inode: UInt64
}
struct CleanupPlan {
    var files: [CacheFile] = []
    var skipped = 0
    var total: Int64 { files.reduce(0) { $0 + $1.bytes } }
}
enum CacheCleaner {
    static var roots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["Library/Caches/com.apple.helpd", "Library/Caches/com.apple.QuickLook.thumbnailcache", "Library/Developer/Xcode/DerivedData"].map { home.appendingPathComponent($0) }
    }
    static func eligible(_ url: URL, roots: [URL], now: Date) -> CacheFile? {
        let fm = FileManager.default
        let canonical = url.standardizedFileURL
        guard canonical.resolvingSymlinksInPath().path == canonical.path,
              roots.contains(where: { canonical.path.hasPrefix($0.standardizedFileURL.path + "/") && $0.resolvingSymlinksInPath().path == $0.standardizedFileURL.path }),
              let a = try? fm.attributesOfItem(atPath: canonical.path), a[.type] as? FileAttributeType == .typeRegular,
              let date = a[.modificationDate] as? Date, now.timeIntervalSince(date) > 7*86400,
              let number = a[.systemFileNumber] as? NSNumber,
              let size = a[.size] as? NSNumber else { return nil }
        return CacheFile(url: canonical, bytes: size.int64Value, modified: date, inode: number.uint64Value)
    }
    static func scan(roots: [URL] = roots) -> CleanupPlan {
        var plan = CleanupPlan(); let now = Date(); var visited = 0
        for root in roots {
            guard root.resolvingSymlinksInPath().path == root.standardizedFileURL.path else { continue }
            guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey], options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, _ in plan.skipped += 1; return true }) else { continue }
            while let url = e.nextObject() as? URL {
                visited += 1; if visited > 50000 { plan.skipped += 1; return plan }
                if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true { e.skipDescendants(); continue }
                if let file = eligible(url, roots: roots, now: now) { plan.files.append(file) }
            }
        }
        return plan
    }
    static func remove(_ files: [CacheFile], roots: [URL] = roots) -> (Int64, Int) {
        var size: Int64 = 0, skipped = 0
        for file in files {
            guard let fresh = eligible(file.url, roots: roots, now: Date()), fresh.inode == file.inode,
                  fresh.modified == file.modified, fresh.bytes == file.bytes else { skipped += 1; continue }
            do { try FileManager.default.removeItem(at: file.url); size += file.bytes } catch { skipped += 1 }
        }
        return (size, skipped)
    }
}
struct MemoryApp: Identifiable { let id: Int32; let name: String; let memory: Int64 }
@MainActor final class CleanupModel: ObservableObject {
    @Published var plan = CleanupPlan()
    @Published var scanning = false
    @Published var message = ""
    @Published var apps: [MemoryApp] = []
    @Published var chosen = Set<Int32>()
    @Published var chosenRoots = Set<String>()
    func scan() {
        guard !scanning else { return }; scanning = true; message = "正在扫描 7 天前的帮助、缩略图及 Xcode 构建缓存…"
        let xcodeRunning = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dt.Xcode").contains { !$0.isTerminated }
        let roots = CacheCleaner.roots.filter { !xcodeRunning || !$0.path.contains("DerivedData") }
        Task { let p = await Task.detached(priority: .utility) { CacheCleaner.scan(roots: roots) }.value
            plan = p; chosenRoots = []; scanning = false
            message = "找到 \(p.files.count) 个旧缓存文件，逻辑大小 \(bytes(Double(p.total)))。请选择清理类别。扫描跳过 / 截断 \(p.skipped) 项。" + (xcodeRunning ? " Xcode 正在运行，已跳过构建缓存。" : "")
        }
    }
    func clean() {
        let files = plan.files.filter { file in chosenRoots.contains { file.url.path.hasPrefix($0 + "/") } }
        guard !files.isEmpty else { return }
        let alert = NSAlert(); alert.messageText = "永久删除选中的旧缓存？"
        alert.informativeText = "共 \(files.count) 个文件，逻辑大小 \(bytes(Double(files.reduce(Int64(0)){$0+$1.bytes})))。缓存需要时会重新生成。不会删除个人文档；实际磁盘增量可能受 APFS 快照影响。"
        alert.addButton(withTitle: "删除选中缓存"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        scanning = true
        let xcodeRunning = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dt.Xcode").contains { !$0.isTerminated }
        let safe = files.filter { !xcodeRunning || !$0.url.path.contains("/Xcode/DerivedData/") }
        Task { let result = await Task.detached(priority: .utility) { CacheCleaner.remove(safe) }.value
            scanning = false; plan = CleanupPlan(); chosenRoots = []
            message = "已删除 \(bytes(Double(result.0))) 逻辑大小的缓存；\(result.1 + files.count - safe.count) 项因正在使用、变化或权限而跳过。"
        }
    }
    func loadApps() {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.bundleIdentifier != "com.apple.finder" }
        Task {
            let rss = await Task.detached(priority: .utility) { () -> [Int32: Int64] in
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/ps"); p.arguments = ["-axo", "pid=,rss="]
                let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { return [:] }
                let data = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
                var values: [Int32: Int64] = [:]
                for line in (String(data: data, encoding: .utf8) ?? "").split(separator: "\n") {
                    let parts = line.split(whereSeparator: { $0.isWhitespace })
                    if parts.count == 2, let pid = Int32(parts[0]), let kb = Int64(parts[1]) { values[pid] = kb * 1024 }
                }; return values
            }.value
            apps = running.map { MemoryApp(id: $0.processIdentifier, name: $0.localizedName ?? "应用", memory: rss[$0.processIdentifier] ?? 0) }.sorted { $0.memory > $1.memory }
            chosen = []
        }
    }
    func releaseMemory() {
        let selected = apps.filter { chosen.contains($0.id) }; guard !selected.isEmpty else { return }
        let alert = NSAlert(); alert.messageText = "正常退出选中的应用以释放内存？"
        alert.informativeText = selected.map(\.name).joined(separator: "、") + "。应用可以提示保存未完成的工作；本工具不会强制结束进程。"
        alert.addButton(withTitle: "退出选中应用"); alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        var requested = 0
        for app in selected { if let running = NSRunningApplication(processIdentifier: app.id), running.localizedName == app.name, running.terminate() { requested += 1 } }
        message = "已向 \(requested) 个应用发送正常退出请求。请处理应用的保存提示；实际释放量请看内存读数。"; chosen = []
    }
}
