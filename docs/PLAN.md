# Finder Helper — 评估与计划

> 目标：在 Finder 中选中文件/文件夹 → 右键菜单里出现本 App 的附加功能。
> 本机环境：macOS 27.2.1 (arm64)、仅有 Command Line Tools（**没有 Xcode**）、系统语言 zh-Hans、PiWeb 已在 `127.0.0.1:12345` 运行。

---

## 1. 可行性评估（已实测，不是推测）

| 关键问题 | 结论 | 证据 |
|---|---|---|
| 能否在 Finder 右键菜单里加条目？ | ✅ 可以，用 **Finder Sync Extension**（`com.apple.FinderSync` 扩展点） | `/System/Library/Frameworks/FinderSync.framework` 存在，OneDrive 的 FinderSync.appex 已注册 |
| 没有 Xcode 能不能编译出 `.appex`？ | ✅ 可以，`swiftc -parse-as-library -Xlinker -e -Xlinker _NSExtensionMain` 手工组 bundle | 已用最小 spike 验证编译 + 签名 + 加载成功 |
| 没有开发者证书能不能被系统加载？ | ✅ 可以，**ad-hoc 签名**（`codesign -s -`）+ `pluginkit -a` / `-e use` | 实测：Finder 进程（pid 629）成功拉起了我们的扩展进程（pid 68804） |
| 扩展能不能把菜单铺到"所有文件夹"？ | ✅ `directoryURLs = ["/"]` + 各挂载卷 | 参考实现同配置；Finder 只对已注册目录显示菜单 |
| 扩展能不能直接读写任意文件？ | ❌ 不能（扩展**必须**沙盒化） | OneDrive 扩展的 entitlements 也是 app-sandbox |
| 扩展能不能写剪贴板 / 拉起别的 App？ | ✅ 可以（剪贴板可用；`NSWorkspace.open` 可用） | 参考实现就是在扩展里直接写 `NSPasteboard` |
| 图片处理放在哪跑？ | ✅ 放到**主程序**里跑，扩展只发一个 `finderhelper://` 链接 | 参考实现同架构；主程序不沙盒，可任意写文件 |
| macOS 26+ 上 FinderSync 是否已废弃？ | ⚠️ 未废弃，但 Tahoe 上有大量第三方反馈（Dropbox / Nextcloud 的角标、菜单丢失） | 本机实测可用；风险见 §3 |

**结论：方案可行，且本机已经跑通最关键的"扩展被 Finder 加载"这一关。**

### 为什么不采用其它方案

| 备选 | 否决理由 |
|---|---|
| Automator 快速操作 / Services | 只能出现在"服务 / 快速操作"二级子菜单，到不了右键菜单顶层，且不能动态按文件类型增删项 |
| Action Extension（Apple 的 `Add Functionality to Finder`） | 同样落在服务菜单，且必须由用户在"扩展"里勾选可见项 |
| 纯命令行 + 快捷键工具（如 Karabiner / Raycast） | 不是"右键菜单"，不符合需求 |
| 老式 `CFPlugin` / 注入 Finder | 已被系统封死，且不可签名 |

---

## 2. 架构（思路是否合理）

对"在 Finder 右键里做事"这件事，最稳的分工是 **瘦扩展 + 胖主程序**：

```
┌──────────────────────────────┐
│ Finder                       │
│  └─ FinderSyncExtensionHost  │
│      └─ FinderHelper.appex   │  ① 每次右键重建菜单（可按选中项动态增删）
│          · 判断选中项类型     │  ② 点击后：
│          · 复制路径 → 自己写剪贴板（毫秒级，不启动 App）
│          · 其它动作 → open("finderhelper://action?path=…&path=…")
└──────────────┬───────────────┘
               │ URL scheme
┌──────────────▼───────────────┐
│ Finder Helper.app（宿主程序） │  ③ 收到链接后干活，干完自动退出
│  · 修改图片尺寸（弹窗 + CoreGraphics 重采样 + 写文件）
│  · 在 VS Code 中打开
│  · 在 PiWeb 中打开（模板 URL 里替换 {path}）
│  · 设置窗口（菜单项开关 / PiWeb 地址 / 输出策略）
└──────────────────────────────┘
```

