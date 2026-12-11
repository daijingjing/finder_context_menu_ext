import Cocoa

/// 修改图片尺寸的弹窗：填最大/最小宽高，按比例缩放，实时显示输出尺寸。
final class ResizeWindowController: NSObject, NSWindowDelegate, NSTextFieldDelegate {
    let window: NSWindow
    var onClose: (() -> Void)?

    private let paths: [String]
    private var urls: [URL] { paths.map { URL(fileURLWithPath: $0) } }

    private let maxWidthField = ResizeWindowController.makeField()
    private let maxHeightField = ResizeWindowController.makeField()
    private let minWidthField = ResizeWindowController.makeField()
    private let minHeightField = ResizeWindowController.makeField()
    private let presetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let previewLabel = NSTextField(wrappingLabelWithString: "")
    private let keepOriginalCheckbox = NSButton(checkboxWithTitle: "保留原图（另存为副本）", target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private let applyButton = NSButton(title: "开始处理", target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消", target: nil, action: nil)

    private let presets: [(title: String, size: Int?)] = [
        ("自定义", nil), ("长边 2048 px", 2048), ("长边 1920 px", 1920),
        ("长边 1280 px", 1280), ("长边 1024 px", 1024), ("长边 800 px", 800), ("长边 512 px", 512),
    ]

    init(paths: [String]) {
        self.paths = paths
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 486, height: 430),
                          styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "修改图片尺寸"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        buildUI()
        keepOriginalCheckbox.state = resizeKeepOriginal ? .on : .off
        updatePreview()
    }

    // MARK: - UI

    private static func makeField() -> NSTextField {
        let field = NSTextField(string: "")
        field.placeholderString = "不限"
        field.alignment = .right
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 72).isActive = true
        return field
    }

