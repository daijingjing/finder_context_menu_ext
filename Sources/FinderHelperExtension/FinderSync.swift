import Cocoa
import FinderSync
import UniformTypeIdentifiers

/// Finder 右键菜单的提供者。
///
/// 扩展是沙盒的，只做三件事：
/// 1. 计算菜单（每次右键都会重新调用 `menu(for:)`，所以能按选中内容动态增删）；
/// 2. 复制路径（剪贴板在沙盒里可用，毫秒级，不用启动主程序）；
/// 3. 其它动作 → 打开 `finderhelper://…` 链接，交给不沙盒的主程序去读写文件、拉起别的 App。
@objc(FinderHelperSync)
final class FinderHelperSync: FIFinderSync {

    override init() {
        super.init()
        watchVolumes()
        // 挂载卷会随时变化，插件进程通常比 Finder 活得久，得跟着更新。
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.addObserver(self, selector: #selector(watchVolumes(_:)),
                                    name: NSWorkspace.didMountNotification, object: nil)
        workspaceCenter.addObserver(self, selector: #selector(watchVolumes(_:)),
                                    name: NSWorkspace.didUnmountNotification, object: nil)
        selfTestIfRequested()
    }

    /// `finder-helper doctor` 会在共享偏好里放一个临时路径，然后重启扩展。
    /// 扩展启动后发一条真的“复制路径”链接，用来验证“扩展 → 主程序”整条链路（含发送方校验）是通的。
    private func selfTestIfRequested() {
        guard let path = settings.string(forKey: "SelfTestPath") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            // 1) 扩展自己往剪贴板写（这就是“复制路径”的实际做法，沙盒里必须能写）
            let board = NSPasteboard(name: NSPasteboard.Name("finderhelper-selftest"))
            board.clearContents()
            board.setString(path, forType: .string)
            // 2) 再走一遍“扩展 → 主程序”的链接
            self?.forward(.copyPath, urls: [URL(fileURLWithPath: path)])
        }
    }

    /// Finder 只在 `directoryURLs` 及其子目录里显示本扩展的菜单。
    /// `"/"` 只代表启动盘；U 盘、磁盘映像、网络卷在 Finder 眼里是各自的根，必须单独列出。
    @objc private func watchVolumes(_ notification: Notification? = nil) {
        var roots = [URL(fileURLWithPath: "/")]
        roots += FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                       options: .skipHiddenVolumes) ?? []
        FIFinderSyncController.default().directoryURLs = Set(roots)
    }

    private var selection: [URL] { FIFinderSyncController.default().selectedItemURLs() ?? [] }
    private var currentFolder: URL? { FIFinderSyncController.default().targetedURL() }

    /// 动作执行时再读一次选中项：Finder 会把菜单复制一份，只有菜单项的 tag 之类的东西能带过去，
    /// 直接读当前选中状态更可靠。
    private var actionTargets: [URL] {
        let items = selection
        if !items.isEmpty { return items }
        return [currentFolder].compactMap { $0 }
    }

    // MARK: - 菜单

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems || menuKind == .contextualMenuForContainer else { return nil }
        let entries = MenuPlanner.entries(selection: selection,
                                          isContainer: menuKind == .contextualMenuForContainer,
                                          hidden: MenuPlanner.currentHiddenItems())
        guard !entries.isEmpty else { return nil }

        let menu = NSMenu(title: "")
        for entry in entries {
            let item: NSMenuItem
            switch entry.item {
            case .copyPath:
                item = makeItem(entry, action: #selector(copyPath(_:)))
            case .resizeImage:
                item = makeItem(entry, action: #selector(resizeImages(_:)))
            case .openVSCode:
                item = makeItem(entry, action: #selector(openInVSCode(_:)))
            case .openPiWeb:
                item = makeItem(entry, action: #selector(openInPiWeb(_:)))
            }
            menu.addItem(item)
        }
        return menu
    }

    private func makeItem(_ entry: MenuEntry, action: Selector) -> NSMenuItem {
        let title = localizedMenuTitle(entry.titleOverride ?? entry.item.titleKey)
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = Self.icon(for: entry.item)
        return item
    }

    // MARK: - 动作

    @objc private func copyPath(_ sender: Any?) {
        let urls = actionTargets
        guard !urls.isEmpty else { return }
        let text = urls.map(\.path).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    @objc private func resizeImages(_ sender: Any?) {
        forward(.resizeImage, urls: actionTargets.filter { isImageFile($0) })
    }

    @objc private func openInVSCode(_ sender: Any?) {
        forward(.openVSCode, urls: actionTargets)
    }

    @objc private func openInPiWeb(_ sender: Any?) {
        forward(.openPiWeb, urls: actionTargets)
    }

    private func forward(_ action: HelperAction, urls: [URL]) {
        let paths = urls.map(\.path)
        guard !paths.isEmpty, let link = makeHelperURL(action, paths: paths) else { return }
        NSWorkspace.shared.open(link)
    }

    // MARK: - 图标

    /// Finder 会丢掉菜单项的 template 标记，SF Symbol 会永远画成黑色（深色菜单里看不见）。
    /// 所以每次按当前外观把图标渲染成一张小位图。
    private static func icon(for item: MenuItem, size: NSSize = NSSize(width: 16, height: 16)) -> NSImage? {
        guard let base = NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil) else { return nil }
        var tint = NSColor.labelColor
        NSApplication.shared.effectiveAppearance.performAsCurrentDrawingAppearance {
            tint = NSColor.labelColor.usingColorSpace(.sRGB) ?? .black
        }
        let scale = 2.0
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let rect = NSRect(origin: .zero, size: size)
        base.draw(in: rect)
        tint.set()
        rect.fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }
}