为什么这样切：

1. **沙盒限制**：扩展必须沙盒，不能往 `~/Pictures` 写文件。主程序不沙盒，随便写。
2. **性能**：复制路径是最常用操作，放在扩展里做，**不启动 App**，无延迟。
3. **可配置**：扩展通过 `temporary-exception.shared-preference.read-only` 读取主程序写的 `UserDefaults`（域 `local.finderhelper`），设置界面改了立刻生效（扩展每次右键都重读）。
4. **安全**：主程序只接受"由本 App 内置扩展签名发出的"链接（比对 cdhash），避免网页/其它程序用 `finderhelper://` 触发打开任意目录。

### 菜单内容（动态）

| 选中情况 | 菜单项 |
|---|---|
| 选中 ≥1 项 | **复制路径**（每行一个，写剪贴板） |
| 选中的**全部**是图片（≤200 项） | **修改图片尺寸…** |
| 选中**恰好 1 项** | **在 VS Code 中打开**（文件或文件夹都行） |
| 选中**恰好 1 项** | **在 PiWeb 中打开**（是文件夹就打开它，是文件就打开它所在目录） |
| 右键空白处（没有选中） | 以上后三项，作用于"当前文件夹" |

图片识别纯靠扩展名 → `UTType.conforms(to: .image)`，不做磁盘 I/O（右键必须快）。

### 图片尺寸逻辑（按比例）

输入：最大宽/高、最小宽/高（都可留空）。按比例求单一缩放系数 `s`：

```
sMax = min(最大宽/W, 最大高/H)     // 没填则不限制
sMin = max(最小宽/W, 最小高/H)     // 没填则不限制
s    = clamp(1.0, sMin, sMax)     // 默认保持原样，超出才缩/放
输出 = round(W*s) × round(H*s)
```

- 图片本来就在范围内 → 不缩放（不会无端放大）。
- 只有最小尺寸且图片更小 → 等比放大。
- 最小/最大互相矛盾 → 以最大限制为准，界面上给红字提示。
- 输出默认**另存副本** `原名-1600x1067.ext`（不覆盖原图，可在设置里改成覆盖）。
- 用 CoreGraphics：`CGImageSourceCreateThumbnailAtIndex`(+`WithTransform` 处理 EXIF 旋转) → 精确尺寸重绘（`interpolationQuality = .high`）→ `CGImageDestination` 写回原格式（JPEG 质量 0.9，保留 EXIF/DPI，方向归一化为 1）。

---

## 3. 风险与对策

| 风险 | 影响 | 对策 |
|---|---|---|
| macOS 26+ 上 FinderSync 有第三方反馈"菜单不出现/扩展不加载" | 功能全废 | 已在本机实测通过；提供 `finder-helper doctor` 一键体检；备选方案见下 |
| ad-hoc 签名 → 每次重装系统可能重新要权限/重新勾选 | 需要手动开一次 | 安装脚本自动 `pluginkit -e use` 并回读校验；README 写清"系统设置 → 通用 → 登录项与扩展 → 访达扩展" |
| 扩展沙盒读不到设置 | 开关不生效 | 用 `shared-preference.read-only` 例外（本机自用可接受，上架 App Store 才需要换 App Group + 开发者证书） |
| 扩展被 Finder 起两份（菜单项重复显示） | 观感 bug | 安装脚本按参考实现的做法：pkill 旧进程后校验 `launchctl print pid/Finder` 里只有 1 份 |
| PiWeb 没启动 | 打开是空白页 | 主程序先探测端口，失败时弹提示并提供"仍然打开"选项 |
| 图片写文件没权限（如只读卷/受保护目录） | 单张失败 | 逐张容错，失败清单汇总弹窗，成功的照常写入 |
| 系统语言非中文 | 菜单显示英文 | `en.lproj` + `zh-Hans.lproj` 两套 `Localizable.strings` |

