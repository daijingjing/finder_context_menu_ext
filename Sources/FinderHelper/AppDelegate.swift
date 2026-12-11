import Cocoa
import Security
import os

@_silgen_name("proc_pidpath")
private func proc_pidpath(_ pid: Int32, _ buffer: UnsafeMutableRawPointer, _ buffersize: UInt32) -> Int32

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var handledRequest = false
    private var settingsWindow: SettingsWindowController?
    private var resizeWindows: [ResizeWindowController] = []

    private let log = Logger(subsystem: settingsDomain, category: "app")

    func applicationWillFinishLaunching(_ notification: Notification) {
        // 设置窗口里的文本框需要 ⌘C/⌘V/⌘A，所以就算菜单栏平时不显示也要建一个 Edit 菜单。
        NSApp.mainMenu = makeMainMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 开发用：把两个窗口的布局打印出来，确认 autolayout 没把控件正到屏幕外。
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: "--preview-resize") {
            // 用法: FinderHelper --preview-resize <最大宽> <最大高> <图片…>
            let numbers = arguments.dropFirst(index + 1).prefix(2).compactMap { Int($0) }
            let images = arguments.dropFirst().filter { $0.hasPrefix("/") }
            presentResizePreview(maxWidth: numbers.first, maxHeight: numbers.last, images: images)
            return
        }
        if let index = arguments.firstIndex(of: "--preview-menu") {
            // 用法: FinderHelper --preview-menu <x> <y> <文件…>
            let numbers = arguments.dropFirst(index + 1).prefix(2).compactMap { Double($0) }
            let paths = arguments.dropFirst().filter { $0.hasPrefix("/") }
            presentMenuPreview(at: CGPoint(x: numbers.first ?? 600, y: numbers.last ?? 400), paths: paths)
            return
        }
        if let index = arguments.firstIndex(of: "--ui-dump") {
            let images = arguments.dropFirst(index + 1).filter { $0.hasPrefix("/") }
            dumpUI(images: images.isEmpty ? ["/tmp/sample.png"] : Array(images))
            exit(0)
        }
        // 脚本 / 自动化测试钩子：
        // Finder Helper.app/Contents/MacOS/FinderHelper --url "finderhelper://copy-path?path=/tmp"
        if let url = cliURLArgument(), let request = parseHelperURL(url) {
            handledRequest = true
            if !perform(request) { NSApp.terminate(nil) }
            return
        }
        // 从右键菜单进来的话，链接几乎立刻就到；否则就是用户自己双击打开的 App。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if !self.handledRequest { self.showSettings() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        handledRequest = true
        let trust = senderTrust()
        if trust == .untrusted {
            log.error("忽略了一个不是本扩展发来的 finderhelper:// 链接（签名与进程路径都不匹配）")
        }
        var keptAlive = false
        for url in urls {
            guard let request = parseHelperURL(url) else { continue }
            guard trust != .untrusted else { continue }
            keptAlive = perform(request) || keptAlive
        }
        if !keptAlive, settingsWindow == nil, resizeWindows.isEmpty {
            NSApp.terminate(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    // MARK: - 分发

    /// 返回 true 表示进程要留着（窗口还开着，或者动作会异步收尾）。
    private func perform(_ request: HelperRequest) -> Bool {
        switch request.action {
        case .copyPath:
            Actions.copyPaths(request.paths)
            return false
        case .resizeImage:
            return showResize(for: request.paths)
        case .openVSCode:
            Actions.openInVSCode(request.paths)
            return true
        case .openPiWeb:
            Actions.openInPiWeb(request.paths)
            return true
        case .settings:
            showSettings()
            return true
        }
    }

    private func showResize(for paths: [String]) -> Bool {
        let images = paths.filter { path in
            FileManager.default.fileExists(atPath: path) && isImageFile(URL(fileURLWithPath: path))
        }
        guard !images.isEmpty else {
            Actions.alert("没有可处理的图片", "选中的项目里没有支持的图片格式。")
            return false
        }
        let controller = ResizeWindowController(paths: images)
        controller.onClose = { [weak self, weak controller] in
            guard let self else { return }
            self.resizeWindows.removeAll { $0 === controller }
            self.windowClosed()
        }
        resizeWindows.append(controller)
        presentWindow(controller.window)
        return true
    }

    private func showSettings() {
        if settingsWindow == nil {
            let controller = SettingsWindowController()
            controller.onClose = { [weak self, weak controller] in
                guard let self else { return }
                self.settingsWindow = nil
                _ = controller
                self.windowClosed()
            }
            settingsWindow = controller
        }
        guard let window = settingsWindow?.window else { return }
        presentWindow(window)
    }

    private func windowClosed() {
        if settingsWindow == nil, resizeWindows.isEmpty { NSApp.terminate(nil) }
    }

    // MARK: - 窗口显示

    /// 扩展没法把焦点交给主程序，而 macOS 又不肯把“屏幕上没有窗口的 App”拉到最前，
    /// 所以先把窗口建出来，再激活。
    private func presentWindow(_ window: NSWindow) {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        RunLoop.main.perform(inModes: [.common]) { NSApp.activate(ignoringOtherApps: true) }
    }

    // MARK: - 只给文档截图用的预览

    private func presentResizePreview(maxWidth: Int?, maxHeight: Int?, images: [String]) {
        let controller = ResizeWindowController(paths: images)
        controller.onClose = { [weak self, weak controller] in
            guard let self else { return }
            self.resizeWindows.removeAll { $0 === controller }
            self.windowClosed()
        }
        resizeWindows.append(controller)
        controller.prefill(maxWidth: maxWidth, maxHeight: maxHeight)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            self.presentWindow(controller.window)
        }
    }


    private func presentMenuPreview(at topLeftPoint: CGPoint, paths: [String]) {
        // 命令行里给的是“左上角为原点”的屏幕坐标（和截图工具一致），AppKit 用的是左下角原点。
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        let point = CGPoint(x: topLeftPoint.x, y: screenHeight - topLeftPoint.y)
        let urls = paths.map { URL(fileURLWithPath: $0) }
        let entries = MenuPlanner.entries(selection: urls, isContainer: urls.isEmpty,
                                          hidden: MenuPlanner.currentHiddenItems())
        let menu = NSMenu(title: "")
        for entry in entries {
            let item = NSMenuItem(title: localizedMenuTitle(entry.titleOverride ?? entry.item.titleKey),
                                  action: #selector(previewNoop(_:)), keyEquivalent: "")
            item.target = self
            item.image = menuIcon(for: entry.item)
            menu.addItem(item)
        }
        // 菜单跟踪循环要求 App 已激活、且屏幕上有窗口（哪怕不可见），否则 popUp 会立刻返回。
        NSApp.setActivationPolicy(.regular)
        let anchor = NSWindow(contentRect: NSRect(x: point.x, y: point.y, width: 1, height: 1),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        anchor.isOpaque = false
        anchor.backgroundColor = .clear
        anchor.alphaValue = 0
        anchor.level = .normal
        anchor.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            menu.popUp(positioning: nil, at: point, in: nil)
            anchor.orderOut(nil)
            NSApp.terminate(nil)
        }
    }

    @objc private func previewNoop(_ sender: Any?) {}

    // MARK: - 布局自检

    private func dumpUI(images: [String]) {
        let settings = SettingsWindowController()
        print("—— 设置窗口 ——")
        dump(settings.window)

        let resize = ResizeWindowController(paths: images)
        print("\n—— 修改图片尺寸窗口 ——")
        dump(resize.window)
        _ = resize
    }

    private func dump(_ window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        print("window: \(Int(window.frame.width))×\(Int(window.frame.height))  content: \(Int(window.contentView?.fittingSize.width ?? 0))×\(Int(window.contentView?.fittingSize.height ?? 0))")
        guard let content = window.contentView else { return }
        walk(content, depth: 1, window: window, bounds: content.bounds)
    }

    private func walk(_ view: NSView, depth: Int, window: NSWindow, bounds: NSRect) {
        let rect = view.convert(view.bounds, to: nil)
        var flags: [String] = []
        if view.frame.width <= 0 || view.frame.height <= 0 { flags.append("⚠️零尺寸") }
        if !bounds.insetBy(dx: -1, dy: -1).contains(rect) { flags.append("⚠️超出窗口") }
        var extra = ""
        if let field = view as? NSTextField {
            extra = "  \"\(field.stringValue.prefix(40).replacingOccurrences(of: "\n", with: " "))\""
        }
        if let button = view as? NSButton { extra = "  \"\(button.title)\"" }
        print(String(repeating: "  ", count: depth)
              + "\(type(of: view)) \(Int(view.frame.width))×\(Int(view.frame.height)) \(flags.joined(separator: " "))\(extra)")
        for subview in view.subviews { walk(subview, depth: depth + 1, window: window, bounds: bounds) }
    }

    // MARK: - 安全检查

    private enum SenderTrust {
        case signature   // 签名哈希与内置 appex 一致（最可靠）
        case processPath // 发送进程就是内置 appex 的可执行文件
        case untrusted
    }

    /// 任何 App、任何网页都能发 finderhelper:// 链接（网页会先问一句）。
    /// 打开一个目录可能会执行里面的东西（git 钩子、IDE 的 folder open 任务），
    /// 所以只接受“本 App 内置的那个扩展”发来的链接。
    /// 先用签名哈希比对；ad-hoc 签名环境下万一比不出来，退一步比对发送进程的可执行路径。
    private func senderTrust() -> SenderTrust {
        guard let extensionExecutable = Bundle.main.builtInPlugInsURL?
                .appendingPathComponent("FinderHelperExtension.appex/Contents/MacOS/FinderHelperExtension") else { return .untrusted }
        if signatureMatches(extensionExecutable) { return .signature }
        if senderExecutablePath() == extensionExecutable.resolvingSymlinksInPath().path { return .processPath }
        return .untrusted
    }

    private func signatureMatches(_ extensionExecutable: URL) -> Bool {
        guard let token = NSAppleEventManager.shared().currentAppleEvent?
                .attributeDescriptor(forKeyword: AEKeyword(keySenderAuditTokenAttr))?.data else { return false }
        var sender: SecCode?
        var bundled: SecStaticCode?
        var information: CFDictionary?
        var requirement: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: token] as CFDictionary, [], &sender) == errSecSuccess,
              let sender,
              SecStaticCodeCreateWithPath(extensionExecutable as CFURL, [], &bundled) == errSecSuccess,
              let bundled,
              SecCodeCopySigningInformation(bundled, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let cdhash = (information as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              SecRequirementCreateWithString("cdhash H\"\(cdhash.map { String(format: "%02x", $0) }.joined())\"" as CFString,
                                             [], &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecCodeCheckValidity(sender, [], requirement) == errSecSuccess
    }

    /// AppleEvent 的发送方 pid → 可执行文件路径。
    private func senderExecutablePath() -> String? {
        let senderPIDAttr = AEKeyword(0x73706964) // 'spid'
        guard let descriptor = NSAppleEventManager.shared().currentAppleEvent?
                .attributeDescriptor(forKeyword: senderPIDAttr) else { return nil }
        let data = descriptor.data
        guard data.count >= MemoryLayout<pid_t>.size else { return nil }
        var pid: pid_t = 0
        _ = withUnsafeMutableBytes(of: &pid) { data.copyBytes(to: $0) }
        guard pid > 0 else { return nil }
        if let url = NSRunningApplication(processIdentifier: pid)?.executableURL?.resolvingSymlinksInPath() {
            return url.path
        }
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer)).resolvingSymlinksInPath().path
    }

    // MARK: - 菜单栏

    private func makeMainMenu() -> NSMenu {
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 Finder Helper", action: #selector(showAbout(_:)), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Finder Helper", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")

        let main = NSMenu()
        for submenu in [appMenu, editMenu, windowMenu] {
            let item = NSMenuItem()
            item.submenu = submenu
            main.addItem(item)
        }
        return main
    }

    @objc private func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "Finder 右键菜单扩展：复制路径、修改图片尺寸、在 VS Code / PiWeb 中打开。"),
        ])
    }
}
