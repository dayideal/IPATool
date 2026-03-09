//
//  SettingsView.swift
//  IPATool
//
//  设置视图 - 应用程序设置和配置
//
//  功能说明：
//  1. 通用设置：启动选项、更新检查、默认地区
//  2. 下载设置：下载路径、并发数、自动安装
//  3. 账号设置：密码管理、账号刷新
//  4. 关于页面：应用信息、功能介绍、链接
//
//  视图结构：
//  使用 TabView 实现多标签页设置界面
//  ┌────────────────────────────────────────────────┐
//  │  [通用] [下载] [账号] [关于]                     │  ← 标签栏
//  ├────────────────────────────────────────────────┤
//  │                                                │
//  │  设置内容区域                                   │
//  │                                                │
//  │  使用 Form 和 Section 组织设置项                │
//  │                                                │
//  └────────────────────────────────────────────────┘
//

import SwiftUI

// MARK: - 设置主视图
/// 设置视图的根视图，使用 TabView 组织不同类别的设置
struct SettingsView: View {
    var body: some View {
        // TabView: 标签页视图，每个标签对应一类设置
        TabView {
            // 通用设置标签页
            GeneralSettingsView()
                .tabItem {
                    Label("通用", systemImage: "gear")
                }
            
            // 下载设置标签页
            DownloadSettingsView()
                .tabItem {
                    Label("下载", systemImage: "arrow.down.circle")
                }
            
            // 账号设置标签页
            AccountSettingsView()
                .tabItem {
                    Label("账号", systemImage: "person.circle")
                }
            
            // 关于页面
            AboutView()
                .tabItem {
                    Label("关于", systemImage: "info.circle")
                }
        }
        .frame(width: 500, height: 400)  // 固定设置窗口大小
    }
}

// MARK: - 外观模式枚举
/// 外观模式选项
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system = "system"   // 跟随系统
    case light = "light"     // 浅色模式
    case dark = "dark"       // 深色模式
    
    var id: String { rawValue }
    
    /// 显示名称
    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
    
    /// 图标
    var icon: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }
}

// MARK: - 通用设置视图
/// 通用设置页面，包含启动选项、更新设置、默认地区等
struct GeneralSettingsView: View {
    // MARK: - AppStorage 属性
    // @AppStorage: 自动将值存储到 UserDefaults，并在值变化时更新 UI
    
    /// 是否在登录时自动启动
    @AppStorage("launchAtLogin") private var launchAtLogin = false
    /// 是否自动检查更新
    @AppStorage("checkUpdates") private var checkUpdates = true
    /// 是否在 Dock 中显示图标
    @AppStorage("showDockIcon") private var showDockIcon = true
    /// 默认 App Store 地区
    @AppStorage("defaultRegion") private var defaultRegion = Storefront.china.rawValue
    /// 外观模式
    @AppStorage("appearanceMode") private var appearanceMode = AppearanceMode.system.rawValue
    
    var body: some View {
        // Form: macOS 风格的设置表单
        Form {
            // ========== 外观设置 ==========
            Section("外观") {
                Picker("外观模式", selection: $appearanceMode) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Label(mode.displayName, systemImage: mode.icon)
                            .tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: appearanceMode) { _, newValue in
                    applyAppearanceMode(AppearanceMode(rawValue: newValue) ?? .system)
                }
            }
            
            // ========== 启动和更新设置 ==========
            Section("系统") {
                // Toggle: 开关控件
                Toggle("登录时启动", isOn: $launchAtLogin)
                Toggle("自动检查更新", isOn: $checkUpdates)
                Toggle("在 Dock 中显示图标", isOn: $showDockIcon)
            }
            
            // ========== 地区设置 ==========
            Section("地区") {
                // Picker: 选择器控件
                Picker("默认 App Store 地区", selection: $defaultRegion) {
                    ForEach(Storefront.allCases) { region in
                        // 显示旗帜和名称
                        Text("\(region.flag) \(region.name)").tag(region.rawValue)
                    }
                }
            }
            
            // ========== 语言设置 ==========
            Section("语言") {
                HStack {
                    Text("语言")
                    Spacer()
                    Text("跟随系统")
                        .foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)  // 分组样式
        .padding()
        .onAppear {
            // 应用保存的外观模式
            applyAppearanceMode(AppearanceMode(rawValue: appearanceMode) ?? .system)
        }
    }
    
    /// 应用外观模式
    private func applyAppearanceMode(_ mode: AppearanceMode) {
        let appearance: NSAppearance?
        switch mode {
        case .system:
            appearance = nil  // 跟随系统
        case .light:
            appearance = NSAppearance(named: .aqua)
        case .dark:
            appearance = NSAppearance(named: .darkAqua)
        }
        
        // 应用到所有窗口
        NSApp.appearance = appearance
    }
}

// MARK: - 下载设置视图
/// 下载设置页面，包含下载路径、并发数、自动安装等选项
struct DownloadSettingsView: View {
    // MARK: - AppStorage 属性
    /// 下载保存路径
    @AppStorage("downloadPath") private var downloadPath = IPADownloader.downloadDirectory.path
    /// 最大同时下载数
    @AppStorage("maxConcurrentDownloads") private var maxConcurrentDownloads = 3
    /// 下载完成后是否自动安装
    @AppStorage("autoInstall") private var autoInstall = false
    /// 是否保留下载历史
    @AppStorage("keepDownloadHistory") private var keepDownloadHistory = true
    
