import Foundation

/// 设置写在主程序的 preferences（域 local.finderhelper）。
/// 主程序（不沙盒）用 .standard；扩展（沙盒）用 suiteName 读同一份，
/// 依赖 Resources/Extension.entitlements 里的 temporary-exception.shared-preference.read-only。
let settingsDomain = "local.finderhelper"

let settings: UserDefaults = Bundle.main.bundleIdentifier == settingsDomain
    ? .standard
    : UserDefaults(suiteName: settingsDomain)!

/// 右键菜单里的四个功能。id 同时用于设置里的隐藏标记。
enum MenuItem: String, CaseIterable {
    case copyPath = "copy-path"
    case resizeImage = "resize-image"
    case openVSCode = "open-vscode"
    case openPiWeb = "open-piweb"

    var titleKey: String {
        switch self {
        case .copyPath: return "Copy Path"
        case .resizeImage: return "Resize Image…"
        case .openVSCode: return "Open in VS Code"
        case .openPiWeb: return "Open in PiWeb"
        }
    }

    var title: String { NSLocalizedString(titleKey, comment: "") }

    var symbol: String {
        switch self {
        case .copyPath: return "doc.on.doc"
        case .resizeImage: return "arrow.up.left.and.arrow.down.right"
        case .openVSCode: return "chevron.left.forwardslash.chevron.right"
        case .openPiWeb: return "globe"
        }
    }

    var isHidden: Bool { settings.object(forKey: "Hide.\(rawValue)") as? Bool ?? false }

    func setHidden(_ hidden: Bool) {
        if hidden { settings.set(true, forKey: "Hide.\(rawValue)") }
        else { settings.removeObject(forKey: "Hide.\(rawValue)") }
    }

    /// 至少列出这些项用的说明，主程序设置窗口里显示。
    var summary: String {
        switch self {
        case .copyPath: return "把选中项的绝对路径复制到剪贴板，每行一个。"
        case .resizeImage: return "选中图片时出现，弹窗填写最大/最小宽高，按比例缩放。"
        case .openVSCode: return "选中单个文件或文件夹时出现。"
        case .openPiWeb: return "选中单个文件或文件夹时出现（文件则打开它所在的目录）。"
        }
    }
}

// MARK: - PiWeb

let defaultPiWebTemplate = "http://127.0.0.1:12345/?cwd={path}"

/// 模板里的 {path} 会被替换成 URL 编码后的绝对路径；没写 {path} 时追加到末尾。
var piWebTemplate: String {
    get { settings.string(forKey: "PiWebTemplate") ?? defaultPiWebTemplate }
    set {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == defaultPiWebTemplate {
            settings.removeObject(forKey: "PiWebTemplate")
        } else {
            settings.set(trimmed, forKey: "PiWebTemplate")
        }
    }
}

/// 用 PiWeb 模板拼出要打开的网址。
func piWebURL(forDirectory path: String) -> URL? {
    let encoded = path.addingPercentEncoding(withAllowedCharacters: .piWebPathAllowed) ?? path
    let template = piWebTemplate
    let filled = template.contains("{path}")
        ? template.replacingOccurrences(of: "{path}", with: encoded)
        : template + encoded
    return URL(string: filled)
}

extension CharacterSet {
    /// RFC 3986 里 query 段允许的字符：unreserved + "/"，这样路径看起来还是可读的。
    static let piWebPathAllowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~/")
}

// MARK: - VS Code

let defaultVSCodeBundleID = "com.microsoft.VSCode"

var vscodeBundleID: String {
    get { settings.string(forKey: "VSCodeBundleID") ?? defaultVSCodeBundleID }
    set {
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == defaultVSCodeBundleID {
            settings.removeObject(forKey: "VSCodeBundleID")
        } else {
            settings.set(trimmed, forKey: "VSCodeBundleID")
        }
    }
}

// MARK: - 缩放输出策略

/// true：保留原图，另存为“原名-1600x1067.ext”。false：覆盖原图（写临时文件后原子替换）。
var resizeKeepOriginal: Bool {
    get { settings.object(forKey: "ResizeKeepOriginal") as? Bool ?? true }
    set {
        if newValue { settings.removeObject(forKey: "ResizeKeepOriginal") }
        else { settings.set(false, forKey: "ResizeKeepOriginal") }
    }
}

// MARK: - 文案

/// 菜单标题的本地化。
/// 不直接用 NSLocalizedString：扩展是被 Finder 拉起的子进程，NSBundle 在“非主 bundle”上
/// 挑语言时会跟着主进程的可用语言走，容易退回英文（中文系统上菜单变英文）。
/// 这里按系统首选语言显式取 lproj，结果稳定。
func localizedMenuTitle(_ key: String) -> String {
    let preferred = Locale.preferredLanguages.first ?? "en"
    let table = preferred.hasPrefix("zh") ? "zh-Hans" : "en"
    // 扩展进程的 Bundle.main 是 appex 本身；万一取不到，再从宿主 App 的 PlugIns 里找。
    let candidates: [Bundle?] = [Bundle.main,
                                 Bundle.main.builtInPlugInsURL.flatMap { Bundle(url: $0) }]
    for bundle in candidates.compactMap({ $0 }) {
        guard let path = bundle.path(forResource: table, ofType: "lproj"),
              let localized = Bundle(path: path) else { continue }
        return localized.localizedString(forKey: key, value: key, table: nil)
    }
    return NSLocalizedString(key, comment: "")
}
