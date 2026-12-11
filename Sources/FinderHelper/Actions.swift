import Cocoa

/// 主程序负责的真正动作：主程序不在沙盒里，可以随便写文件、拉起别的 App。
enum Actions {

    // MARK: - 复制路径

    static func copyPaths(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
    }

    // MARK: - VS Code

    static func openInVSCode(_ paths: [String]) {
        let urls = paths.map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !urls.isEmpty else {
            alert("找不到选中的项目", "它可能已经被删除或移动了。")
            NSApp.terminate(nil)
            return
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: vscodeBundleID) else {
            alert("找不到 VS Code", "没有找到 bundle id 为 \(vscodeBundleID) 的应用。\n可以在设置里指定别的编辑器。")
            NSApp.terminate(nil)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: configuration) { _, error in
            DispatchQueue.main.async {
                if let error {
                    alert("打开 VS Code 失败", error.localizedDescription)
                }
                NSApp.terminate(nil)
            }
        }
        terminateIfStillAlive(after: 10)
    }

    // MARK: - PiWeb

    static func openInPiWeb(_ paths: [String]) {
        let directories = paths.map(directoryPath(for:))
        guard !directories.isEmpty else {
            alert("找不到选中的项目", "它可能已经被删除或移动了。")
            NSApp.terminate(nil)
            return
        }
        let urls = directories.compactMap(piWebURL(forDirectory:))
        guard urls.count == directories.count else {
            alert("PiWeb 地址无效", "设置里的模板拼不出合法的网址：\n\(piWebTemplate)")
            NSApp.terminate(nil)
            return
        }

        if let first = urls.first, !serverReachable(first) {
            let ask = NSAlert()
            ask.messageText = "PiWeb 好像没有启动"
            ask.informativeText = "\(first.host ?? "127.0.0.1") 没有响应。仍然要打开这个网址吗？"
            ask.addButton(withTitle: "仍然打开")
            ask.addButton(withTitle: "取消")
            if ask.runModal() != .alertFirstButtonReturn {
                NSApp.terminate(nil)
                return
            }
        }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        var remaining = urls.count
        for url in urls {
            NSWorkspace.shared.open(url, configuration: configuration) { _, _ in
                DispatchQueue.main.async {
                    remaining -= 1
                    if remaining == 0 { NSApp.terminate(nil) }
                }
            }
        }
        terminateIfStillAlive(after: 10)
    }

    /// 文件 → 它所在的目录；文件夹 → 它自己。
    static func directoryPath(for path: String) -> String {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
            return path
        }
        return (path as NSString).deletingLastPathComponent
    }

    /// 快速探一下服务在不在，别让用户对着空白页发呆。
    private static func serverReachable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return true }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 1.0
        let semaphore = DispatchSemaphore(value: 0)
        var reachable = false
        let task = URLSession.shared.dataTask(with: request) { _, response, _ in
            reachable = (response as? HTTPURLResponse) != nil
            semaphore.signal()
        }
        task.resume()
        _ = semaphore.wait(timeout: .now() + 1.4)
        task.cancel()
        return reachable
    }

    // MARK: - 通用

    static func alert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "好")
        alert.runModal()
    }

    /// NSWorkspace 的 completion 万一没回来，也别让后台进程挂着。
    private static func terminateIfStillAlive(after seconds: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            NSApp.terminate(nil)
        }
    }
}