**备选方案（若 FinderSync 在本机后续挂掉）**：把同样的动作改成 Services/快速操作（`NSServices` + `NSSendFileTypes`），菜单项落到"快速操作"子菜单，其它逻辑 100% 复用（都走同一个 `finderhelper://` 入口），无需重写。

---

## 4. 实施计划

**阶段 0 — 骨架（已完成验证）**
- [x] 环境勘察、FinderSync spike、ad-hoc 签名 + pluginkit 加载验证

**阶段 1 — 工程与构建**
- [x] 目录结构 / `Makefile` / `FinderHelper.xcodeproj`（App + Finder Sync 扩展两个 target）+ `scripts/build.sh`
      （xcodebuild，自动寻找 Xcode；另有 `build-swiftc.sh` 兜底）、ad-hoc 签名
- [ ] `scripts/install.sh`、`scripts/uninstall.sh`、`scripts/finder-helper`（enable/disable/reload/status/doctor）

**阶段 2 — 共享层**
- [ ] `Settings.swift`（UserDefaults 域、菜单项开关、PiWeb 模板、输出策略）
- [ ] `HelperLink.swift`（`finderhelper://` 编解码）
- [ ] `ImageResizer.swift`（尺寸算法 + CoreGraphics 重采样），带单元测试

**阶段 3 — 扩展**
- [ ] `FinderSync.swift`：`directoryURLs` 覆盖全盘/外接卷；`menu(for:)` 动态构建；复制路径直接写剪贴板；其余动作发链接

**阶段 4 — 主程序**
- [ ] `main.swift` / `AppDelegate.swift`：URL 分发 + 发送方校验 + 干完自动退出
- [ ] `Actions.swift`：复制路径 / VS Code / PiWeb（含端口探测）
- [ ] `ResizeWindow.swift`：目标尺寸弹窗（最大/最小宽高、实时输出尺寸预览、保留原图/覆盖、批量）
- [ ] `SettingsWindow.swift`：菜单项开关、PiWeb 地址模板、VS Code 选择、输出策略、扩展状态

**阶段 5 — 验证**
- [ ] `make test`：尺寸算法 + 真实图片缩放的自动化测试
- [ ] 无界面端到端：`--url` 钩子跑 copy-path / vscode / piweb
- [ ] 交互验证：真实右键（需要你点一下，脚本无法可靠模拟右键）
- [ ] `finder-helper doctor` 输出体检报告
- [ ] README：安装、启用、卸载、常见问题

**验收标准**
1. 选中 1~N 个文件 → 右键 → 复制路径 → 剪贴板为每行一个绝对路径。
2. 选中图片 → 修改图片尺寸… → 填最大 1200 → 预览显示 `1200 × 800` → 处理后原图旁出现 `xxx-1200x800.png`，原图不被改。
3. 选中 1 个文件夹 → 在 VS Code 中打开 → VS Code 窗口以该文件夹打开。
4. 选中 1 个文件夹 → 在 PiWeb 中打开 → 浏览器打开 `http://127.0.0.1:12345/?cwd=<路径>`。
5. 设置窗口关掉某一项 → 右键菜单里立刻消失（无需重启 Finder）。

---

## 5. 交付物

```
helper_app/
├── FinderHelper.xcodeproj/   # Xcode 工程：App + Finder Sync 扩展
├── Makefile                  # build / build-swiftc / install / uninstall / test / doctor
├── README.md                 # 安装使用说明
├── docs/PLAN.md              # 本文
├── Resources/                # 两套 Info.plist、entitlements、本地化
├── Sources/Shared/           # 设置、链接、图片缩放（扩展与主程序共用）
├── Sources/FinderHelperExtension/
├── Sources/FinderHelper/
├── scripts/                  # build.sh（xcodebuild）/ build-swiftc.sh / install / uninstall / finder-helper
└── Tests/                    # 缩放算法测试
```

签名策略：**ad-hoc（`-`）**。要分发给别人的话，换成 Developer ID 证书 + 公证即可，构建脚本加一个 `CODESIGN_ID` 变量就够了。

