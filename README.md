# Finder Helper

给 macOS 访达（Finder）右键菜单加四件事：

| 菜单项 | 出现条件 | 行为 |
|---|---|---|
| **复制路径** | 选中任意文件/文件夹 | 每个绝对路径一行，直接进剪贴板（不启动 App，毫秒级） |
| **修改图片尺寸…** | 选中的全部是图片 | 弹窗填最大/最小宽高，**按原比例**缩放，实时预览输出尺寸；默认另存副本，不覆盖原图 |
| **在 VS Code 中打开** | 选中单个文件或文件夹 | 用 VS Code 打开它（可在设置里换成别的编辑器） |
| **在 PiWeb 中打开** | 选中单个文件或文件夹 | 打开 `http://127.0.0.1:12345/?cwd=<目录>`（模板可改；选中的是文件就打开它所在目录） |

在文件夹空白处右键，后三项作用于「当前文件夹」（复制项变成「复制当前文件夹路径」）。

菜单项可以在设置窗口里逐个关掉；所有改动**立即生效**，不用重启 Finder。

---

## 安装

```bash
cd /path/to/helper_app        # 换成你本地的项目目录
make install
```

脚本会编译（只要 Command Line Tools，不需要 Xcode）、ad-hoc 签名、复制到 `~/Applications/Finder Helper.app`、
注册并启用访达扩展。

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
Resources/            两个 Info.plist、扩展 entitlements、en/zh-Hans 文案
Sources/Shared/       设置、finderhelper:// 编解码、图片缩放、菜单规划
Sources/FinderHelperExtension/   FinderSync 扩展
Sources/FinderHelper/  宿主 App（设置窗口、缩放窗口、动作）
Tests/                缩放算法 + 菜单规划的自动化测试
scripts/              build / install / uninstall / finder-helper / test
```

构建不依赖 Xcode 工程：`scripts/build.sh` 直接调 `swiftc`，手工拼出 `.app` + 内含的 `.appex`，再用
`codesign -s -`（ad-hoc）签名。要正式分发就换成自己的证书：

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

界面布局自检（不弹窗，只打印各控件尺寸，方便确认没有控件跑到窗口外）：

```bash
~/"Applications/Finder Helper.app/Contents/MacOS/FinderHelper" --ui-dump /path/a.png /path/b.png
```

---

## 卸载

```bash
make uninstall       # 关扩展、注销、删 App 和设置
```