    // MARK: - 状态属性
    /// 磁盘使用情况：(已用空间, 可用空间)
    @State private var diskUsage: (used: Int64, available: Int64) = (0, 0)
    
    var body: some View {
        Form {
            // ========== 下载位置设置 ==========
            Section("下载位置") {
                HStack {
                    // 显示当前下载路径
                    Text(downloadPath)
                        .lineLimit(1)
                        .truncationMode(.middle)  // 中间省略
                    
                    Spacer()
                    
                    // 更改路径按钮
                    Button("更改...") {
                        selectDownloadFolder()
                    }
                    
                    // 打开文件夹按钮
                    Button {
                        // 在 Finder 中打开下载目录
                        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: downloadPath)
                    } label: {
                        Image(systemName: "folder")
                    }
                }
                
                // 磁盘使用情况显示
                VStack(alignment: .leading, spacing: 8) {
                    // 已用空间
                    HStack {
                        Text("已用空间")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: diskUsage.used, countStyle: .file))
                            .foregroundColor(.secondary)
                    }
                    
                    // 可用空间
                    HStack {
                        Text("可用空间")
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: diskUsage.available, countStyle: .file))
                            .foregroundColor(.secondary)
                    }
                    
                    // 使用量进度条
                    GeometryReader { geometry in
                        let total = diskUsage.used + diskUsage.available
                        // 计算已用空间比例
                        let usedRatio = total > 0 ? CGFloat(diskUsage.used) / CGFloat(total) : 0
                        
                        ZStack(alignment: .leading) {
                            // 背景条
                            RoundedRectangle(cornerRadius: 4)
                                .fill(Color.gray.opacity(0.2))
                            
                            // 已用空间条（超过90%显示红色警告）
                            RoundedRectangle(cornerRadius: 4)
                                .fill(usedRatio > 0.9 ? Color.red : Color.blue)
                                .frame(width: geometry.size.width * usedRatio)
                        }
                    }
                    .frame(height: 8)
                }
                .padding(.vertical, 8)
            }
            
            // ========== 下载选项 ==========
            Section("下载选项") {
                // 最大并发下载数（1-5）
                Stepper(value: $maxConcurrentDownloads, in: 1...5) {
                    HStack {
                        Text("最大同时下载数")
                        Spacer()
                        Text("\(maxConcurrentDownloads)")
                            .foregroundColor(.secondary)
                    }
                }
                
                // 自动安装开关
                Toggle("下载完成后自动安装", isOn: $autoInstall)
                // 保留历史开关
                Toggle("保留下载历史", isOn: $keepDownloadHistory)
            }
            
            // ========== 清理选项 ==========
            Section {
                // 清理缓存按钮
                Button("清理下载缓存") {
                    clearDownloadCache()
                }
                
                // 清除所有下载（危险操作）
                Button("清除所有已下载文件", role: .destructive) {
                    clearAllDownloads()
                }
            }
        }
        .formStyle(.grouped)
        .padding()
        .onAppear {
            // 视图出现时刷新磁盘使用情况
            refreshDiskUsage()
        }
    }
    
    // MARK: - 方法
    
    /// 选择下载文件夹
    /// 使用 NSOpenPanel 让用户选择新的下载目录
    private func selectDownloadFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false           // 不能选择文件
        panel.canChooseDirectories = true      // 可以选择目录
        panel.allowsMultipleSelection = false  // 不能多选
        panel.canCreateDirectories = true      // 可以创建新目录
        panel.directoryURL = URL(fileURLWithPath: downloadPath)  // 初始目录
        
        // 显示面板并处理结果
        if panel.runModal() == .OK, let url = panel.url {
            downloadPath = url.path
        }
    }
    
    /// 刷新磁盘使用情况
    private func refreshDiskUsage() {
        diskUsage = IPADownloader.getDiskUsage()
    }
    
    /// 清理下载缓存（临时文件）
    private func clearDownloadCache() {
        let tempDir = FileManager.default.temporaryDirectory
        try? FileManager.default.removeItem(at: tempDir.appendingPathComponent("IPATool"))
        refreshDiskUsage()
    }
    
    /// 清除所有已下载的 IPA 文件
    private func clearAllDownloads() {
        // 显示确认对话框
        let alert = NSAlert()
        alert.messageText = "确定要删除所有已下载的 IPA 文件吗？"
        alert.informativeText = "此操作不可撤销。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "删除")
        alert.addButton(withTitle: "取消")
        
        // 用户确认后执行删除
        if alert.runModal() == .alertFirstButtonReturn {
            let files = IPADownloader.getDownloadedIPAs()
            for file in files {
                try? FileManager.default.removeItem(at: file.url)
            }
            refreshDiskUsage()
        }
    }
}

