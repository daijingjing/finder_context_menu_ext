import Cocoa

// 主程序入口。
// 平时以 .accessory 身份运行（没有 Dock 图标、没有菜单栏）；需要窗口时 AppDelegate
// 会把激活策略切到 .regular，窗口关掉就退出，不留常驻进程。
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
