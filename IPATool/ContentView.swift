//
//  ContentView.swift
//  IPATool
//
//  主界面视图
//  =========
//  这是应用的核心界面文件，定义了整个应用的布局结构
//  
//  界面结构：
//  ┌──────────────────────────────────────────────┐
//  │  ┌─────────┐  ┌───────────────────────────┐  │
//  │  │ 侧边栏   │  │       主内容区域           │  │
//  │  │         │  │                           │  │
//  │  │ · 搜索   │  │   根据选中的标签页         │  │
//  │  │ · 账号   │  │   显示不同的视图           │  │
//  │  │ · 下载   │  │                           │  │
//  │  │ · 资料库 │  │                           │  │
//  │  │ · 设备   │  │                           │  │
//  │  │         │  │                           │  │
//  │  │ 快速切换 │  │                           │  │
//  │  │ · 账号1  │  │                           │  │
//  │  │ · 账号2  │  │                           │  │
//  │  └─────────┘  └───────────────────────────┘  │
//  └──────────────────────────────────────────────┘
//
//  包含的视图组件：
//  - ContentView: 主容器视图
//  - SidebarView: 侧边栏导航
//  - LibraryView: 本地 IPA 资料库
//  - DevicesView: 设备管理
//  - InstallOptionsSheet: 安装选项弹窗
//

import SwiftUI
import AppKit

// ============================================================================
// MARK: - ContentView 主视图
// ============================================================================

/// 应用的主视图
/// 
/// 使用 NavigationSplitView 创建侧边栏导航布局
/// 这是 macOS 应用常见的导航模式
struct ContentView: View {
    
    // ========================================================================
    // MARK: - 环境对象
    // ========================================================================
    
    /// 账号管理器（从环境中注入）
    @EnvironmentObject var accountManager: AccountManager
    
    /// 下载管理器（从环境中注入）
    @EnvironmentObject var downloadManager: DownloadManager
    
    // ========================================================================
    // MARK: - 状态属性
    // ========================================================================
    
    /// 当前选中的侧边栏项目
    @State private var selectedTab: SidebarItem = .search
    
    /// 是否显示添加账号弹窗
    @State private var showAddAccount = false
    
    /// 导航分栏的可见性控制
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    
    // ========================================================================
    // MARK: - 视图主体
    // ========================================================================
    
    var body: some View {
        
        // NavigationSplitView: macOS 分栏导航视图
        // - sidebar: 侧边栏（列表导航）
        // - detail: 详情区域（主内容）
        NavigationSplitView(columnVisibility: $columnVisibility) {
            
            // ============ 侧边栏 ============
            SidebarView(selectedTab: $selectedTab)
            
        } detail: {
            
            // ============ 主内容区 ============
            // 根据选中的标签页显示不同的视图
            Group {
                switch selectedTab {
                case .search:
                    SearchView()        // 搜索视图
                case .customDownload:
                    CustomDownloadView() // 自定义下载视图
                case .accounts:
                    AccountsView()      // 账号管理视图
                case .downloads:
                    DownloadsView()     // 下载管理视图
                case .library:
                    LibraryView()       // 本地资料库视图
                // case .signing:
                //     IPASigningView()    // IPA 签名视图（暂时屏蔽）
                case .devices:
                    DevicesView()       // 设备管理视图
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)  // 填充可用空间
        }
        .navigationSplitViewStyle(.balanced)  // 平衡的分栏样式
        
        // 添加账号弹窗
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet()
        }
        
        // 监听添加账号的通知
        .onReceive(NotificationCenter.default.publisher(for: .addAccount)) { _ in
            showAddAccount = true
        }
    }
}

// ============================================================================
// MARK: - 侧边栏项目枚举
// ============================================================================

/// 侧边栏导航项目
/// 
/// 定义侧边栏中所有可选择的标签页
/// 遵循多个协议以支持列表显示和迭代
enum SidebarItem: String, CaseIterable, Identifiable {
    case search = "搜索"        // 应用搜索
    case customDownload = "自定义下载"  // 自定义下载
    case accounts = "账号"      // 账号管理
    case downloads = "下载"     // 下载任务
    case library = "资料库"     // 本地 IPA 文件
    // case signing = "IPA签名"    // IPA 签名（暂时屏蔽）
    case devices = "设备"       // 连接的 iOS 设备
    
    /// 唯一标识符（Identifiable 协议要求）
    var id: String { rawValue }
    
    /// 对应的 SF Symbols 图标名称
    var icon: String {
        switch self {
        case .search: return "magnifyingglass"      // 放大镜
        case .customDownload: return "text.badge.plus"  // 自定义下载图标
        case .accounts: return "person.2"            // 双人图标
        case .downloads: return "arrow.down.circle"  // 下载箭头
        case .library: return "square.grid.2x2"      // 网格
        // case .signing: return "signature"            // 签名图标（暂时屏蔽）
        case .devices: return "iphone"               // iPhone 图标
        }
    }
}

// ============================================================================
// MARK: - SidebarView 侧边栏视图
// ============================================================================

/// 侧边栏视图
///
/// 显示导航菜单和快速账号切换
struct SidebarView: View {
    
    /// 绑定到父视图的选中标签
    @Binding var selectedTab: SidebarItem
    
    /// 环境对象
    @EnvironmentObject var accountManager: AccountManager
    @EnvironmentObject var downloadManager: DownloadManager
    
    /// 是否显示赞赏弹窗
    @State private var showDonateSheet = false
    
    /// 是否显示致谢弹窗
    @State private var showAcknowledgmentSheet = false
    
    /// 外观模式设置
    @AppStorage("appearanceMode") private var appearanceMode = "system"
    
    /// 是否自动跟随系统
    @AppStorage("autoFollowSystem") private var autoFollowSystem = true
    
    var body: some View {
        
        VStack(spacing: 0) {
            // 使用 List 创建侧边栏列表
            // selection 参数实现列表项选中功能
            List(selection: $selectedTab) {
                
                // ============ 功能区 ============
                Section("功能") {
                    
                    // 遍历所有侧边栏项目
                    ForEach(SidebarItem.allCases) { item in
                        
                        // NavigationLink 创建可导航的列表项
                        NavigationLink(value: item) {
                            
                            // Label 组合图标和文本
                            Label {
                                HStack {
                                    Text(item.rawValue)
                                    Spacer()
                                    
                                    // 下载标签页显示活跃下载数量徽章
                                    if item == .downloads && activeDownloadsCount > 0 {
                                        Text("\(activeDownloadsCount)")
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.blue)
                                            .foregroundColor(.white)
                                            .clipShape(Capsule())
                                    }
                                }
                            } icon: {
                                Image(systemName: item.icon)
                            }
                        }
                    }
                }
                
                // ============ 快速切换区 ============
                Section("快速切换") {
                    
                    // 显示最多 5 个账号用于快速切换
                    ForEach(accountManager.accounts.prefix(5)) { account in
                        
                        Button {
                            // 点击切换账号
                            accountManager.switchAccount(to: account)
                        } label: {
                            HStack {
                                // 显示地区旗帜
                                Text(account.regionFlag)
                                // 显示邮箱（限制一行）
                                Text(account.email)
                                    .lineLimit(1)
                                Spacer()
                                // 当前账号显示勾选标记
                                if account.id == accountManager.currentAccount?.id {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.blue)
                                }
                            }
                        }
                        .buttonStyle(.plain)  // 使用朴素按钮样式
                    }
                    
                    // 无账号时显示提示
                    if accountManager.accounts.isEmpty {
                        Text("暂无账号")
                            .foregroundColor(.secondary)
                            .font(.caption)
                    }
                }
                
                // ============ 关于区 ============
                Section("关于") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "person.fill")
                                .foregroundColor(.blue)
                            Text("作者: Aimer")
                                .font(.caption)
                        }
                        HStack {
                            Image(systemName: "envelope.fill")
                                .foregroundColor(.blue)
                            Link("hkzvin@gmail.com", destination: URL(string: "mailto:hkzvin@gmail.com")!)
                                .font(.caption)
                        }
                        
                        Divider()
                            .padding(.vertical, 2)
                        
                        // 赞赏按钮
                        Button {
                            showDonateSheet = true
                        } label: {
                            HStack {
                                Image(systemName: "heart.fill")
                                    .foregroundColor(.pink)
                                Text("赞赏作者")
                                    .font(.caption)
                            }
                        }
                        .buttonStyle(.plain)
                        
                        // 致谢按钮
                        Button {
                            showAcknowledgmentSheet = true
                        } label: {
                            HStack {
                                Image(systemName: "star.fill")
                                    .foregroundColor(.orange)
                                Text("致谢名单")
                                    .font(.caption)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.sidebar)      // 侧边栏列表样式
            
            // ============ 外观模式切换区 ============
            VStack(spacing: 12) {
                Divider()
                
                // 自动跟随系统开关
                HStack {
                    Image(systemName: "gear")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("跟随系统")
                        .font(.caption)
                    Spacer()
                    Toggle("", isOn: $autoFollowSystem)
                        .toggleStyle(.switch)
                        .scaleEffect(0.7)
                        .frame(width: 40)
                        .onChange(of: autoFollowSystem) { _, newValue in
                            if newValue {
                                appearanceMode = "system"
                                applyAppearanceMode("system")
                            }
                        }
                }
                .padding(.horizontal, 12)
                
                // 手动切换按钮（仅在非自动模式下启用）
                HStack(spacing: 0) {
                    // 浅色模式按钮
                    Button {
                        autoFollowSystem = false
                        appearanceMode = "light"
                        applyAppearanceMode("light")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sun.max.fill")
                                .font(.system(size: 14))
                            Text("浅色")
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(currentAppearance == "light" ? Color.orange.opacity(0.2) : Color.clear)
                        )
                        .foregroundColor(currentAppearance == "light" ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    
                    // 深色模式按钮
                    Button {
                        autoFollowSystem = false
                        appearanceMode = "dark"
                        applyAppearanceMode("dark")
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "moon.fill")
                                .font(.system(size: 14))
                            Text("深色")
                                .font(.caption)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(currentAppearance == "dark" ? Color.indigo.opacity(0.2) : Color.clear)
                        )
                        .foregroundColor(currentAppearance == "dark" ? .indigo : .secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(NSColor.controlBackgroundColor).opacity(0.5))
                        .padding(.horizontal, 8)
                )
            }
            .padding(.top, 4)
        }
        .frame(minWidth: 200)     // 最小宽度
        
        // 工具栏添加按钮
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(action: {
                    // 发送添加账号通知
                    NotificationCenter.default.post(name: .addAccount, object: nil)
                }) {
                    Image(systemName: "plus")
                }
                .help("添加账号")  // 鼠标悬停提示
            }
        }
        
        // 赞赏弹窗
        .sheet(isPresented: $showDonateSheet) {
            DonateSheet()
        }
        
        // 致谢弹窗
        .sheet(isPresented: $showAcknowledgmentSheet) {
            AcknowledgmentSheet()
        }
    }
    
    /// 当前实际的外观模式
    private var currentAppearance: String {
        if autoFollowSystem {
            return "system"
        }
        return appearanceMode
    }
    
    /// 应用外观模式
    private func applyAppearanceMode(_ mode: String) {
        let appearance: NSAppearance?
        switch mode {
        case "light":
            appearance = NSAppearance(named: .aqua)
        case "dark":
            appearance = NSAppearance(named: .darkAqua)
        default:
            appearance = nil
        }
        NSApp.appearance = appearance
    }
    
    /// 活跃下载数量
    /// 计算正在下载中的任务数
    private var activeDownloadsCount: Int {
        downloadManager.downloads.filter { $0.status == .downloading }.count
    }
}

