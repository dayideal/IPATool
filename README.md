# IPATool - iOS 应用安装助手

<p align="center">
  <img src="https://img.shields.io/badge/Platform-macOS-blue" alt="Platform">
  <img src="https://img.shields.io/badge/Swift-5.9-orange" alt="Swift">
  <img src="https://img.shields.io/badge/SwiftUI-5.0-green" alt="SwiftUI">
  <img src="https://img.shields.io/badge/License-MIT-lightgrey" alt="License">
</p>

IPATool 是一款 macOS 原生应用，帮助您管理多个 Apple ID 账号、下载 App Store 应用的 IPA 文件，并安装到 iOS 设备。

## ✨ 主要功能

### 🔐 多账号管理
- 支持添加多个不同地区的 Apple ID
- 快速切换账号，无需反复登录退出
- 安全存储密码到系统钥匙串
- 支持双重认证（2FA）

### 🔍 应用搜索
- 搜索 App Store 应用
- 支持多地区同时搜索
- 查看应用详情、截图、评分等信息
- 按分类筛选应用

### ⬇️ IPA 下载
- 下载已购买应用的 IPA 文件
- 支持下载已下架的应用（需要之前购买过）
- 多任务并行下载
- 断点续传支持

### 📱 设备安装
- 自动检测连接的 iOS 设备
- 直接安装 IPA 到设备
- 支持 libimobiledevice 和 Apple Configurator 2
- 集成 Sideloadly 支持

## 📋 系统要求

- macOS 13.0 (Ventura) 或更高版本
- Xcode 15.0 或更高版本（用于编译）
- 可选：libimobiledevice（用于设备安装）
- 可选：Apple Configurator 2（用于设备安装）

## 🚀 快速开始

### 安装依赖（可选）

如果您需要设备安装功能，建议安装 libimobiledevice：

```bash
# 使用 Homebrew 安装
brew install libimobiledevice
brew install ideviceinstaller
```

### 编译运行

1. 克隆仓库
```bash
git clone https://github.com/your-repo/IPATool.git
cd IPATool
```

2. 使用 Xcode 打开项目
```bash
open IPATool.xcodeproj
```

3. 选择目标设备为 "My Mac" 并点击运行

## 📖 使用指南

### 添加账号

1. 打开应用，进入"账号"页面
2. 点击右上角的 "+" 按钮
3. 选择 App Store 地区
4. 输入 Apple ID 和密码
5. 如果启用了双重认证，输入验证码

### 搜索和下载应用

1. 在搜索页面输入应用名称
2. 从搜索结果中选择应用
3. 查看应用详情
4. 点击"获取"或价格按钮开始下载
5. 选择使用哪个账号下载

### 安装到设备

1. 使用 USB 数据线连接 iOS 设备
2. 在设备上信任此电脑
3. 进入"资料库"页面
4. 找到要安装的 IPA 文件
5. 点击安装按钮并选择目标设备

## 🏗️ 项目结构

```
IPATool/
├── IPAToolApp.swift          # 应用入口
├── ContentView.swift         # 主界面
├── Models/                   # 数据模型
│   ├── AppleAccount.swift    # Apple ID 账号模型
│   └── AppInfo.swift         # 应用信息模型
├── Views/                    # 视图组件
│   ├── AccountsView.swift    # 账号管理视图
│   ├── SearchView.swift      # 搜索视图
│   ├── DownloadsView.swift   # 下载管理视图
│   └── SettingsView.swift    # 设置视图
├── Services/                 # 服务层
│   ├── AccountManager.swift  # 账号管理服务
│   ├── AppStoreAPI.swift     # App Store API
│   ├── IPADownloader.swift   # IPA 下载服务
│   └── AppInstaller.swift    # 应用安装服务
└── Utilities/                # 工具类
    ├── KeychainHelper.swift  # 钥匙串助手
    └── NetworkManager.swift  # 网络管理器
```

## ⚠️ 注意事项

1. **合法使用**: 本工具仅供下载您已购买的应用，请遵守 Apple 服务条款
2. **账号安全**: 密码安全存储在 macOS 钥匙串中，不会上传到任何服务器
3. **下架应用**: 只能下载您之前购买过的下架应用
4. **双重认证**: 建议使用启用了双重认证的 Apple ID 账号

## 🔧 技术栈

- **Swift 5.9** - 现代化的编程语言
- **SwiftUI** - 声明式 UI 框架
- **Combine** - 响应式编程框架
- **Security Framework** - 钥匙串访问
- **Network Framework** - 网络监控


## 🤝 贡献

欢迎提交 Issue 和 Pull Request！

## 📄 许可证

本项目采用 MIT 许可证。详见 [LICENSE](LICENSE) 文件。

## 🙏 致谢

- [libimobiledevice](https://github.com/libimobiledevice/libimobiledevice) - 与 iOS 设备通信
- [Sideloadly](https://sideloadly.io/) - IPA 签名和安装

---

**免责声明**: 本工具仅供学习和研究目的。请确保您拥有下载应用的合法权利。作者不对任何滥用行为负责。