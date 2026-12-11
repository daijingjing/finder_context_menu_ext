import Foundation

/// 扩展 → 主程序 的唯一通道：finderhelper://<action>?path=<绝对路径>&path=<绝对路径>
/// 扩展是沙盒的，写文件、拉起别的 App 都交给主程序做。
enum HelperAction: String {
    case copyPath = "copy-path"
    case resizeImage = "resize-image"
    case openVSCode = "open-vscode"
    case openPiWeb = "open-piweb"
    case settings = "settings"
}

let helperScheme = "finderhelper"

struct HelperRequest {
    let action: HelperAction
    let paths: [String]
}

func makeHelperURL(_ action: HelperAction, paths: [String] = []) -> URL? {
    var components = URLComponents()
    components.scheme = helperScheme
    components.host = action.rawValue
    if !paths.isEmpty {
        components.queryItems = paths.map { URLQueryItem(name: "path", value: $0) }
    }
    return components.url
}

func parseHelperURL(_ url: URL) -> HelperRequest? {
    guard url.scheme?.lowercased() == helperScheme,
          let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
          let host = components.host?.lowercased(),
          let action = HelperAction(rawValue: host) else { return nil }
    let paths = (components.queryItems ?? [])
        .filter { $0.name == "path" }
        .compactMap { $0.value }
        .filter { !$0.isEmpty }
    return HelperRequest(action: action, paths: paths)
}

/// 主程序启动参数里的 --url 钩子（只给本机脚本/测试用，绕过“来自扩展”的校验）。
func cliURLArgument() -> URL? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: "--url"), args.indices.contains(i + 1) else { return nil }
    return URL(string: args[i + 1])
}
