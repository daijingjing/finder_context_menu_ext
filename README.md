# Finder Helper

给 macOS 访达（Finder）右键菜单加四件事：

| 菜单项 | 出现条件 | 行为 |
|---|---|---|
| **复制路径** | 选中任意文件/文件夹 | 每个绝对路径一行，直接进剪贴板（不启动 App，毫秒级） |
| **修改图片尺寸…** | 选中的全部是图片 | 弹窗填最大/最小宽高，**按原比例**缩放，实时预览输出尺寸；默认另存副本，不覆盖原图 |
| **在 VS Code 中打开** | 选中单个文件或文件夹 | 用 VS Code 打开它（可在设置里换成别的编辑器） |
| **在 PiWeb 中打开** | 选中单个文件或文件夹 | 打开 `http://127.0.0.1:12345/?cwd=<目录>`（模板可改；选中的是文件就打开它所在目录） |

在文件夹空白处右键，后三项作用于「当前文件夹」（复制项变成「复制当前文件夹路径」）。

## 界面

**右键菜单**（选中一张图片时；在文件夹空白处右键则是另一组作用于当前文件夹的项）：

![Finder 右键菜单里新增的四项](docs/images/menu.png)

<sub>四项菜单由扩展在每次右键时实时生成；Finder 自己的菜单项（打开、拷贝、移到废纸篓…）排在上面。</sub>

**修改图片尺寸**：填任意一个或多个限制，实时显示输出尺寸和缩放比例：

![修改图片尺寸](docs/images/resize.png)

**设置**：菜单项开关、PiWeb 地址模板、编辑器、缩放输出策略、扩展状态：

<img src="docs/images/settings.png" width="520" alt="Finder Helper 设置">

<sub>截图取自 macOS 27.2（浅色外观）。</sub>

---


菜单项可以在设置窗口里逐个关掉；所有改动**立即生效**，不用重启 Finder。

---

## 安装

```bash
cd /path/to/helper_app        # 换成你本地的项目目录
make install
```

脚本会用 **Xcode** 构建（工程在 `FinderHelper.xcodeproj`，Release 配置）、ad-hoc 签名、复制到
`~/Applications/Finder Helper.app`，并注册启用访达扩展。

Xcode 是**自动寻找**的，不需要 `sudo xcode-select`：依次看 `$DEVELOPER_DIR` → `xcode-select -p` →
`/Applications/Xcode*.app` → `~/Applications/Xcode*.app` → Spotlight。Xcode 装在别处就显式指定：

```bash
DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer make install
```

只有 Command Line Tools 也能构建（产物完全一样，只是手工拼 bundle）：

```bash
make install-swiftc
```

装完确认一下：

```bash
make doctor
```

如果最后一行 `扩展 → 主程序` 是 ✅，说明整条链路（扩展 → 主程序 → 剪贴板/文件/App）都是通的。

**首次安装后如果菜单没出现**，去勾选一次：

> 系统设置 → 通用 → 登录项与扩展 → 访达扩展 → 勾选 **Finder Helper**

或者：

```bash
scripts/finder-helper reload
```

---

## 使用

**复制路径**：选中 1~N 项 → 右键 → 复制路径。粘出来是每行一个绝对路径。

**修改图片尺寸**：选中图片（可多选，必须全是图片）→ 右键 → 修改图片尺寸…
- 只填「最大宽度/高度」：图片超出就等比缩小，没超出就不动（不会无端放大）。
- 只填「最小宽度/高度」：图片更小时等比放大。
- 两个都填：先满足最大限制；若最小和最大互相矛盾，用最大限制，窗口里会红字提示。
- 输出默认是 `原名-1600x1067.png` 这样的副本；想直接覆盖原图，在设置里取消勾选「保留原图」。
- 处理完自动在 Finder 里选中生成的文件。

**在 VS Code / PiWeb 中打开**：选中单个文件夹（或文件）→ 右键。

---

## 设置

```bash
make settings        # 或 open ~/Applications/"Finder Helper.app"
```

- **右键菜单**：四个功能单独开关。
- **在 PiWeb 中打开**：URL 模板，`{path}` 会被替换成 URL 编码后的绝对路径。
  例：`http://127.0.0.1:12345/?cwd={path}`。
- **在 VS Code 中打开**：显示当前用的应用，可换成任意 `.app`（比如 Cursor）。
- **修改图片尺寸**：是否保留原图。
- **访达扩展状态**：启用状态 + 「重新加载扩展」+ 「打开系统设置」。

---

## 常见问题

**右键菜单里没有我的菜单项**

```bash
make status          # 看扩展是否已启用、Finder 里跑着几份
make doctor          # 完整体检
scripts/finder-helper reload
```

还是不行就重启 Finder：按住 Option 右键点 Dock 里的 Finder → 重新启动。

**菜单项出现了两遍**

Finder 把扩展起了两份。`scripts/finder-helper reload` 即可（安装脚本也会自动收敛到一份）。

**点了菜单项没反应**

```bash
scripts/finder-helper logs
```

常见原因：主程序被移动/删除后扩展还指向老地址（重跑 `make install`），或者链接被安全校验拒了（日志里会有「不是本扩展发来的」）。

