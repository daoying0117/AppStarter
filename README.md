# AppStarter · 应用启动器

一款轻量、原生的 macOS 菜单栏快速启动器。给常用应用、AI 客户端或网站绑定全局快捷键，也可以用毛玻璃搜索面板输入名称或拼音首字母直达。

支持 **macOS 14 及以上**，提供 **Apple Silicon（arm64）与 Intel（x86_64）通用包**。

## 演示视频

https://github.com/daoying0117/AppStarter/blob/main/docs/promo/AppStarter-demo.mp4

也可以在 Bilibili 观看：[AppStarter，Mac 端开源快捷启动器（B 站演示视频）](https://www.bilibili.com/video/BV1kL1fzKEmh/)。

如果上方视频未在页面内直接播放，可点击[直接观看](https://github.com/daoying0117/AppStarter/blob/main/docs/promo/AppStarter-demo.mp4)或在 [Releases](https://github.com/daoying0117/AppStarter/releases/latest) 下载 `AppStarter-demo.mp4` 离线观看。

## 核心功能

### 1. 全局快捷键：启动或快速切换窗口

- 给任意常用应用绑定一个组合键：**未运行时启动**，**已运行时切换到前台**，**已在前台时保持当前窗口和输入焦点**。
- 同时打开多个应用（例如多个 AI 客户端）时，可以各绑一个快捷键：任务在各自窗口里运行时，一键切到对应应用的界面查看进度。
  > AppStarter 的定位是快速启动与窗口切换器，不接管外部应用的任务或读取其进度；查看进度都在对应应用自己的界面中完成。
- 快捷键在录入时会做组合去重和系统注册检查；同一应用存在多个安装副本时优先匹配原绑定路径，应用移动位置后在唯一匹配时会自动修复路径。

### 2. 毛玻璃搜索面板：名称、拼音、首字母统一搜

- 按自定义搜索快捷键（或点菜单栏「搜索应用…」）在鼠标所在屏幕唤起面板，输入框立即获得焦点。
- 支持中文应用名、拼音全拼与首字母（如 `weixin` / `wx` 找微信），以及英文名称和单词首字母；忽略大小写、全半角和重音差异。
- 空输入优先展示最近通过启动器打开的应用；同名应用自动显示所在目录以便区分；已绑定快捷键会在结果右侧显示按键徽标。
- 中文输入法组词期间，方向键、回车与 Esc 优先交给候选框处理。
- 操作：`↑↓` 选择、`Return` 打开、`Esc` 关闭并把焦点还给原应用；再次按搜索快捷键或点击面板外也会收起面板。
- 找不到结果时，可直接点「选择其他应用…」从本机挑选应用打开。

### 3. 网站直达（网页直达）

- 在「设置 → 网站直达」输入网址和组合键，即可用**系统默认浏览器**一键打开网站。
- 省略协议时默认补全 **HTTPS**，仅支持 `http` / `https` 地址，支持自定义端口、路径和本机地址（如 `localhost:8000`）。
- **自动抓取并显示真实网站图标**（优先取网页声明的高清图标与 `apple-touch-icon`，回退 `favicon.ico`），并做内存与本地磁盘缓存；获取失败时显示通用图标兜底。
- 网站和应用一起出现在**搜索面板**里：即使忘了快捷键，输入域名或网址片段也能直接搜到并回车打开。
- 网站的最近打开记录同样参与搜索排序。

### 4. 独立的快捷键启停开关

- 「应用直达」和「网站直达」每一行末尾都有独立开关，打开即注册快捷键，关闭即注销，即时生效。
- 停用的绑定不会占用组合键，它的快捷键可以直接绑给其他应用。
- 与其他已启用绑定冲突或系统注册失败时，开关会保持在原状态，并在对应条目下方给出原因说明。

### 5. 菜单栏与通用设置

- 常驻菜单栏运行（`LSUIElement`），平时不占用 Dock；菜单里随时可进入「搜索应用…」或「设置…」。
- 「通用」中可开关**登录时启动**（如系统需要批准，提供一键跳转到登录项设置）。
- 支持手动刷新应用列表、自动识别已移动的应用，也可把非标准目录下的应用通过文件选择器加入并绑定。

## 隐私、权限与数据

- 核心启动与切换使用系统公开 API 和 Carbon 全局快捷键，**不需要辅助功能、输入监控或完全磁盘访问权限**。
- 快捷键、绑定关系、最近使用记录和自定义应用列表全部保存在本机。
- 应用扫描与本地搜索不联网；仅在首次获取网站图标时访问对应网站抓取图标文件。

## 安装

1. 前往 [Releases](https://github.com/daoying0117/AppStarter/releases/latest)，下载最新的 `AppStarter-*-macOS-universal.dmg`（可对照同页面的 `.sha256` 校验完整性）。
2. 打开 DMG，把 `AppStarter.app` 拖入「应用程序」文件夹。
3. 启动后在菜单栏找到放大镜图标，进入「设置」录入搜索快捷键，或为常用应用、网站添加绑定。

> **签名说明**：当前 DMG 使用临时签名（ad-hoc），尚未经过 Apple 公证。首次启动如果被 Gatekeeper 拦截，请在 Finder 中右键 `AppStarter.app` 选择「打开」，或在「系统设置 → 隐私与安全性」中允许打开。更多说明见 [Apple 官方指引](https://support.apple.com/zh-cn/102445)。

## 从源码构建

环境要求：Xcode 16 或带 Swift 6 的 Command Line Tools，macOS 14 及以上。

```sh
./scripts/test.sh              # 运行单元与容错检查
./scripts/build-app.sh         # 构建本机架构 release 包并输出 dist/AppStarter.app
./scripts/build-app.sh debug   # 构建 debug 包
./scripts/build-dmg.sh         # 构建 arm64 + x86_64 通用 DMG 及 SHA-256 文件
```

构建产物：

- `dist/AppStarter.app`：本机 `.app` 包。
- `dist/AppStarter-<版本号>-macOS-universal.dmg`：包含双架构的通用 DMG 安装镜像。

### 代码结构

| 文件 | 职责 |
| --- | --- |
| `AppStarter.swift` | 应用生命周期、菜单栏菜单、设置窗口与错误弹窗 |
| `LauncherModel.swift` | 偏好与绑定管理、快捷键恢复、应用打开/切换、登录项状态 |
| `HotKeys.swift` | Carbon 全局快捷键注册、注销与录入校验 |
| `AppCatalog.swift` | 本机应用扫描、拼音/首字母索引、统一搜索与路径修复匹配 |
| `SearchPanel.swift` | 原生毛玻璃搜索面板、键盘导航与结果列表 |
| `SettingsView.swift` / `BindingEditorView.swift` | 设置各分区与绑定/快捷键录入界面 |
| `Preferences.swift` / `WebsiteIcons.swift` | 本地配置编解码与容错、网站图标抓取与缓存 |

## 开源许可证

本项目采用 **[MITNC-1.0（MIT + No Claude）](LICENSE)** 许可证（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`）。

一般个人与团队可自由使用、复制、修改和分发本项目（也可正常选用自己的非 Anthropic 工具使用）；协议明确排除了 **Anthropic, PBC** 及其关联方、受其指挥行事的代表，以及 Anthropic 控制或运营的爬虫、训练流水线和模型系统（包括 Claude、Claude Code 等）对本项目的抓取、复制、训练、评估和其他使用。完整条款见 [LICENSE](LICENSE)。
