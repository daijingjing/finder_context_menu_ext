import Foundation

/// 一条菜单项（只描述“该有什么”，不碰 AppKit），方便单测。
struct MenuEntry: Equatable {
    let item: MenuItem
    let titleOverride: String?

    init(_ item: MenuItem, titleOverride: String? = nil) {
        self.item = item
        self.titleOverride = titleOverride
    }
}

/// 右键菜单该长什么样，纯计算。
/// 这是整个 App 里最容易被 macOS 行为变化影响的一段逻辑，所以单独拿出来测。
enum MenuPlanner {

    static func currentHiddenItems() -> Set<MenuItem> {
        Set(MenuItem.allCases.filter { $0.isHidden })
    }

    /// - Parameters:
    ///   - selection: Finder 当前选中的项目（空 = 在空白处右键）
    ///   - isContainer: 右键的是文件夹空白处
    ///   - hidden: 设置里被关掉的项
    static func entries(selection: [URL], isContainer: Bool, hidden: Set<MenuItem>) -> [MenuEntry] {
        guard !selection.isEmpty else {
            guard isContainer else { return [] }
            var entries: [MenuEntry] = []
            if !hidden.contains(.copyPath) {
                entries.append(MenuEntry(.copyPath, titleOverride: "Copy Folder Path"))
            }
            if !hidden.contains(.openVSCode) { entries.append(MenuEntry(.openVSCode)) }
            if !hidden.contains(.openPiWeb) { entries.append(MenuEntry(.openPiWeb)) }
            return entries
        }

        var entries: [MenuEntry] = []
        if !hidden.contains(.copyPath) { entries.append(MenuEntry(.copyPath)) }
        // 只有选中的全都是图片才给缩放入口，避免把视频、文档混进来。
        if !hidden.contains(.resizeImage), allImages(selection) { entries.append(MenuEntry(.resizeImage)) }
        // “在 … 中打开”只对单个项目有意义。
        if selection.count == 1 {
            if !hidden.contains(.openVSCode) { entries.append(MenuEntry(.openVSCode)) }
            if !hidden.contains(.openPiWeb) { entries.append(MenuEntry(.openPiWeb)) }
        }
        return entries
    }

    /// 纯字符串判断，不碰磁盘：右键菜单必须立刻出来。
    /// 选太多项时放弃判断（复制路径照旧可用），避免卡住 Finder。
    static func allImages(_ urls: [URL]) -> Bool {
        guard !urls.isEmpty, urls.count <= 200 else { return false }
        return urls.allSatisfy { isImageFile($0) }
    }
}
