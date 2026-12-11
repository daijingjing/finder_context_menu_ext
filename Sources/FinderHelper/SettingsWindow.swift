import Cocoa

/// 主程序的设置窗口：开关右键菜单项、PiWeb 地址模板、编辑器、缩放输出策略、扩展状态。
final class SettingsWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    let window: NSWindow
    var onClose: (() -> Void)?

    private var checkboxes: [MenuItem: NSButton] = [:]
    private let piWebField = NSTextField()
    private let vscodeLabel = NSTextField(wrappingLabelWithString: "")
    private let extensionLabel = NSTextField(labelWithString: "")
    private let keepOriginalCheckbox = NSButton(checkboxWithTitle: "保留原图，另存为「原名-1600x1067.ext」", target: nil, action: nil)

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 700),
                          styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Finder Helper 设置"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        buildUI()
        refresh()
    }

    // MARK: - UI

    private func heading(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 12, weight: .semibold)
        return label
    }

    private func body(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 460
        return label
    }

    private func section(_ title: String, _ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: [heading(title)] + views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.setCustomSpacing(8, after: stack.views[0])
        return stack
    }

    private func buildUI() {
        let title = NSTextField(labelWithString: "Finder Helper")
        title.font = .systemFont(ofSize: 17, weight: .bold)

        // 右键菜单项
        var itemViews: [NSView] = []
        for (index, item) in MenuItem.allCases.enumerated() {
            let box = NSButton(checkboxWithTitle: item.title, target: self, action: #selector(toggleItem(_:)))
            box.tag = index
            box.font = .systemFont(ofSize: 12)
            checkboxes[item] = box
            itemViews.append(box)
            itemViews.append(body("    " + item.summary))
        }

        // PiWeb
        piWebField.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        piWebField.translatesAutoresizingMaskIntoConstraints = false
        piWebField.delegate = self
        piWebField.widthAnchor.constraint(equalToConstant: 460).isActive = true
        let resetPiWeb = NSButton(title: "恢复默认", target: self, action: #selector(resetPiWeb(_:)))
        resetPiWeb.bezelStyle = .inline
        resetPiWeb.controlSize = .small
        let piWebRow = NSStackView(views: [piWebField, resetPiWeb, NSView()])
        piWebRow.orientation = .horizontal
        piWebRow.spacing = 8

        // VS Code
        vscodeLabel.preferredMaxLayoutWidth = 320
        vscodeLabel.font = .systemFont(ofSize: 11)
        let chooseEditor = NSButton(title: "选择应用…", target: self, action: #selector(chooseEditor(_:)))
        chooseEditor.bezelStyle = .rounded
        chooseEditor.controlSize = .small
        let editorRow = NSStackView(views: [vscodeLabel, chooseEditor, NSView()])
        editorRow.orientation = .horizontal
        editorRow.spacing = 10
        editorRow.alignment = .centerY

        // 缩放
        keepOriginalCheckbox.target = self
        keepOriginalCheckbox.action = #selector(keepOriginalToggled(_:))
        keepOriginalCheckbox.font = .systemFont(ofSize: 12)

        // 扩展状态
        extensionLabel.font = .systemFont(ofSize: 12, weight: .medium)
        let reload = NSButton(title: "重新加载扩展", target: self, action: #selector(reloadExtension(_:)))
        reload.bezelStyle = .rounded
        reload.controlSize = .small
        let openSettings = NSButton(title: "打开系统设置", target: self, action: #selector(openExtensionSettings(_:)))
        openSettings.bezelStyle = .rounded
        openSettings.controlSize = .small
        let statusRow = NSStackView(views: [extensionLabel, NSView(), reload, openSettings])
        statusRow.orientation = .horizontal
        statusRow.spacing = 8

        let close = NSButton(title: "关闭", target: self, action: #selector(closeWindow(_:)))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\r"
        let bottom = NSStackView(views: [NSView(), close])
        bottom.orientation = .horizontal

        let stack = NSStackView(views: [
            title,
            body("在 Finder 里选中文件或文件夹后右键，这些功能就出现在菜单里。改动立即生效，不用重启 Finder。"),
            NSBox.separator(),
            section("右键菜单", itemViews),
            NSBox.separator(),
            section("在 PiWeb 中打开", [body("{path} 会被替换成 URL 编码后的绝对路径。"), piWebRow]),
            NSBox.separator(),
            section("在 VS Code 中打开", [editorRow]),
            NSBox.separator(),
            section("修改图片尺寸", [keepOriginalCheckbox]),
            NSBox.separator(),
            section("访达扩展状态", [statusRow, body("如果显示未启用：系统设置 → 通用 → 登录项与扩展 → 访达扩展，勾选 Finder Helper。")]),
            bottom,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in stack.views { view.translatesAutoresizingMaskIntoConstraints = false }

        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        ])
        for view in stack.views where view is NSBox || view is NSStackView || view is NSTextField {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }

        window.contentView = content
        content.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        window.setContentSize(NSSize(width: max(480, fitting.width), height: max(360, fitting.height)))
        window.center()
    }

    // MARK: - 状态

    private func refresh() {
        for (item, box) in checkboxes { box.state = item.isHidden ? .off : .on }
        piWebField.stringValue = piWebTemplate
        keepOriginalCheckbox.state = resizeKeepOriginal ? .on : .off

        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: vscodeBundleID) {
            let name = url.deletingPathExtension().lastPathComponent
            vscodeLabel.stringValue = "当前：\(name)（\(vscodeBundleID)）"
            vscodeLabel.textColor = .labelColor
        } else {
            vscodeLabel.stringValue = "没找到 \(vscodeBundleID)，可能没装 VS Code。"
            vscodeLabel.textColor = .systemOrange
        }

        let enabled = isExtensionEnabled()
        extensionLabel.stringValue = enabled ? "● 已启用" : "● 未启用"
        extensionLabel.textColor = enabled ? .systemGreen : .systemOrange
    }

    private func isExtensionEnabled() -> Bool {
        let output = run("/usr/bin/pluginkit", ["-m", "-p", "com.apple.FinderSync"])
        return output.split(separator: "\n").contains { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("+") && line.contains("local.finderhelper.extension")
        }
    }

    // MARK: - 动作

    @objc private func toggleItem(_ sender: NSButton) {
        guard MenuItem.allCases.indices.contains(sender.tag) else { return }
        MenuItem.allCases[sender.tag].setHidden(sender.state == .off)
    }

    @objc private func keepOriginalToggled(_ sender: NSButton) {
        resizeKeepOriginal = sender.state == .on
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        guard obj.object as? NSTextField === piWebField else { return }
        piWebTemplate = piWebField.stringValue
        piWebField.stringValue = piWebTemplate
    }

    @objc private func resetPiWeb(_ sender: Any?) {
        piWebTemplate = defaultPiWebTemplate
        piWebField.stringValue = piWebTemplate
    }

    @objc private func chooseEditor(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.message = "选择用来「在 … 中打开」的应用"
        panel.prompt = "选择"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url,
              let identifier = Bundle(url: url)?.bundleIdentifier else { return }
        vscodeBundleID = identifier
        refresh()
    }

    @objc private func reloadExtension(_ sender: Any?) {
        run("/usr/bin/pkill", ["-f", "FinderHelperExtension.appex"])
        run("/usr/bin/pluginkit", ["-e", "use", "-i", "local.finderhelper.extension"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.refresh() }
    }

    @objc private func openExtensionSettings(_ sender: Any?) {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        let urlString = major >= 15
            ? "x-apple.systempreferences:com.apple.LoginItems-Settings.extension?extensionPointIdentifier=com.apple.FinderSync"
            : "x-apple.systempreferences:com.apple.ExtensionsPreferences?extensionPointIdentifier=com.apple.FinderSync"
        if let url = URL(string: urlString) { NSWorkspace.shared.open(url) }
    }

    @objc private func closeWindow(_ sender: Any?) {
        window.close()
    }

    // MARK: - 小工具

    @discardableResult
    private func run(_ path: String, _ arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do { try process.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}