// MARK: - 账号设置视图
/// 账号设置页面，包含密码管理、账号刷新等选项
struct AccountSettingsView: View {
    @EnvironmentObject var accountManager: AccountManager
    
    // MARK: - AppStorage 属性
    /// 是否记住密码
    @AppStorage("rememberPasswords") private var rememberPasswords = true
    /// 是否自动刷新账号状态
    @AppStorage("autoRefreshAccounts") private var autoRefreshAccounts = true
    
    var body: some View {
        Form {
            // ========== 安全设置 ==========
            Section("安全") {
                Toggle("记住密码（存储在钥匙串中）", isOn: $rememberPasswords)
                Toggle("自动刷新账号状态", isOn: $autoRefreshAccounts)
            }
            
            // ========== 账号管理 ==========
            Section("账号管理") {
                // 已添加账号数量
                HStack {
                    Text("已添加账号")
                    Spacer()
                    Text("\(accountManager.accounts.count) 个")
                        .foregroundColor(.secondary)
                }
                
                // 已登录账号数量
                HStack {
                    Text("已登录账号")
                    Spacer()
                    Text("\(accountManager.loggedInAccounts.count) 个")
                        .foregroundColor(.secondary)
                }
                
                // 刷新所有账号按钮
                Button("刷新所有账号") {
                    Task {
                        await accountManager.refreshAllAccounts()
                    }
                }
                
                // 注销所有账号（危险操作）
                Button("注销所有账号", role: .destructive) {
                    logoutAllAccounts()
                }
            }
            
            // ========== 钥匙串管理 ==========
            Section("钥匙串") {
                // 清除保存的密码（危险操作）
                Button("清除保存的密码", role: .destructive) {
                    clearSavedPasswords()
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }
    
    // MARK: - 方法
    
    /// 注销所有账号
    private func logoutAllAccounts() {
        // 显示确认对话框
        let alert = NSAlert()
        alert.messageText = "确定要注销所有账号吗？"
        alert.informativeText = "您需要重新登录才能下载应用。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "注销")
        alert.addButton(withTitle: "取消")
        
        if alert.runModal() == .alertFirstButtonReturn {
            for account in accountManager.accounts {
                accountManager.removeAccount(account)
            }
        }
    }
    
    /// 清除钥匙串中保存的所有密码
    private func clearSavedPasswords() {
        // 显示确认对话框
        let alert = NSAlert()
        alert.messageText = "确定要清除所有保存的密码吗？"
        alert.informativeText = "您需要重新输入密码才能登录。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "清除")
        alert.addButton(withTitle: "取消")
        
        if alert.runModal() == .alertFirstButtonReturn {
            for account in accountManager.accounts {
                try? KeychainHelper.shared.deleteAllCredentials(for: account.email)
            }
        }
    }
}

// MARK: - 关于视图
/// 关于页面，显示应用信息、功能介绍和相关链接
struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // ========== 应用图标 ==========
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 64))
                    .foregroundColor(.blue)
                
                // ========== 应用名称和版本 ==========
                VStack(spacing: 4) {
                    Text("IPATool")
                        .font(.title)
                        .fontWeight(.bold)
                    
                    Text("版本 1.0.0 (1)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                
                // ========== 应用描述 ==========
                Text("iOS 应用安装助手")
                    .font(.body)
                    .foregroundColor(.secondary)
                
                Divider()
                    .frame(width: 200)
                
                // ========== 功能列表 ==========
                VStack(alignment: .leading, spacing: 8) {
                    FeatureRow(icon: "person.2", text: "多账号管理，轻松切换不同地区")
                    FeatureRow(icon: "magnifyingglass", text: "搜索并下载 App Store 应用")
                    FeatureRow(icon: "arrow.down.circle", text: "下载 IPA 文件到本地")
                    FeatureRow(icon: "iphone", text: "安装应用到 iOS 设备")
                }
                .padding()
                
                Spacer()
                
                // ========== 相关链接 ==========
                HStack(spacing: 16) {
                    Link("GitHub", destination: URL(string: "https://github.com")!)
                    Link("反馈问题", destination: URL(string: "https://github.com")!)
                    Link("帮助文档", destination: URL(string: "https://github.com")!)
                }
                .font(.caption)
                
                // ========== 版权信息 ==========
                Text("© 2026 IPATool. All rights reserved.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - 功能行组件
/// 显示功能图标和描述的行视图
struct FeatureRow: View {
    /// SF Symbols 图标名称
    let icon: String
    /// 功能描述文本
    let text: String
    
    var body: some View {
        HStack(spacing: 12) {
            // 图标
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(.blue)
                .frame(width: 24)
            
            // 描述文本
            Text(text)
                .font(.subheadline)
        }
    }
}

// MARK: - 预览
#Preview {
    SettingsView()
        .environmentObject(AccountManager.shared)
}