**PiWeb 打开是空白页**

PiWeb 没启动。App 会先探一下端口并弹提示，也可以先在浏览器里确认 `http://127.0.0.1:12345/` 能打开。

**外接硬盘 / 磁盘映像里没有菜单**

扩展默认也监控所有挂载卷；如果那块盘是网络卷或只读卷，Finder 对扩展的限制会更多，可以先用 `make doctor` 看扩展是否还在运行。

**在别的 App 的「打开/保存」对话框里也看到这些菜单项**

这是 Finder Sync 扩展的系统行为（那些对话框也是 Finder 提供的）。不影响使用。

---

## 实现（为什么这么切）

```
Finder
 └─ FinderSyncExtensionHost
     └─ FinderHelperExtension.appex   ← 沙盒，只算菜单 + 写剪贴板
         │  其它动作 → open("finderhelper://action?path=…")
         ▼
     Finder Helper.app（宿主，不沙盒） ← 写文件、拉起 VS Code / 浏览器
```

- 扩展**必须**沙盒（系统要求），所以不能往任意目录写文件；写文件、启动别的 App 交给主程序。
- 主程序只接受「本 App 内置扩展」发来的链接（先比对签名哈希，再比对发送进程可执行路径），
  防止网页/其它程序用 `finderhelper://` 打开任意目录。
- 复制路径放在扩展里做，不启动主程序，所以没有启动延迟。
- 设置存在 `local.finderhelper` 偏好域，扩展靠 `shared-preference.read-only` 例外只读访问。

```
FinderHelper.xcodeproj/  Xcode 工程（App + Finder Sync 扩展两个 target）
Resources/            两个 Info.plist、扩展 entitlements、en/zh-Hans 文案
Sources/Shared/       设置、finderhelper:// 编解码、图片缩放、菜单规划
Sources/FinderHelperExtension/   FinderSync 扩展
Sources/FinderHelper/  宿主 App（设置窗口、缩放窗口、动作）
Tests/                缩放算法 + 菜单规划的自动化测试
scripts/              build（xcodebuild）/ build-swiftc / install / uninstall / finder-helper / test
```

### 图标

`Resources/AppIcon.icns`，不是拿设计软件做的，而是 `scripts/make-icon.swift` 用 CoreGraphics 画出来的：
蓝色圆角方块 + 白色右键菜单卡片 + 鼠标指针。十个尺寸逐级单独渲染，16/32px 会自动换成加粗无阴影的版本，
避免缩小后糊成一团。

```bash
make icon          # 改完脚本重新生成
```

改配色/构型就改脚本里的几个常量（`background` 渐变、`card` 尺寸、`pointerPath` 的比例），重跑即可。

### 构建

`FinderHelper.xcodeproj` 里两个 target：

| Target | 类型 | 产物 | 说明 |
|---|---|---|---|
| `FinderHelper` | App | `FinderHelper.app` | 宿主；Embed App Extensions 阶段把扩展装进 `Contents/PlugIns` |
| `FinderHelperExtension` | App Extension | `FinderHelperExtension.appex` | Finder Sync，带沙盒 entitlements |

`make build` 走 `xcodebuild -scheme FinderHelper -configuration Release`（`scripts/build.sh`）。
两个 target 都是 `CODE_SIGN_IDENTITY = "-"`（ad-hoc），主程序不沙盒、扩展沙盒。

Xcode 的产物名是 `FinderHelper.app`，安装时改名为 `Finder Helper.app`：可执行文件名里不放空格，
脚本里引用 `Contents/MacOS/FinderHelper` 才不会到处踩引号的坑；bundle 改名不影响签名。

没有 Xcode 的环境用 `make build-swiftc` / `make install-swiftc`（`scripts/build-swiftc.sh`，
直接调 `swiftc` 手工拼 bundle，产物与 Xcode 构建一致）。

要正式分发就换成自己的证书：

```bash
CODESIGN_ID="Developer ID Application: 你的名字 (TEAMID)" make install
```

---

## 测试

```bash
make test
```

35 项，覆盖：等比缩放的各种约束组合（含矛盾输入、无需改动、放大）、真实 PNG/JPEG 的缩放与命名、
覆盖模式原子替换、不留临时文件、菜单项在不同选中情况下的增删。

文档截图用的两个调试钩子（不弹窗自动化也能复现上面的图）：

```bash
# 弹出真实构建出来的那份右键菜单（与扩展同一套 MenuPlanner / 图标）
"Finder Helper.app/Contents/MacOS/FinderHelper" --preview-menu 640 150 /path/a.png
# 打开修改图片尺寸窗口并预填示例值
"Finder Helper.app/Contents/MacOS/FinderHelper" --preview-resize 1600 1600 /path/a.png
```

界面布局自检（不弹窗，只打印各控件尺寸，方便确认没有控件跑到窗口外）：

```bash
~/"Applications/Finder Helper.app/Contents/MacOS/FinderHelper" --ui-dump /path/a.png /path/b.png
```

---

## 卸载

```bash
make uninstall       # 关扩展、注销、删 App 和设置
```