// ============================================================================
// MARK: - LibraryView 资料库视图
// ============================================================================

/// 本地 IPA 资料库视图
/// 
/// 显示已下载的 IPA 文件列表
/// 支持搜索、排序和文件管理
struct LibraryView: View {
    
    /// 本地 IPA 文件列表
    @State private var ipaFiles: [IPAFile] = []
    
    /// 搜索文本
    @State private var searchText = ""
    
    /// 排序方式
    @State private var sortOrder: SortOrder = .dateDesc
    
    /// 是否处于批量选择模式
    @State private var isSelectMode = false
    
    /// 选中的文件 ID 集合
    @State private var selectedFileIds: Set<UUID> = []
    
    /// 是否显示批量删除确认对话框
    @State private var showBatchDeleteConfirm = false
    
    /// 是否显示批量安装弹窗
    @State private var showBatchInstallSheet = false
    
    /// 排序方式枚举
    enum SortOrder {
        case dateDesc, dateAsc     // 按日期
        case nameAsc, nameDesc     // 按名称
        case sizeDesc, sizeAsc     // 按大小
    }
    
    var body: some View {
        VStack(spacing: 0) {
            
            // ============ 工具栏 ============
            HStack {
                // 搜索框
                TextField("搜索本地 IPA...", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 300)
                
                Spacer()
                
                // 批量选择模式下显示选中数量和操作按钮
                if isSelectMode {
                    HStack(spacing: 12) {
                        Text("已选择 \(selectedFileIds.count) 项")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        // 全选/取消全选
                        Button {
                            if selectedFileIds.count == filteredFiles.count {
                                selectedFileIds.removeAll()
                            } else {
                                selectedFileIds = Set(filteredFiles.map { $0.id })
                            }
                        } label: {
                            Text(selectedFileIds.count == filteredFiles.count ? "取消全选" : "全选")
                                .font(.caption)
                        }
                        
                        // 批量安装按钮
                        Button {
                            showBatchInstallSheet = true
                        } label: {
                            Label("批量安装", systemImage: "iphone.and.arrow.forward")
                        }
                        .disabled(selectedFileIds.isEmpty)
                        
                        // 批量删除按钮
                        Button {
                            showBatchDeleteConfirm = true
                        } label: {
                            Label("批量删除", systemImage: "trash")
                                .foregroundColor(.red)
                        }
                        .disabled(selectedFileIds.isEmpty)
                        
                        // 退出选择模式
                        Button {
                            isSelectMode = false
                            selectedFileIds.removeAll()
                        } label: {
                            Text("完成")
                                .fontWeight(.medium)
                        }
                    }
                } else {
                    // 排序菜单
                    Menu {
                        Button("按日期降序") { sortOrder = .dateDesc }
                        Button("按日期升序") { sortOrder = .dateAsc }
                        Divider()
                        Button("按名称 A-Z") { sortOrder = .nameAsc }
                        Button("按名称 Z-A") { sortOrder = .nameDesc }
                        Divider()
                        Button("按大小降序") { sortOrder = .sizeDesc }
                        Button("按大小升序") { sortOrder = .sizeAsc }
                    } label: {
                        Label("排序", systemImage: "arrow.up.arrow.down")
                    }
                    
                    // 批量选择按钮
                    Button {
                        isSelectMode = true
                    } label: {
                        Image(systemName: "checkmark.circle")
                    }
                    .help("批量选择")
                    .disabled(filteredFiles.isEmpty)
                    
                    // 刷新按钮
                    Button {
                        refreshFiles()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("刷新")
                    
                    // 在 Finder 中打开按钮
                    Button {
                        IPADownloader.revealInFinder(IPADownloader.downloadDirectory)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .help("在 Finder 中打开")
                }
            }
            .padding()
            
            Divider()
            
            // ============ 文件列表 ============
            if filteredFiles.isEmpty {
                // 空状态视图
                VStack(spacing: 16) {
                    Image(systemName: "doc.zipper")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("暂无本地 IPA 文件")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Text("下载的应用将显示在这里")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // 文件列表
                List(filteredFiles) { file in
                    HStack(spacing: 12) {
                        // 始终显示勾选框（用于批量操作）
                        Button {
                            // 如果未进入选择模式，先进入
                            if !isSelectMode {
                                isSelectMode = true
                            }
                            // 切换选中状态
                            if selectedFileIds.contains(file.id) {
                                selectedFileIds.remove(file.id)
                                // 如果取消选中后没有任何选中项，退出选择模式
                                if selectedFileIds.isEmpty {
                                    isSelectMode = false
                                }
                            } else {
                                selectedFileIds.insert(file.id)
                            }
                        } label: {
                            Image(systemName: selectedFileIds.contains(file.id) ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundColor(selectedFileIds.contains(file.id) ? .blue : .secondary)
                        }
                        .buttonStyle(.plain)
                        
                        IPAFileRow(file: file, onDelete: {
                            deleteFile(file)
                        })
                    }
                }
            }
            
            // ============ 底部状态栏 ============
            HStack {
                let usage = IPADownloader.getDiskUsage()
                Text("\(filteredFiles.count) 个文件")
                Spacer()
                Text("已用: \(ByteCountFormatter.string(fromByteCount: usage.used, countStyle: .file))")
                Text("·")
                Text("可用: \(ByteCountFormatter.string(fromByteCount: usage.available, countStyle: .file))")
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color(NSColor.windowBackgroundColor))
        }
        .navigationTitle("资料库")
        .onAppear {
            refreshFiles()  // 视图出现时刷新文件列表
        }
        // 批量删除确认对话框
        .alert("批量删除", isPresented: $showBatchDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                batchDeleteFiles()
            }
        } message: {
            Text("确定要删除选中的 \(selectedFileIds.count) 个文件吗？此操作不可恢复。")
        }
        // 批量安装弹窗
        .sheet(isPresented: $showBatchInstallSheet) {
            LibraryBatchInstallSheet(
                files: selectedFiles,
                onDismiss: {
                    showBatchInstallSheet = false
                    isSelectMode = false
                    selectedFileIds.removeAll()
                }
            )
        }
    }
    
    /// 选中的文件列表
    private var selectedFiles: [IPAFile] {
        filteredFiles.filter { selectedFileIds.contains($0.id) }
    }
    
    /// 过滤和排序后的文件列表
    private var filteredFiles: [IPAFile] {
        var files = ipaFiles
        
        // 应用搜索过滤
        if !searchText.isEmpty {
            files = files.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        
        // 应用排序
        switch sortOrder {
        case .dateDesc:
            files.sort { $0.downloadDate > $1.downloadDate }
        case .dateAsc:
            files.sort { $0.downloadDate < $1.downloadDate }
        case .nameAsc:
            files.sort { $0.name < $1.name }
        case .nameDesc:
            files.sort { $0.name > $1.name }
        case .sizeDesc:
            files.sort { $0.fileSize > $1.fileSize }
        case .sizeAsc:
            files.sort { $0.fileSize < $1.fileSize }
        }
        
        return files
    }
    
    /// 刷新文件列表
    private func refreshFiles() {
        ipaFiles = IPADownloader.getDownloadedIPAs()
    }
    
    /// 删除文件
    private func deleteFile(_ file: IPAFile) {
        try? IPADownloader.deleteIPA(at: file.url)
        refreshFiles()
    }
    
    /// 批量删除文件
    private func batchDeleteFiles() {
        for file in selectedFiles {
            try? IPADownloader.deleteIPA(at: file.url)
        }
        refreshFiles()
        isSelectMode = false
        selectedFileIds.removeAll()
    }
}

// ============================================================================
// MARK: - LibraryBatchInstallSheet 资料库批量安装弹窗
// ============================================================================

/// 资料库批量安装弹窗视图
struct LibraryBatchInstallSheet: View {
    /// 要安装的文件列表
    let files: [IPAFile]
    /// 关闭回调
    let onDismiss: () -> Void
    
    /// 应用安装服务
    @StateObject private var installer = AppInstaller.shared
    
    /// 关闭弹窗的环境方法
    @Environment(\.dismiss) private var dismiss
    
    /// 选中的目标设备
    @State private var selectedDevice: iOSDevice?
    
    /// 安装状态
    @State private var installStatus: [UUID: InstallState] = [:]
    
    /// 是否正在安装
    @State private var isInstalling = false
    
    /// 安装状态枚举
    enum InstallState {
        case pending
        case installing
        case success
        case failed(String)
    }
    
    var body: some View {
        VStack(spacing: 20) {
            // 标题
            Text("批量安装")
                .font(.headline)
            
            Text("已选择 \(files.count) 个应用")
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Divider()
            
            // 设备选择
            if installer.connectedDevices.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "iphone.slash")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("未检测到设备")
                        .foregroundColor(.secondary)
                    Text("请使用 USB 数据线连接您的 iOS 设备")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding()
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("选择目标设备:")
                        .font(.subheadline)
                    
                    ForEach(installer.connectedDevices) { device in
                        Button {
                            selectedDevice = device
                        } label: {
                            HStack {
                                Image(systemName: device.model.contains("iPad") ? "ipad" : "iphone")
                                VStack(alignment: .leading) {
                                    Text(device.name)
                                    Text(device.iosVersionShort)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                if selectedDevice?.id == device.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.blue)
                                }
                            }
                            .padding(8)
                            .background(selectedDevice?.id == device.id ? Color.blue.opacity(0.1) : Color.clear)
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
            
            // 安装进度列表
            if isInstalling || !installStatus.isEmpty {
                Divider()
                
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(files) { file in
                            HStack {
                                // 文件图标
                                Image(systemName: "doc.zipper")
                                    .font(.title3)
                                    .foregroundColor(.blue)
                                    .frame(width: 32, height: 32)
                                
                                // 文件名
                                Text(file.name)
                                    .lineLimit(1)
                                
                                Spacer()
                                
                                // 安装状态
                                statusView(for: file.id)
                            }
                            .padding(.horizontal)
                            .padding(.vertical, 4)
                        }
                    }
                }
                .frame(maxHeight: 200)
            }
            
            Divider()
            
            // 操作按钮
            HStack {
                // Sideloadly 按钮
                Button("使用 Sideloadly") {
                    for file in files {
                        installer.openInSideloadly(file.url)
                    }
                    dismiss()
                    onDismiss()
                }
                
                Spacer()
                
                // 取消按钮
                Button("取消") {
                    dismiss()
                    onDismiss()
                }
                .keyboardShortcut(.cancelAction)
                
                // 安装按钮
                Button("开始安装") {
                    startBatchInstall()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedDevice == nil || isInstalling)
            }
        }
        .padding()
        .frame(width: 450)
    }
    
    /// 状态视图
    @ViewBuilder
    private func statusView(for fileId: UUID) -> some View {
        switch installStatus[fileId] {
        case .none, .pending:
            Text("等待中")
                .font(.caption)
                .foregroundColor(.secondary)
        case .installing:
            HStack(spacing: 4) {
                ProgressView()
                    .scaleEffect(0.6)
                Text("安装中")
                    .font(.caption)
            }
        case .success:
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text("成功")
                    .font(.caption)
                    .foregroundColor(.green)
            }
        case .failed(let error):
            HStack(spacing: 4) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.red)
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
                    .lineLimit(1)
            }
        }
    }
    
    /// 开始批量安装
    private func startBatchInstall() {
        guard let device = selectedDevice else { return }
        
        isInstalling = true
        
        // 初始化所有任务状态
        for file in files {
            installStatus[file.id] = .pending
        }
        
        Task {
            for file in files {
                await MainActor.run {
                    installStatus[file.id] = .installing
                }
                
                do {
                    try await installer.installIPA(file.url, to: device)
                    await MainActor.run {
                        installStatus[file.id] = .success
                    }
                } catch {
                    await MainActor.run {
                        installStatus[file.id] = .failed(error.localizedDescription)
                    }
                }
            }
            
            await MainActor.run {
                isInstalling = false
            }
        }
    }
}

