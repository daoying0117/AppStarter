# AppStarter · 应用启动器

macOS 菜单栏启动器。给常用应用绑定全局快捷键，或打开毛玻璃搜索面板。按下组合键即可启动应用，或切回已运行的实例。

## 安装

1. 从此仓库的 **Releases** 下载对应版本的 `AppStarter-*-macOS-universal.dmg`。
2. 打开 DMG，把 `AppStarter.app` 拖入「应用程序」。
3. 从菜单栏进入「设置」，录入搜索快捷键，或为常用应用添加绑定。

支持 macOS 14 及以上的 Apple Silicon 和 Intel Mac。首版采用临时签名，尚未经过 Apple 公证。如首次启动出现系统拦截，请参阅 [Apple 的打开应用说明](https://support.apple.com/zh-cn/102445)。

搜索中用 ↑↓ 选择、Return 打开、Esc 关闭。快捷键和最近使用记录保存在本机。

在「设置 → 网站直达」添加网址和快捷键，即可用系统默认浏览器打开，也能在搜索面板直接搜到并打开网站。省略协议时默认使用 HTTPS。

搜索支持中文名称、拼音全拼与首字母（如 `weixin`、`wx`），以及英文名称和单词首字母。

## 截图

| 快捷键设置 | 应用搜索 | 快捷键录入 |
| --- | --- | --- |
| ![快捷键设置](docs/screenshots/settings.png) | ![应用搜索](docs/screenshots/search.png) | ![快捷键录入](docs/screenshots/shortcut.png) |

## 从源码构建

使用 Xcode 16 或带 Swift 6 的 Command Line Tools。

```sh
./scripts/build-app.sh    # 本机架构的 .app
./scripts/build-dmg.sh    # 通用 DMG 和 SHA-256 文件
./scripts/test.sh
```