### 构建方式的变更（实施后调整）

最初的计划是绕开 Xcode（`swiftc` 手工拼 `.appex`），因为当初 `xcode-select` 指向的是 Command Line Tools。
后来发现本机其实装了 `/Applications/Xcode.app`（27.2），只是没被选中——于是改成标准 Xcode 工程：
`xcodebuild -scheme FinderHelper`，构建脚本自动按 `$DEVELOPER_DIR` → `xcode-select -p` →
`/Applications/Xcode*.app` → Spotlight 的顺序找 Xcode，全程不需要 `sudo`。
`scripts/build-swiftc.sh` 保留为无 Xcode 环境的兜底，产物与 Xcode 构建一致。

---

## 6. 执行记录（实测结果）

环境：macOS 27.2.1 / arm64 / 仅 Command Line Tools / 无开发者证书（ad-hoc 签名）/

| 验证项 | 结果 | 手段 |
|---|---|---|
| 扩展被 Finder 加载 | ✅ | `pluginkit -m -p com.apple.FinderSync` 显示 `+`；`launchctl print pid/Finder` 里能看到扩展实例 |
| 扩展运行份数 | ✅ 1 份 | 安装脚本自动收敛（避免菜单项重复） |
| 扩展沙盒 + 只读设置 | ✅ | `codesign -d --entitlements` 检查 |
| 扩展能写剪贴板 | ✅ | 自检往命名剪贴板写值，`pbpaste -p finderhelper-selftest` 读回一致 |
| 扩展 → 主程序链路（含发送方校验） | ✅ | 自检让扩展发真实 `finderhelper://` 链接，主程序写入的剪贴板值被读回 |
| 外部伪造链接被拒 | ✅ | 从终端 `open finderhelper://…` → 日志出现「不是本扩展发来的」且无动作 |
| 缩放算法 + 真实 PNG/JPEG | ✅ 23 项 | `make test` |
| 菜单项增删逻辑 | ✅ 12 项 | `make test`（覆盖图片多选、混选、文件夹、空白处、全关等） |
| 两个窗口 autolayout | ✅ | `--ui-dump` 打印每个控件尺寸，无零尺寸/超出窗口 |
| 中文菜单文案 | ✅ | 显式取 `zh-Hans.lproj` 验证输出「复制路径 / 修改图片尺寸… / 在 VS Code 中打开 / 在 PiWeb 中打开」 |
| 真实右键弹出菜单 | ⏳ 待人工确认 | 需要人点一下（脚本无法可靠模拟右键） |

### 实施中与计划不同的地方

1. **菜单文案不走 `NSLocalizedString` 的默认解析**：扩展是被 Finder 拉起的子进程，`NSBundle`
   在“非主 bundle”上挑语言会退回英文（实测确认），所以改成按 `Locale.preferredLanguages` 显式取 lproj。
2. **发送方校验做了两层**：先比签名哈希（cdhash），再比发送进程可执行路径。
   ad-hoc 签名环境下签名比对不一定拿得到 audit token，第二层保证不会“全盘拒绝”。
3. **加了自检通道**（`SelfTestPath` 偏好 + `--ui-dump` 参数）：让“扩展 → 主程序”和窗口布局
   在没有人工点击的情况下也能验证，以后 macOS 升级后可直接跑 `make doctor` 回归。
4. **图片已在目标范围内时不写文件**：直接返回原路径，界面提示“无需改动”，避免产生一堆多余副本。

### 已知限制

- ad-hoc 签名：系统大版本升级后可能需要在「访达扩展」里重新勾选一次；正式分发需换 Developer ID + 公证。
- 菜单只出现在 Finder（以及别的 App 的打开/保存面板）里，这是 Finder Sync 的系统边界。
- 图片识别人靠扩展名（不碰磁盘，保证右键秒出）；没有扩展名的图片文件不会出现缩放入口。
- 扩展监控 `/` 与所有挂载卷；个别只读/网络卷 Finder 可能不显示扩展菜单。