// ============================================================================
// MARK: - IPAFileRow 文件行视图
// ============================================================================

/// IPA 文件行视图
/// 
/// 显示单个 IPA 文件的信息和操作按钮
struct IPAFileRow: View {
    
    /// 文件信息
    let file: IPAFile
    
    /// 删除回调
    let onDelete: () -> Void
    
    /// 应用安装服务（StateObject 确保生命周期正确）
    @StateObject private var installer = AppInstaller.shared
    
    /// 是否显示安装选项
    @State private var showInstallOptions = false
    
    var body: some View {
        HStack(spacing: 12) {
            
            // 文件图标
            Image(systemName: "doc.zipper")
                .font(.title2)
                .foregroundColor(.blue)
            
            // 文件信息
            VStack(alignment: .leading, spacing: 4) {
                Text(file.name)
                    .font(.headline)
                Text(file.formattedDate)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // 文件大小
            Text(file.formattedSize)
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            // 操作按钮组
            HStack(spacing: 8) {
                
                // 安装按钮（使用 iphone.arrow.forward 图标，更直观）
                Button {
                    showInstallOptions = true
                } label: {
                    Image(systemName: "iphone.and.arrow.forward")
                        .foregroundColor(.blue)
                }
                .help(installer.connectedDevices.isEmpty ? "安装到设备（请先连接设备）" : "安装到设备")
                
                // 在 Finder 中显示按钮
                Button {
                    IPADownloader.revealInFinder(file.url)
                } label: {
                    Image(systemName: "folder")
                }
                .help("在 Finder 中显示")
                
                // 删除按钮
                Button {
                    onDelete()
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
                .help("删除")
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8)
        
        // 安装选项弹窗
        .sheet(isPresented: $showInstallOptions) {
            InstallOptionsSheet(ipaURL: file.url)
        }
    }
}

// ============================================================================
// MARK: - DevicesView 设备视图
// ============================================================================

/// 设备导航状态枚举
enum DevicesNavigationState: Equatable {
    case deviceList
    case moreFunctions(iOSDevice)
    
    static func == (lhs: DevicesNavigationState, rhs: DevicesNavigationState) -> Bool {
        switch (lhs, rhs) {
        case (.deviceList, .deviceList):
            return true
        case (.moreFunctions(let lDevice), .moreFunctions(let rDevice)):
            return lDevice.id == rDevice.id
        default:
            return false
        }
    }
}

/// 设备管理视图
///
/// 显示连接的 iOS 设备列表和基本信息
struct DevicesView: View {
    
    /// 应用安装服务
    @StateObject private var installer = AppInstaller.shared
    
    /// 导航状态
    @State private var navigationState: DevicesNavigationState = .deviceList
    
    var body: some View {
        Group {
            switch navigationState {
            case .deviceList:
                DeviceListView(
                    installer: installer,
                    onSelectMoreFunctions: { device in
                        navigationState = .moreFunctions(device)
                    }
                )
            case .moreFunctions(let device):
                DeviceMoreFunctionsView(
                    device: device,
                    onBack: {
                        navigationState = .deviceList
                    }
                )
            }
        }
        .navigationTitle(navigationTitle)
        .onAppear {
            // 每次进入设备界面时，强制刷新设备列表以显示最新状态
            installer.refreshDevices()
        }
    }
    
    /// 导航标题
    private var navigationTitle: String {
        switch navigationState {
        case .deviceList:
            return "设备"
        case .moreFunctions(let device):
            return device.name
        }
    }
}

// ============================================================================
// MARK: - DeviceListView 设备列表视图
// ============================================================================

/// 设备列表视图
struct DeviceListView: View {
    
    /// 应用安装服务
    @ObservedObject var installer: AppInstaller
    
    /// 更多功能回调
    let onSelectMoreFunctions: (iOSDevice) -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            
            // ============ 工具栏 ============
            HStack {
                Text("已连接的设备")
                    .font(.headline)
                Spacer()
                
                // 刷新按钮（使用 ZStack 和固定尺寸避免动画导致 UI 跳动）
                ZStack {
                    // 扫描中显示进度指示器
                    ProgressView()
                        .scaleEffect(0.7)
                        .opacity(installer.isScanning ? 1 : 0)
                    
                    // 刷新按钮
                    Button {
                        installer.refreshDevices()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("刷新设备列表")
                    .opacity(installer.isScanning ? 0 : 1)
                }
                .frame(width: 24, height: 24)  // 固定尺寸，防止布局跳动
            }
            .padding()
            
            Divider()
            
            // ============ 主内容区域 ============
            if installer.connectedDevices.isEmpty {
                // 空状态视图
                VStack(spacing: 16) {
                    Image(systemName: "iphone.slash")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("未检测到设备")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Text("请使用 USB 数据线连接您的 iOS 设备")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    // 帮助提示
                    VStack(alignment: .leading, spacing: 8) {
                        Text("提示：")
                            .font(.caption)
                            .fontWeight(.bold)
                        Text("1. 确保设备已解锁")
                        Text("2. 在设备上点击「信任此电脑」")
                        Text("3. 安装 libimobiledevice 以获得更好的支持")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding()
                    .background(Color.gray.opacity(0.1))
                    .cornerRadius(8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // 设备列表 - 直接显示设备信息卡片
                ScrollView {
                    VStack(spacing: 16) {
                        ForEach(installer.connectedDevices) { device in
                            DeviceInfoCard(
                                device: device,
                                onSelectMoreFunctions: onSelectMoreFunctions
                            )
                        }
                    }
                    .padding()
                }
            }
        }
    }
}

// ============================================================================
// MARK: - DeviceInfoCard 设备信息卡片（主页面直接显示）
// ============================================================================

/// 设备信息卡片视图（直接在主页面显示基本信息）
struct DeviceInfoCard: View {
    
    /// 设备信息
    let device: iOSDevice
    
    /// 更多功能回调
    let onSelectMoreFunctions: (iOSDevice) -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            
            // ============ 设备头部信息 ============
            HStack(spacing: 16) {
                
                // 设备图标
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.blue.opacity(0.1))
                        .frame(width: 60, height: 60)
                    Image(systemName: device.deviceType == "iPad" ? "ipad" : "iphone")
                        .font(.title)
                        .foregroundColor(.blue)
                }
                
                // 设备名称和型号
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.name)
                        .font(.title3)
                        .fontWeight(.semibold)
                    HStack(spacing: 8) {
                        Text(device.model)
                            .font(.subheadline)
                        if !device.modelIdentifier.isEmpty {
                            Text("(\(device.modelIdentifier))")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // 连接状态和电池
                VStack(alignment: .trailing, spacing: 6) {
                    // 连接类型徽章
                    HStack(spacing: 4) {
                        Image(systemName: device.connectionType == .usb ? "cable.connector" : "wifi")
                        Text(device.connectionType.rawValue)
                    }
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.green.opacity(0.15))
                    .foregroundColor(.green)
                    .cornerRadius(6)
                    
                    // 电池状态（如果有）
                    if device.batteryLevel >= 0 {
                        HStack(spacing: 4) {
                            Image(systemName: batteryIcon)
                            Text(device.formattedBatteryLevel)
                            if !device.batteryStateDescription.isEmpty {
                                Text("·")
                                Text(device.batteryStateDescription)
                            }
                        }
                        .font(.caption)
                        .foregroundColor(batteryColor)
                    }
                }
                
                // 更多功能按钮 - 使用回调而不是弹窗
                Button {
                    onSelectMoreFunctions(device)
                } label: {
                    HStack(spacing: 4) {
                        Text("更多功能")
                            .font(.caption)
                        Image(systemName: "chevron.right")
                            .font(.caption)
                    }
                    .foregroundColor(.blue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(8)
                }
                .buttonStyle(.plain)
                .help("更多功能")
            }
            .padding()
            
            Divider()
            
            // ============ 基本信息区域（使用网格布局） ============
            LazyVGrid(columns: [
                GridItem(.flexible(), alignment: .leading),
                GridItem(.flexible(), alignment: .leading)
            ], spacing: 16) {
                // 系统版本
                DeviceInfoItem(icon: "gear", label: "系统版本", value: device.fullSystemVersion)
                
                // UDID
                DeviceInfoItem(icon: "number", label: "UDID", value: device.udid, canCopy: true)
                
                // 序列号
                if !device.serialNumber.isEmpty {
                    DeviceInfoItem(icon: "barcode", label: "序列号", value: device.serialNumber, canCopy: true)
                } else {
                    DeviceInfoItem(icon: "barcode", label: "序列号", value: "-")
                }
                
                // ECID
                if !device.ecid.isEmpty {
                    DeviceInfoItem(icon: "cpu", label: "ECID", value: device.ecid, canCopy: true)
                } else {
                    DeviceInfoItem(icon: "cpu", label: "ECID", value: "-")
                }
            }
            .padding()
        }
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 电池图标
    private var batteryIcon: String {
        let level = device.batteryLevel
        if device.batteryState.lowercased() == "charging" {
            return "battery.100.bolt"
        } else if level >= 75 {
            return "battery.100"
        } else if level >= 50 {
            return "battery.75"
        } else if level >= 25 {
            return "battery.50"
        } else {
            return "battery.25"
        }
    }
    
    /// 电池颜色
    private var batteryColor: Color {
        let level = device.batteryLevel
        if device.batteryState.lowercased() == "charging" {
            return .green
        } else if level <= 20 {
            return .red
        } else if level <= 50 {
            return .orange
        } else {
            return .green
        }
    }
}

// ============================================================================
// MARK: - DeviceInfoItem 设备信息项（简化版）
// ============================================================================

/// 设备信息单项视图（简化版，用于设备信息卡片）
struct DeviceInfoItem: View {
    let icon: String
    let label: String
    let value: String
    var canCopy: Bool = false
    
    @State private var showCopied = false
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(.blue)
                .frame(width: 16)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                
                HStack(spacing: 4) {
                    Text(value)
                        .font(.caption)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                    
                    if canCopy && value != "-" {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(value, forType: .string)
                            showCopied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                showCopied = false
                            }
                        } label: {
                            Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                                .foregroundColor(showCopied ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(minWidth: 150, alignment: .leading)
    }
}

// ============================================================================
// MARK: - DeviceDetailView 设备详情视图
// ============================================================================

/// 设备详情视图
///
/// 显示单个设备的完整详细信息（使用可折叠分组）
struct DeviceDetailView: View {
    
    /// 设备信息
    let device: iOSDevice
    
    /// 展开的分组
    @State private var expandedSections: Set<String> = ["basic", "system", "battery"]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            
            // ============ 设备头部信息 ============
            HStack(spacing: 16) {
                
                // 设备图标
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.blue.opacity(0.1))
                        .frame(width: 60, height: 60)
                    Image(systemName: device.deviceType == "iPad" ? "ipad" : "iphone")
                        .font(.title)
                        .foregroundColor(.blue)
                }
                
                // 设备名称和型号
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.name)
                        .font(.title3)
                        .fontWeight(.semibold)
                    HStack(spacing: 8) {
                        Text(device.model)
                            .font(.subheadline)
                        if !device.modelIdentifier.isEmpty {
                            Text("(\(device.modelIdentifier))")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // 连接状态徽章
                VStack(alignment: .trailing, spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: device.connectionType == .usb ? "cable.connector" : "wifi")
                        Text(device.connectionType.rawValue)
                    }
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.green.opacity(0.15))
                    .foregroundColor(.green)
                    .cornerRadius(6)
                    
                    // 电池状态（如果有）
                    if device.batteryLevel >= 0 {
                        HStack(spacing: 4) {
                            Image(systemName: batteryIcon)
                            Text(device.formattedBatteryLevel)
                            if !device.batteryStateDescription.isEmpty {
                                Text("·")
                                Text(device.batteryStateDescription)
                            }
                        }
                        .font(.caption)
                        .foregroundColor(batteryColor)
                    }
                }
            }
            