    private func caption(_ text: String, _ size: CGFloat = 12) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: size)
        label.textColor = .secondaryLabelColor
        return label
    }

    private func dimensionRow(_ leading: String, _ field: NSTextField, _ trailing: String, _ field2: NSTextField) -> NSStackView {
        let row = NSStackView(views: [caption(leading), field, caption("px"), NSView(), caption(trailing), field2, caption("px")])
        row.orientation = .horizontal
        row.spacing = 6
        row.alignment = .firstBaseline
        row.views[3].setContentHuggingPriority(.defaultLow, for: .horizontal)
        return row
    }

    private func buildUI() {
        let title = NSTextField(labelWithString: "按比例缩放 \(paths.count) 张图片")
        title.font = .systemFont(ofSize: 15, weight: .semibold)

        let subtitle = NSTextField(wrappingLabelWithString: "填写任意一个或多个限制即可，宽高始终按原图比例缩放；留空表示不限制。图片本来就在范围内时不会动它。")
        subtitle.font = .systemFont(ofSize: 11)
        subtitle.textColor = .secondaryLabelColor
        subtitle.preferredMaxLayoutWidth = 440

        for field in [maxWidthField, maxHeightField, minWidthField, minHeightField] { field.delegate = self }

        presetPopup.addItems(withTitles: presets.map(\.title))
        presetPopup.target = self
        presetPopup.action = #selector(presetChanged(_:))
        let presetRow = NSStackView(views: [caption("常用尺寸"), presetPopup, NSView()])
        presetRow.orientation = .horizontal
        presetRow.spacing = 8

        previewLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        previewLabel.textColor = .labelColor
        previewLabel.preferredMaxLayoutWidth = 440

        keepOriginalCheckbox.target = self
        keepOriginalCheckbox.action = #selector(keepOriginalChanged(_:))
        keepOriginalCheckbox.font = .systemFont(ofSize: 12)

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        cancelButton.target = self
        cancelButton.action = #selector(cancel(_:))
        cancelButton.keyEquivalent = "\u{1b}"
        applyButton.target = self
        applyButton.action = #selector(apply(_:))
        applyButton.keyEquivalent = "\r"
        applyButton.bezelStyle = .rounded

        let buttons = NSStackView(views: [statusLabel, spinner, NSView(), cancelButton, applyButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        buttons.views[2].setContentHuggingPriority(.defaultLow, for: .horizontal)

        let stack = NSStackView(views: [
            title,
            subtitle,
            NSBox.separator(),
            dimensionRow("最大宽度", maxWidthField, "最大高度", maxHeightField),
            dimensionRow("最小宽度", minWidthField, "最小高度", minHeightField),
            presetRow,
            NSBox.separator(),
            previewLabel,
            keepOriginalCheckbox,
            NSBox.separator(),
            buttons,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.setCustomSpacing(16, after: subtitle)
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
        // 分隔线、两行尺寸输入要跟着窗口铺满（垂直 stack 的 .leading 对齐不会自动拉伸）。
        for view in stack.views where view is NSBox || view is NSStackView {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }

        window.contentView = content
        content.layoutSubtreeIfNeeded()
        let fitting = content.fittingSize
        window.setContentSize(NSSize(width: max(480, fitting.width), height: max(320, fitting.height)))
        window.center()
    }

    /// 文档截图用：先把示例数值填好，方便看效果。
    func prefill(maxWidth: Int?, maxHeight: Int?) {
        if let maxWidth { maxWidthField.stringValue = "\(maxWidth)" }
        if let maxHeight { maxHeightField.stringValue = "\(maxHeight)" }
        updatePreview()
    }

    // MARK: - 交互

    private func number(from field: NSTextField) -> Int? {
        let text = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let value = Int(text), value > 0 else { return nil }
        return value
    }

    private func currentOptions() -> ResizeOptions {
        ResizeOptions(maxWidth: number(from: maxWidthField), maxHeight: number(from: maxHeightField),
                      minWidth: number(from: minWidthField), minHeight: number(from: minHeightField))
    }

    func controlTextDidChange(_ obj: Notification) {
        if let field = obj.object as? NSTextField {
            // 只留数字
            let digits = field.stringValue.filter(\.isNumber)
            if digits != field.stringValue { field.stringValue = digits }
        }
        presetPopup.selectItem(at: 0)
        updatePreview()
    }

    @objc private func presetChanged(_ sender: NSPopUpButton) {
        guard let size = presets[sender.indexOfSelectedItem].size else { return }
        maxWidthField.stringValue = "\(size)"
        maxHeightField.stringValue = "\(size)"
        updatePreview()
    }

    @objc private func keepOriginalChanged(_ sender: NSButton) {
        resizeKeepOriginal = sender.state == .on
    }

    private func updatePreview() {
        guard let firstURL = urls.first, let size = imagePixelSize(of: firstURL) else {
            previewLabel.stringValue = "读不出第一张图片的尺寸。"
            previewLabel.textColor = .systemRed
            return
        }
        let options = currentOptions()
        guard !options.isEmpty else {
            previewLabel.stringValue = "输出：（填写最大或最小尺寸后显示）"
            previewLabel.textColor = .secondaryLabelColor
            return
        }
        do {
            let plan = try makeResizePlan(source: size, options: options)
            let prefix = urls.count > 1 ? "第 1 张 " : ""
            let percent = Int((plan.scale * 100).rounded())
            var text = "\(prefix)输出：\(Int(plan.targetSize.width)) × \(Int(plan.targetSize.height)) px"
            text += "　原图 \(Int(size.width)) × \(Int(size.height))，缩放 \(percent)%"
            if plan.conflict {
                previewLabel.stringValue = text + "\n⚠️ 最小尺寸与最大尺寸冲突，将以最大尺寸为准。"
                previewLabel.textColor = .systemOrange
            } else {
                previewLabel.stringValue = text
                previewLabel.textColor = plan.changed ? .labelColor : .secondaryLabelColor
            }
        } catch {
            previewLabel.stringValue = error.localizedDescription
            previewLabel.textColor = .systemRed
        }
    }

    private func setRunning(_ running: Bool) {
        for field in [maxWidthField, maxHeightField, minWidthField, minHeightField] { field.isEnabled = !running }
        presetPopup.isEnabled = !running
        keepOriginalCheckbox.isEnabled = !running
        applyButton.isEnabled = !running
        cancelButton.isEnabled = !running
        if running { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
    }

    private func showStatus(_ text: String, isError: Bool = false) {
        statusLabel.stringValue = text
        statusLabel.textColor = isError ? .systemRed : .secondaryLabelColor
    }

    @objc private func cancel(_ sender: Any?) {
        window.close()
    }

    @objc private func apply(_ sender: Any?) {
        let options = currentOptions()
        guard !options.isEmpty else {
            showStatus("请至少填写一个宽度或高度", isError: true)
            return
        }
        guard let firstURL = urls.first, let firstSize = imagePixelSize(of: firstURL) else {
            showStatus("读不出第一张图片的尺寸", isError: true)
            return
        }
        if let plan = try? makeResizePlan(source: firstSize, options: options), plan.conflict {
            showStatus("最小尺寸与最大尺寸冲突，按最大尺寸处理", isError: true)
        } else {
            showStatus("")
        }

        setRunning(true)
        showStatus("准备中…")
        let keepOriginal = keepOriginalCheckbox.state == .on
        let paths = self.paths
        let total = paths.count

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var outputs: [URL] = []
            var skipped: [String] = []
            var failures: [String] = []
            for (index, path) in paths.enumerated() {
                let url = URL(fileURLWithPath: path)
                let name = url.lastPathComponent
                DispatchQueue.main.async { self?.showStatus("处理中 \(index + 1)/\(total)… \(name)") }
                do {
                    let result = try resizeImage(at: url, options: options, keepOriginal: keepOriginal)
                    if result.output == url { skipped.append(name) } else { outputs.append(result.output) }
                } catch {
                    failures.append("\(name)：\(error.localizedDescription)")
                }
            }
            DispatchQueue.main.async { self?.finish(outputs: outputs, skipped: skipped, failures: failures) }
        }
    }

    private func finish(outputs: [URL], skipped: [String], failures: [String]) {
        setRunning(false)
        if !failures.isEmpty {
            let alert = NSAlert()
            alert.messageText = outputs.isEmpty ? "处理失败" : "部分图片处理失败"
            alert.informativeText = failures.prefix(12).joined(separator: "\n")
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
        guard !outputs.isEmpty else {
            if !skipped.isEmpty {
                showStatus("共 \(skipped.count) 张图片已在目标范围内，未改动")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.window.close() }
            } else {
                window.close()
            }
            return
        }
        var summary = "完成：保存了 \(outputs.count) 张"
        if !skipped.isEmpty { summary += "，\(skipped.count) 张无需改动" }
        showStatus(summary)
        NSWorkspace.shared.activateFileViewerSelecting(outputs)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.window.close() }
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

extension NSBox {
    static func separator() -> NSBox {
        let box = NSBox()
        box.boxType = .separator
        return box
    }
}