            Divider()
            
            // ============ 分组详情区域 ============
            ScrollView {
                VStack(spacing: 12) {
                    
                    // 基本信息分组
                    DeviceInfoSection(
                        title: "基本信息",
                        icon: "info.circle",
                        isExpanded: expandedSections.contains("basic"),
                        onToggle: { toggleSection("basic") }
                    ) {
                        DeviceInfoGrid {
                            DeviceDetailItem(icon: "gear", label: "系统版本", value: device.fullSystemVersion)
                            DeviceDetailItem(icon: "number", label: "UDID", value: device.udid, canCopy: true)
                            if !device.serialNumber.isEmpty {
                                DeviceDetailItem(icon: "barcode", label: "序列号", value: device.serialNumber, canCopy: true)
                            }
                            if !device.ecid.isEmpty {
                                DeviceDetailItem(icon: "cpu", label: "ECID", value: device.ecid, canCopy: true)
                            }
                            if !device.modelIdentifier.isEmpty {
                                DeviceDetailItem(icon: "rectangle.3.group", label: "型号标识", value: device.modelIdentifier)
                            }
                            if !device.activationState.isEmpty {
                                DeviceDetailItem(icon: "checkmark.seal", label: "激活状态", value: device.activationState)
                            }
                            if !device.carrier.isEmpty {
                                DeviceDetailItem(icon: "antenna.radiowaves.left.and.right", label: "运营商", value: device.carrier)
                            }
                            if !device.phoneNumber.isEmpty {
                                DeviceDetailItem(icon: "phone", label: "电话号码", value: device.phoneNumber, canCopy: true)
                            }
                        }
                    }
                    
                    // 安全信息分组
                    DeviceInfoSection(
                        title: "安全信息",
                        icon: "lock.shield",
                        isExpanded: expandedSections.contains("security"),
                        onToggle: { toggleSection("security") }
                    ) {
                        DeviceInfoGrid {
                            DeviceDetailItem(
                                icon: "hammer",
                                label: "开发者模式",
                                value: device.developerModeEnabled ? "已开启 ✓" : "未开启"
                            )
                            DeviceDetailItem(
                                icon: "lock",
                                label: "密码锁",
                                value: device.passcodeEnabled ? "已启用 🔒" : "未启用"
                            )
                            DeviceDetailItem(
                                icon: "exclamationmark.triangle",
                                label: "越狱状态",
                                value: device.isJailbroken ? "已越狱 ⚠️" : "未越狱"
                            )
                            DeviceDetailItem(
                                icon: "icloud",
                                label: "iCloud 备份",
                                value: device.iCloudBackupEnabled ? "已开启" : "未开启"
                            )
                            DeviceDetailItem(
                                icon: "location",
                                label: "查找我的 iPhone",
                                value: device.findMyiPhoneEnabled ? "已开启" : "未开启"
                            )
                            if device.supervisedByOrganization {
                                DeviceDetailItem(icon: "building.2", label: "组织监管", value: "是")
                            }
                        }
                    }
                    
                    // 电池信息分组
                    DeviceInfoSection(
                        title: "电池信息",
                        icon: "battery.100",
                        isExpanded: expandedSections.contains("battery"),
                        onToggle: { toggleSection("battery") }
                    ) {
                        DeviceInfoGrid {
                            if device.batteryLevel >= 0 {
                                DeviceDetailItem(icon: "battery.100", label: "电量", value: device.formattedBatteryLevel)
                            }
                            if device.batteryHealth >= 0 {
                                DeviceDetailItem(icon: "heart", label: "电池健康度", value: device.formattedBatteryHealth)
                            }
                            if device.batteryCycleCount >= 0 {
                                DeviceDetailItem(icon: "arrow.2.circlepath", label: "充电周期", value: device.formattedBatteryCycleCount)
                            }
                            if device.batteryTemperature > -100 {
                                DeviceDetailItem(icon: "thermometer", label: "电池温度", value: device.formattedBatteryTemperature)
                            }
                            if device.batteryCurrentCapacity > 0 {
                                DeviceDetailItem(icon: "bolt", label: "当前电量", value: "\(device.batteryCurrentCapacity) mAh")
                            }
                            if device.batteryDesignCapacity > 0 {
                                DeviceDetailItem(icon: "bolt.fill", label: "设计电量", value: "\(device.batteryDesignCapacity) mAh")
                            }
                            if device.batteryVoltage > 0 {
                                DeviceDetailItem(icon: "bolt.circle", label: "电池电压", value: "\(device.batteryVoltage) mV")
                            }
                            if !device.batteryState.isEmpty {
                                DeviceDetailItem(icon: "power", label: "电池状态", value: device.batteryStateDescription)
                            }
                        }
                    }
                    
                    // 存储信息分组
                    if device.storageCapacity > 0 {
                        DeviceInfoSection(
                            title: "存储信息",
                            icon: "internaldrive",
                            isExpanded: expandedSections.contains("storage"),
                            onToggle: { toggleSection("storage") }
                        ) {
                            VStack(spacing: 8) {
                                // 存储使用进度条
                                if device.storageCapacity > 0 {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("存储使用")
                                                .font(.caption)
                                            Spacer()
                                            Text("\(device.formattedStorageUsed) / \(device.formattedStorageCapacity)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        ProgressView(value: device.storageUsedPercentage)
                                            .tint(device.storageUsedPercentage > 0.9 ? .red : (device.storageUsedPercentage > 0.7 ? .orange : .blue))
                                    }
                                    .padding(.bottom, 8)
                                }
                                
                                DeviceInfoGrid {
                                    DeviceDetailItem(icon: "internaldrive", label: "总容量", value: device.formattedStorageCapacity)
                                    if device.storageAvailable > 0 {
                                        DeviceDetailItem(icon: "externaldrive", label: "可用空间", value: device.formattedStorageAvailable)
                                    }
                                    if device.storagePhotos > 0 {
                                        DeviceDetailItem(icon: "photo", label: "照片", value: ByteCountFormatter.string(fromByteCount: device.storagePhotos, countStyle: .file))
                                    }
                                    if device.storageVideo > 0 {
                                        DeviceDetailItem(icon: "video", label: "视频", value: ByteCountFormatter.string(fromByteCount: device.storageVideo, countStyle: .file))
                                    }
                                    if device.storageApps > 0 {
                                        DeviceDetailItem(icon: "app", label: "应用", value: ByteCountFormatter.string(fromByteCount: device.storageApps, countStyle: .file))
                                    }
                                    if device.storageAudio > 0 {
                                        DeviceDetailItem(icon: "music.note", label: "音频", value: ByteCountFormatter.string(fromByteCount: device.storageAudio, countStyle: .file))
                                    }
                                }
                            }
                        }
                    }
                    
                    // 硬件信息分组
                    DeviceInfoSection(
                        title: "硬件信息",
                        icon: "cpu",
                        isExpanded: expandedSections.contains("hardware"),
                        onToggle: { toggleSection("hardware") }
                    ) {
                        DeviceInfoGrid {
                            if !device.cpuArchitecture.isEmpty {
                                DeviceDetailItem(icon: "memorychip", label: "CPU 架构", value: device.cpuArchitecture)
                            }
                            if !device.hardwareModel.isEmpty {
                                DeviceDetailItem(icon: "gearshape", label: "硬件型号", value: device.hardwareModel)
                            }
                            if !device.hardwarePlatform.isEmpty {
                                DeviceDetailItem(icon: "square.stack.3d.up", label: "硬件平台", value: device.hardwarePlatform)
                            }
                            if !device.chipID.isEmpty {
                                DeviceDetailItem(icon: "cpu", label: "Chip ID", value: device.chipID)
                            }
                            if !device.boardID.isEmpty {
                                DeviceDetailItem(icon: "rectangle.on.rectangle", label: "Board ID", value: device.boardID)
                            }
                            if !device.screenResolution.isEmpty {
                                DeviceDetailItem(icon: "rectangle.on.rectangle", label: "分辨率", value: device.screenResolution)
                            }
                            if !device.basebandVersion.isEmpty {
                                DeviceDetailItem(icon: "antenna.radiowaves.left.and.right", label: "基带版本", value: device.basebandVersion)
                            }
                            if !device.firmwareVersion.isEmpty {
                                DeviceDetailItem(icon: "gearshape.2", label: "固件版本", value: device.firmwareVersion)
                            }
                        }
                    }
                    
                    // SIM 信息分组
                    if !device.imei1.isEmpty || !device.iccid1.isEmpty {
                        DeviceInfoSection(
                            title: "SIM 信息",
                            icon: "simcard",
                            isExpanded: expandedSections.contains("sim"),
                            onToggle: { toggleSection("sim") }
                        ) {
                            DeviceInfoGrid {
                                if !device.imei1.isEmpty {
                                    DeviceDetailItem(icon: "number", label: "IMEI 1", value: device.imei1, canCopy: true)
                                }
                                if !device.imei2.isEmpty {
                                    DeviceDetailItem(icon: "number", label: "IMEI 2", value: device.imei2, canCopy: true)
                                }
                                if !device.iccid1.isEmpty {
                                    DeviceDetailItem(icon: "simcard", label: "ICCID 1", value: device.iccid1, canCopy: true)
                                }
                                if !device.iccid2.isEmpty {
                                    DeviceDetailItem(icon: "simcard", label: "ICCID 2", value: device.iccid2, canCopy: true)
                                }
                                if !device.simStatus.isEmpty {
                                    DeviceDetailItem(icon: "checkmark.circle", label: "SIM 状态", value: device.simStatus)
                                }
                                if device.sim1IsESIM {
                                    DeviceDetailItem(icon: "esim", label: "SIM 1 类型", value: "eSIM")
                                }
                                if device.sim2IsESIM {
                                    DeviceDetailItem(icon: "esim", label: "SIM 2 类型", value: "eSIM")
                                }
                            }
                        }
                    }
                    
                    // 网络信息分组
                    if !device.wifiAddress.isEmpty || !device.bluetoothAddress.isEmpty {
                        DeviceInfoSection(
                            title: "网络信息",
                            icon: "network",
                            isExpanded: expandedSections.contains("network"),
                            onToggle: { toggleSection("network") }
                        ) {
                            DeviceInfoGrid {
                                if !device.wifiAddress.isEmpty {
                                    DeviceDetailItem(icon: "wifi", label: "WiFi MAC", value: device.wifiAddress, canCopy: true)
                                }
                                if !device.bluetoothAddress.isEmpty {
                                    DeviceDetailItem(icon: "wave.3.right", label: "蓝牙 MAC", value: device.bluetoothAddress, canCopy: true)
                                }
                                if !device.ethernetAddress.isEmpty {
                                    DeviceDetailItem(icon: "cable.connector", label: "以太网 MAC", value: device.ethernetAddress, canCopy: true)
                                }
                                if !device.usbDeviceID.isEmpty {
                                    DeviceDetailItem(icon: "cable.connector", label: "USB Device ID", value: device.usbDeviceID, canCopy: true)
                                }
                            }
                        }
                    }
                    
                    // 其他信息分组
                    DeviceInfoSection(
                        title: "其他信息",
                        icon: "ellipsis.circle",
                        isExpanded: expandedSections.contains("other"),
                        onToggle: { toggleSection("other") }
                    ) {
                        DeviceInfoGrid {
                            if !device.deviceColor.isEmpty {
                                DeviceDetailItem(icon: "paintpalette", label: "设备颜色", value: device.deviceColor)
                            }
                            if !device.deviceEnclosureColor.isEmpty && device.deviceEnclosureColor != device.deviceColor {
                                DeviceDetailItem(icon: "paintpalette.fill", label: "外壳颜色", value: device.deviceEnclosureColor)
                            }
                            if !device.language.isEmpty {
                                DeviceDetailItem(icon: "character.bubble", label: "语言", value: device.language)
                            }
                            if !device.region.isEmpty {
                                DeviceDetailItem(icon: "globe", label: "区域", value: device.region)
                            }
                            if !device.timeZone.isEmpty {
                                DeviceDetailItem(icon: "clock", label: "时区", value: device.timeZone)
                            }
                            DeviceDetailItem(
                                icon: "link",
                                label: "配对状态",
                                value: device.pairingState == "paired" ? "已配对 ✓" : device.pairingState
                            )
                            DeviceDetailItem(
                                icon: "clock",
                                label: "最后连接",
                                value: device.formattedLastConnectionDate
                            )
                        }
                    }
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 切换分组展开状态
    private func toggleSection(_ section: String) {
        if expandedSections.contains(section) {
            expandedSections.remove(section)
        } else {
            expandedSections.insert(section)
        }
    }
    
    /// 电池图标
    private var batteryIcon: String {
        let level = device.batteryLevel
        if device.batteryState.lowercased() == "charging" {
            return "battery.100.bolt"
        } else if level >= 75 {
            return "battery.100"
        } else if level >= 50 {
            return "battery.75"
        } else if level >= 25 {
            return "battery.50"
        } else {
            return "battery.25"
        }
    }
    
    /// 电池颜色
    private var batteryColor: Color {
        let level = device.batteryLevel
        if device.batteryState.lowercased() == "charging" {
            return .green
        } else if level <= 20 {
            return .red
        } else if level <= 50 {
            return .orange
        } else {
            return .green
        }
    }
}

// ============================================================================
// MARK: - DeviceInfoSection 设备信息分组
// ============================================================================

/// 可折叠的设备信息分组视图
struct DeviceInfoSection<Content: View>: View {
    let title: String
    let icon: String
    let isExpanded: Bool
    let onToggle: () -> Void
    @ViewBuilder let content: Content
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 分组标题
            Button(action: onToggle) {
                HStack {
                    Image(systemName: icon)
                        .foregroundColor(.blue)
                        .frame(width: 20)
                    Text(title)
                        .font(.headline)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            
            // 分组内容
            if isExpanded {
                content
                    .padding(.leading, 4)
            }
        }
        .padding()
        .background(Color(NSColor.windowBackgroundColor).opacity(0.5))
        .cornerRadius(8)
    }
}

// ============================================================================
// MARK: - DeviceInfoGrid 设备信息网格
// ============================================================================

/// 设备信息网格布局
struct DeviceInfoGrid<Content: View>: View {
    @ViewBuilder let content: Content
    
    var body: some View {
        LazyVGrid(columns: [
            GridItem(.flexible(), alignment: .leading),
            GridItem(.flexible(), alignment: .leading)
        ], spacing: 12) {
            content
        }
    }
}

// ============================================================================
// MARK: - DeviceDetailItem 设备详情项
// ============================================================================

/// 设备详情单项视图（带图标）
struct DeviceDetailItem: View {
    let icon: String
    let label: String
    let value: String
    var canCopy: Bool = false
    
    @State private var showCopied = false
    
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(.blue)
                .frame(width: 16)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                
                HStack(spacing: 4) {
                    Text(value)
                        .font(.caption)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                    
                    if canCopy {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(value, forType: .string)
                            showCopied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                showCopied = false
                            }
                        } label: {
                            Image(systemName: showCopied ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                                .foregroundColor(showCopied ? .green : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// ============================================================================
// MARK: - InstallOptionsSheet 安装选项弹窗
// ============================================================================

/// 安装选项弹窗
/// 
/// 让用户选择目标设备并执行安装
struct InstallOptionsSheet: View {
    
    /// IPA 文件路径
    let ipaURL: URL
    
    /// 应用安装服务
    @StateObject private var installer = AppInstaller.shared
    
    /// 关闭弹窗的环境方法
    @Environment(\.dismiss) private var dismiss
    
    /// 选中的目标设备
    @State private var selectedDevice: iOSDevice?
    
    /// 是否正在安装
    @State private var isInstalling = false
    
    /// 错误信息
    @State private var error: String?
    
    var body: some View {
        VStack(spacing: 20) {
            
            // 标题
            Text("安装应用")
                .font(.headline)
            
            // 文件名
            Text(ipaURL.lastPathComponent)
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Divider()
            
            // ============ 设备选择 ============
            if installer.connectedDevices.isEmpty {
                // 无设备提示
                VStack(spacing: 12) {
                    Image(systemName: "iphone.slash")
                        .font(.largeTitle)
                        .foregroundColor(.secondary)
                    Text("未检测到设备")
                        .foregroundColor(.secondary)
                }
            } else {
                // 设备选择列表
                VStack(alignment: .leading, spacing: 8) {
                    Text("选择目标设备:")
                        .font(.subheadline)
                    
                    ForEach(installer.connectedDevices) { device in
                        Button {
                            selectedDevice = device
                        } label: {
                            HStack {
                                Image(systemName: device.model.contains("iPad") ? "ipad" : "iphone")
                                VStack(alignment: .leading) {
                                    Text(device.name)
                                    Text(device.iosVersionShort)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                // 选中标记
                                if selectedDevice?.id == device.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.blue)
                                }
                            }
                            .padding(8)
                            .background(selectedDevice?.id == device.id ? Color.blue.opacity(0.1) : Color.clear)
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            
            // ============ 安装进度 ============
            if isInstalling {
                VStack(spacing: 8) {
                    ProgressView(value: installer.installProgress)
                    Text(installer.installStatus.description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            // ============ 错误信息 ============
            if let error = error {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            
            Divider()
            
            // ============ 操作按钮 ============
            HStack {
                // Sideloadly 按钮
                Button("使用 Sideloadly") {
                    installer.openInSideloadly(ipaURL)
                    dismiss()
                }
                
                Spacer()
                
                // 取消按钮
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)  // Esc 键
                
                // 安装按钮
                Button("安装") {
                    install()
                }
                .keyboardShortcut(.defaultAction)  // Enter 键
                .disabled(selectedDevice == nil || isInstalling)
            }
        }
        .padding()
        .frame(width: 400)
    }
    
    /// 执行安装
    private func install() {
        guard let device = selectedDevice else { return }
        
        isInstalling = true
        error = nil
        
        Task {
            do {
                try await installer.installIPA(ipaURL, to: device)
                await MainActor.run {
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    self.error = error.localizedDescription
                    self.isInstalling = false
                }
            }
        }
    }
}

// ============================================================================
// MARK: - DeviceMoreFunctionsView 设备更多功能视图
// ============================================================================

/// 设备更多功能视图（独立页面，非弹窗）
///
/// 展示 libimobiledevice 提供的各种设备管理功能
struct DeviceMoreFunctionsView: View {
    
    /// 设备信息
    let device: iOSDevice
    
    /// 返回回调
    let onBack: () -> Void
    
    /// 可用功能列表
    enum DeviceFunction: String, CaseIterable, Identifiable {
        case screenshot = "截图"
        case syslog = "系统日志"
        case crashLogs = "崩溃日志"
        case appList = "已安装应用"
        case fileManager = "文件管理"
        case backup = "备份与恢复"
        case restart = "重启设备"
        case recovery = "进入恢复模式"
        
        var id: String { rawValue }
        
        var icon: String {
            switch self {
            case .screenshot: return "camera.viewfinder"
            case .syslog: return "doc.text.magnifyingglass"
            case .crashLogs: return "exclamationmark.triangle"
            case .appList: return "square.grid.2x2"
            case .fileManager: return "folder"
            case .backup: return "arrow.clockwise.icloud"
            case .restart: return "arrow.clockwise"
            case .recovery: return "wrench.and.screwdriver"
            }
        }
        
        var description: String {
            switch self {
            case .screenshot: return "获取设备当前屏幕截图"
            case .syslog: return "查看设备实时系统日志"
            case .crashLogs: return "获取设备崩溃日志"
            case .appList: return "查看设备上已安装的应用"
            case .fileManager: return "浏览设备文件系统"
            case .backup: return "备份或恢复设备数据"
            case .restart: return "重新启动设备"
            case .recovery: return "将设备引导至恢复模式"
            }
        }
        
        var requiresLibimobiledevice: Bool {
            switch self {
            case .screenshot, .syslog, .crashLogs, .appList, .fileManager, .backup, .restart, .recovery:
                return true
            }
        }
        
        /// 是否启用该功能（用于暂时隐藏未完善的功能）
        var isEnabled: Bool {
            switch self {
            case .backup, .recovery, .screenshot, .fileManager:
                // 暂时禁用备份与恢复、进入恢复模式、截图、文件管理功能
                return false
            default:
                return true
            }
        }
        
        /// 获取所有启用的功能
        static var enabledCases: [DeviceFunction] {
            allCases.filter { $0.isEnabled }
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // ============ 工具栏 ============
            HStack {
                // 返回按钮
                Button {
                    onBack()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("设备列表")
                    }
                    .foregroundColor(.blue)
                }
                .buttonStyle(.plain)
                
                Spacer()
                
                // 设备信息
                HStack(spacing: 8) {
                    Image(systemName: device.deviceType == "iPad" ? "ipad" : "iphone")
                        .foregroundColor(.blue)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(device.name)
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text(device.model)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding()
            
            Divider()
            
            // ============ 功能列表 ============
            ScrollView {
                VStack(spacing: 20) {
                    // 标题
                    HStack {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.title2)
                            .foregroundColor(.blue)
                        Text("设备工具")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)
                    
                    // 功能网格
                    LazyVGrid(columns: [
                        GridItem(.flexible()),
                        GridItem(.flexible()),
                        GridItem(.flexible()),
                        GridItem(.flexible())
                    ], spacing: 16) {
                        ForEach(DeviceFunction.enabledCases) { function in
                            DeviceFunctionButton(
                                function: function,
                                device: device
                            )
                        }
                    }
                    .padding(.horizontal)
                    
                    // 提示信息
                    HStack {
                        Image(systemName: "info.circle")
                            .foregroundColor(.blue)
                        Text("部分功能需要安装 libimobiledevice（brew install libimobiledevice）")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding()
                    .background(Color.blue.opacity(0.05))
                    .cornerRadius(8)
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
        }
    }
}

// ============================================================================
// MARK: - DeviceFunctionButton 设备功能按钮
// ============================================================================

/// 设备功能按钮视图
struct DeviceFunctionButton: View {
    let function: DeviceMoreFunctionsView.DeviceFunction
    let device: iOSDevice
    
    @State private var isHovering = false
    @State private var isExecuting = false
    @State private var showResult = false
    @State private var resultMessage = ""
    @State private var resultSuccess = false
    @State private var showInstalledApps = false
    @State private var showSyslog = false
    @State private var showDeviceInfo = false
    @State private var showFileManager = false
    @State private var showBackupRestore = false
    @State private var showRecoveryConfirm = false
    @State private var showCrashLogs = false
    
    /// 检查设备是否通过 WiFi 连接（libimobiledevice 不支持 WiFi 设备）
    private var isWiFiDevice: Bool {
        device.connectionType == .wifi
    }
    
    /// 检查 libimobiledevice UDID 是否有效
    /// WiFi 设备的 libimobiledeviceUDID 可能等于 CoreDevice UUID，无法被 libimobiledevice 工具识别
    private var hasValidLibimobiledeviceUDID: Bool {
        // 如果 libimobiledeviceUDID 与 udid 相同，且是 WiFi 设备，则可能无效
        // 有效的 libimobiledevice UDID 格式通常是 40 位十六进制或 25 位（带连字符）
        let udid = device.libimobiledeviceUDID
        
        // CoreDevice UUID 格式：F2AD841A-1B0C-53A8-9E1A-B51A6A616D84 (36 位，含连字符)
        // libimobiledevice UDID 格式：00008130-001478802E04001C (25 位，含连字符) 或 40 位十六进制
        
        // 如果是 36 位且含有 4 个连字符（UUID 格式），可能不是有效的 libimobiledevice UDID
        if udid.count == 36 && udid.filter({ $0 == "-" }).count == 4 {
            return false
        }
        
        return true
    }
    
    var body: some View {
        Button {
            NSLog("[DeviceFunctionButton] Button 被点击，功能: %@", function.rawValue)
            print("[DeviceFunctionButton] Button 被点击，功能: \(function.rawValue)")
            executeFunction()
        } label: {
            VStack(spacing: 12) {
                // 图标
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isHovering ? Color.blue.opacity(0.15) : Color.blue.opacity(0.1))
                        .frame(width: 50, height: 50)
                    
                    if isExecuting {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Image(systemName: function.icon)
                            .font(.title2)
                            .foregroundColor(.blue)
                    }
                }
                
                // 标题
                Text(function.rawValue)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                // 描述
                Text(function.description)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(isHovering ? Color(NSColor.controlBackgroundColor) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.gray.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isExecuting)
        .onHover { hovering in
            isHovering = hovering
        }
        .alert(resultSuccess ? "成功" : "提示", isPresented: $showResult) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(resultMessage)
        }
        .sheet(isPresented: $showInstalledApps) {
            InstalledAppsView(deviceUDID: device.libimobiledeviceUDID, deviceName: device.name)
        }
        .sheet(isPresented: $showSyslog) {
            SyslogView(deviceUDID: device.libimobiledeviceUDID, deviceName: device.name)
        }
        .sheet(isPresented: $showDeviceInfo) {
            DeviceInfoView(deviceUDID: device.libimobiledeviceUDID, deviceName: device.name)
        }
        .sheet(isPresented: $showFileManager) {
            FileManagerView(deviceUDID: device.libimobiledeviceUDID, deviceName: device.name)
        }
        .sheet(isPresented: $showBackupRestore) {
            BackupRestoreView(deviceUDID: device.libimobiledeviceUDID, deviceName: device.name)
        }
        .sheet(isPresented: $showCrashLogs) {
            CrashLogsView(deviceUDID: device.libimobiledeviceUDID, deviceName: device.name)
        }
        .alert("进入恢复模式", isPresented: $showRecoveryConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认", role: .destructive) {
                // 直接执行进入恢复模式
                Task {
                    await performEnterRecoveryMode()
                }
            }
        } message: {
            Text("⚠️ 警告：进入恢复模式后需要使用 iTunes/Finder 恢复设备。\n\n确定要继续吗？")
        }
    }
    
    /// 执行进入恢复模式
    private func performEnterRecoveryMode() async {
        let libManager = LibimobiledeviceManager.shared
        do {
            try await libManager.enterRecoveryMode(udid: device.libimobiledeviceUDID)
            await MainActor.run {
                resultMessage = "设备正在进入恢复模式..."
                resultSuccess = true
                showResult = true
            }
        } catch {
            await MainActor.run {
                resultMessage = "进入恢复模式失败: \(error.localizedDescription)"
                resultSuccess = false
                showResult = true
            }
        }
    }
    
    /// 执行功能
    private func executeFunction() {
        NSLog("[DeviceFunctionButton] executeFunction() 被调用，功能: %@", function.rawValue)
        print("[DeviceFunctionButton] executeFunction() 被调用，功能: \(function.rawValue)")
        // 检查 WiFi 设备是否尝试使用需要 libimobiledevice 的功能
        if function.requiresLibimobiledevice && isWiFiDevice && !hasValidLibimobiledeviceUDID {
            resultMessage = "⚠️ WiFi 连接设备不支持此功能\n\nlibimobiledevice 工具只支持 USB 连接的设备。请使用 USB 数据线连接设备后再试。"
            resultSuccess = false
            showResult = true
            return
        }
        
        isExecuting = true
        
        Task {
            do {
                switch function {
                case .screenshot:
                    try await takeScreenshot()
                case .syslog:
                    try await openSyslog()
                case .crashLogs:
                    try await getCrashLogs()
                case .appList:
                    try await getAppList()
                case .fileManager:
                    try await openFileManager()
                case .backup:
                    try await openBackup()
                case .restart:
                    try await restartDevice()
                case .recovery:
                    try await enterRecoveryMode()
                }
                
                await MainActor.run {
                    isExecuting = false
                }
            } catch {
                await MainActor.run {
                    isExecuting = false
                    resultMessage = error.localizedDescription
                    resultSuccess = false
                    showResult = true
                }
            }
        }
    }
    
    // MARK: - 功能实现
    
    /// 截图
    ///
    /// iOS 截图需要开发者服务支持。必须满足以下条件之一：
    /// 1. 设备启用了开发者模式并曾通过 Xcode 连接
    /// 2. 或通过 macOS 的 QuickTime 进行屏幕录制/截图
    private func takeScreenshot() async throws {
        // 生成临时文件路径
        let tempDir = FileManager.default.temporaryDirectory
        let fileName = "screenshot_\(Date().timeIntervalSince1970).png"
        let outputPath = tempDir.appendingPathComponent(fileName)
        
        // 使用 idevicescreenshot
        let libManager = LibimobiledeviceManager.shared
        
        // 检查工具是否可用
        guard libManager.isToolAvailable(.idevicescreenshot) else {
            await MainActor.run {
                resultMessage = """
                截图工具不可用
                
                请确保应用已正确安装，且包含 idevicescreenshot 工具。
                """
                resultSuccess = false
                showResult = true
            }
            return
        }
        
        do {
            try await libManager.takeScreenshot(udid: device.libimobiledeviceUDID, outputPath: outputPath)
            
            if FileManager.default.fileExists(atPath: outputPath.path) {
                await MainActor.run {
                    // 在 Finder 中显示截图
                    NSWorkspace.shared.selectFile(outputPath.path, inFileViewerRootedAtPath: "")
                    resultMessage = "截图已保存"
                    resultSuccess = true
                    showResult = true
                }
            } else {
                throw NSError(domain: "Screenshot", code: 1, userInfo: [NSLocalizedDescriptionKey: "截图失败"])
            }
        } catch {
            let errorMsg = error.localizedDescription
            // 检测是否是开发者磁盘镜像问题
            if errorMsg.lowercased().contains("developer") ||
               errorMsg.lowercased().contains("screenshotr") ||
               errorMsg.lowercased().contains("service") {
                await MainActor.run {
                    resultMessage = """
                    截图失败
                    
                    需要在设备上启用开发者模式：
                    1. 打开设备 设置 > 隐私与安全性
                    2. 滚动到底部找到"开发者模式"
                    3. 启用后重启设备
                    
                    或者：
                    • 使用 Xcode 连接一次设备
                    • iOS 17+ 需要安装 Xcode 15+
                    
                    替代方案：
                    • 使用 QuickTime Player 连接设备
                    • 选择 文件 > 新建影片录制
                    • 选择您的 iPhone 作为相机来源
                    • 按 Command + Shift + 5 截图
                    """
                    resultSuccess = false
                    showResult = true
                }
            } else {
                await MainActor.run {
                    resultMessage = "截图失败: \(errorMsg)"
                    resultSuccess = false
                    showResult = true
                }
            }
        }
    }
    
    /// 打开系统日志
    private func openSyslog() async throws {
        let libManager = LibimobiledeviceManager.shared
        
        // 检查工具是否可用
        guard libManager.isToolAvailable(.idevicesyslog) else {
            await MainActor.run {
                resultMessage = "系统日志工具不可用，请确保应用已正确安装"
                resultSuccess = false
                showResult = true
            }
            return
        }
        
        // 打开应用内的系统日志视图
        await MainActor.run {
            showSyslog = true
        }
    }
    
    /// 获取崩溃日志
    private func getCrashLogs() async throws {
        let libManager = LibimobiledeviceManager.shared
        
        // 检查工具是否可用
        guard libManager.isToolAvailable(.idevicecrashreport) else {
            await MainActor.run {
                resultMessage = "崩溃日志工具不可用，请确保应用已正确安装"
                resultSuccess = false
                showResult = true
            }
            return
        }
        
        // 打开崩溃日志视图
        await MainActor.run {
            showCrashLogs = true
        }
    }
    
    /// 获取已安装应用列表
    private func getAppList() async throws {
        NSLog("[DeviceFunctionButton] getAppList() 被调用")
        print("[DeviceFunctionButton] getAppList() 被调用")
        let libManager = LibimobiledeviceManager.shared
        
        // 检查工具是否可用
        let toolAvailable = libManager.isToolAvailable(.ideviceinstaller)
        NSLog("[DeviceFunctionButton] ideviceinstaller 工具可用: %@", toolAvailable ? "是" : "否")
        print("[DeviceFunctionButton] ideviceinstaller 工具可用: \(toolAvailable)")
        
        guard toolAvailable else {
            NSLog("[DeviceFunctionButton] 工具不可用，显示错误消息")
            await MainActor.run {
                resultMessage = "应用列表工具不可用，请确保应用已正确安装"
                resultSuccess = false
                showResult = true
            }
            return
        }
        
        // 打开应用内的已安装应用列表视图
        NSLog("[DeviceFunctionButton] 准备设置 showInstalledApps = true, 设备 UDID: %@", device.libimobiledeviceUDID)
        print("[DeviceFunctionButton] 准备设置 showInstalledApps = true")
        await MainActor.run {
            NSLog("[DeviceFunctionButton] 正在主线程设置 showInstalledApps = true")
            print("[DeviceFunctionButton] 正在主线程设置 showInstalledApps = true，设备 UDID: \(device.libimobiledeviceUDID)")
            showInstalledApps = true
            NSLog("[DeviceFunctionButton] showInstalledApps 已设置为 true")
            print("[DeviceFunctionButton] showInstalledApps 现在是: \(showInstalledApps)")
        }
    }
    
    /// 打开文件管理器
    private func openFileManager() async throws {
        // 直接打开文件管理视图，依赖检查在视图内完成
        await MainActor.run {
            showFileManager = true
        }
    }
    
    /// 打开备份
    private func openBackup() async throws {
        let libManager = LibimobiledeviceManager.shared
        
        // 检查工具是否可用
        guard libManager.isToolAvailable(.idevicebackup2) else {
            await MainActor.run {
                resultMessage = "备份工具不可用，请确保应用已正确安装"
                resultSuccess = false
                showResult = true
            }
            return
        }
        
        // 打开备份视图
        await MainActor.run {
            showBackupRestore = true
        }
    }
    
    /// 重启设备
    private func restartDevice() async throws {
        let libManager = LibimobiledeviceManager.shared
        
        // 检查工具是否可用
        guard libManager.isToolAvailable(.idevicediagnostics) else {
            await MainActor.run {
                resultMessage = "设备诊断工具不可用，请确保应用已正确安装"
                resultSuccess = false
                showResult = true
            }
            return
        }
        
        do {
            try await libManager.restartDevice(udid: device.libimobiledeviceUDID)
            
            await MainActor.run {
                resultMessage = "设备正在重启..."
                resultSuccess = true
                showResult = true
            }
        } catch {
            throw NSError(domain: "Restart", code: 1, userInfo: [NSLocalizedDescriptionKey: "重启失败，请确保设备已解锁: \(error.localizedDescription)"])
        }
    }
    
    /// 进入恢复模式
    private func enterRecoveryMode() async throws {
        let libManager = LibimobiledeviceManager.shared
        
        // 检查工具是否可用
        guard libManager.isToolAvailable(.ideviceenterrecovery) else {
            await MainActor.run {
                resultMessage = "恢复模式工具不可用，请确保应用已正确安装"
                resultSuccess = false
                showResult = true
            }
            return
        }
        
        // 显示确认对话框
        await MainActor.run {
            showRecoveryConfirm = true
        }
    }
}

// ============================================================================
// MARK: - DonateSheet 赞赏弹窗
// ============================================================================

/// 赞赏弹窗
///
/// 显示赞赏二维码（微信支付和支付宝）
struct DonateSheet: View {
    
    /// 关闭弹窗的环境方法
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 20) {
            
            // 标题
            HStack {
                Image(systemName: "heart.fill")
                    .foregroundColor(.pink)
                Text("赞赏作者")
                    .font(.headline)
            }
            
            Text("如果这个工具对您有帮助，欢迎赞赏支持！")
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Divider()
            
            // 赞赏二维码
            Image("DonateQRCode")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 500, maxHeight: 400)
                .cornerRadius(12)
            
            Text("微信扫码赞赏")
                .font(.caption)
                .foregroundColor(.secondary)
            
            Divider()
            
            // 关闭按钮
            Button("关闭") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding()
        .frame(width: 550)
    }
}

// ============================================================================
// MARK: - AcknowledgmentSheet 致谢弹窗
// ============================================================================

/// 致谢弹窗
///
/// 显示致谢名单
struct AcknowledgmentSheet: View {
    
    /// 关闭弹窗的环境方法
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 20) {
            
            // 标题
            HStack {
                Image(systemName: "star.fill")
                    .foregroundColor(.orange)
                Text("致谢名单")
                    .font(.headline)
            }
            
            Text("感谢以下开发者对本项目的贡献与帮助！")
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Divider()
            
            // 致谢名单
            VStack(alignment: .leading, spacing: 16) {
                // lonelyman
                HStack(spacing: 12) {
                    Image(systemName: "person.circle.fill")
                        .font(.title)
                        .foregroundColor(.blue)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("lonelyman")
                            .font(.headline)
                        Link("https://lonelyman.site/", destination: URL(string: "https://lonelyman.site/")!)
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                    Spacer()
                }
                .padding()
                .background(Color.blue.opacity(0.05))
                .cornerRadius(8)
                
                // FFatTiger
                HStack(spacing: 12) {
                    Image(systemName: "person.circle.fill")
                        .font(.title)
                        .foregroundColor(.green)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("FFatTiger")
                            .font(.headline)
                        Link("https://github.com/FFatTiger", destination: URL(string: "https://github.com/FFatTiger")!)
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                    Spacer()
                }
                .padding()
                .background(Color.green.opacity(0.05))
                .cornerRadius(8)
                
                // wifi哥
                HStack(spacing: 12) {
                    Image(systemName: "person.circle.fill")
                        .font(.title)
                        .foregroundColor(.purple)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("wifi哥")
                            .font(.headline)
                        Link("https://prprpr.moe/", destination: URL(string: "https://prprpr.moe/")!)
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                    Spacer()
                }
                .padding()
                .background(Color.purple.opacity(0.05))
                .cornerRadius(8)
            }
            .padding(.horizontal)
            
            Divider()
            
            // 关闭按钮
            Button("关闭") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding()
        .frame(width: 400)
    }
}

// ============================================================================
// MARK: - Preview 预览
// ============================================================================

/// SwiftUI 预览
#Preview {
    ContentView()
        .environmentObject(AccountManager.shared)
        .environmentObject(DownloadManager.shared)
}