//
//  DeviceToolsView.swift
//  IPATool
//
//  设备工具视图 - 包含已安装应用列表、系统日志等功能
//

import SwiftUI

// MARK: - 已安装应用列表视图

/// 已安装应用列表视图
struct InstalledAppsView: View {
    let deviceUDID: String
    let deviceName: String
    @Environment(\.dismiss) private var dismiss
    
    @State private var apps: [InstalledApp] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var searchText = ""
    @State private var selectedApp: InstalledApp?
    @State private var showUninstallConfirm = false
    @State private var isUninstalling = false
    
    // 批量选择相关状态
    @State private var isMultiSelectMode = false
    @State private var selectedApps: Set<String> = []  // 使用 bundleId 作为标识
    @State private var showBatchUninstallConfirm = false
    @State private var batchUninstallProgress: (current: Int, total: Int)?
    
    init(deviceUDID: String, deviceName: String) {
        self.deviceUDID = deviceUDID
        self.deviceName = deviceName
        // 使用 NSLog 确保日志能在 Xcode 控制台显示
        NSLog("[InstalledAppsView] init() 被调用，设备: %@, UDID: %@", deviceName, deviceUDID)
        print("[InstalledAppsView] init() 被调用，设备: \(deviceName), UDID: \(deviceUDID)")
    }
    
    private var filteredApps: [InstalledApp] {
        if searchText.isEmpty {
            return apps
        }
        return apps.filter { app in
            app.bestDisplayName.localizedCaseInsensitiveContains(searchText) ||
            app.bundleId.localizedCaseInsensitiveContains(searchText) ||
            (app.appStoreSeller?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // 标题栏带关闭按钮
            HStack {
                Text("\(deviceName) - 已安装应用")
                    .font(.headline)
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("关闭")
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // 搜索栏和工具栏
            HStack {
                // 搜索框
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜索应用...", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(8)
                
                Spacer()
                
                // 批量选择模式下显示选中数量和操作按钮
                if isMultiSelectMode {
                    HStack(spacing: 12) {
                        Text("已选择 \(selectedApps.count) 项")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        // 全选/取消全选
                        Button {
                            if selectedApps.count == filteredApps.count {
                                selectedApps.removeAll()
                            } else {
                                selectedApps = Set(filteredApps.map { $0.bundleId })
                            }
                        } label: {
                            Text(selectedApps.count == filteredApps.count ? "取消全选" : "全选")
                                .font(.caption)
                        }
                        
                        // 批量卸载按钮
                        Button {
                            showBatchUninstallConfirm = true
                        } label: {
                            Label("批量卸载", systemImage: "trash")
                                .foregroundColor(.red)
                        }
                        .disabled(selectedApps.isEmpty)
                        
                        // 退出选择模式
                        Button {
                            isMultiSelectMode = false
                            selectedApps.removeAll()
                        } label: {
                            Text("完成")
                                .fontWeight(.medium)
                        }
                    }
                } else {
                    // 应用统计信息
                    if !apps.isEmpty {
                        Text("\(apps.count) 个应用")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    // 更多操作菜单
                    Menu {
                        // 批量选择
                        Button {
                            isMultiSelectMode = true
                        } label: {
                            Label("批量选择", systemImage: "checkmark.circle")
                        }
                        .disabled(apps.isEmpty)
                        
                        Divider()
                        
                        // 刷新列表
                        Button {
                            loadApps()
                        } label: {
                            Label("刷新列表", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .padding()
            
            Divider()
            
            // 应用列表
            if isLoading {
                VStack {
                    Spacer()
                    ProgressView()
                        .scaleEffect(1.5)
                    Text("正在加载已安装应用...")
                        .foregroundColor(.secondary)
                        .padding(.top)
                    Spacer()
                }
            } else if let error = errorMessage {
                VStack {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 48))
                        .foregroundColor(.orange)
                    Text("加载失败")
                        .font(.headline)
                        .padding(.top)
                    Text(error)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Button("重试") {
                        loadApps()
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top)
                    Spacer()
                }
            } else if apps.isEmpty {
                VStack {
                    Spacer()
                    Image(systemName: "app.badge.checkmark")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("没有找到已安装的应用")
                        .foregroundColor(.secondary)
                    Spacer()
                }
            } else {
                List(filteredApps, selection: $selectedApp) { app in
                    HStack(spacing: 12) {
                        // 左侧复选框（多选模式下显示）
                        if isMultiSelectMode {
                            Button(action: {
                                toggleAppSelection(app)
                            }) {
                                Image(systemName: selectedApps.contains(app.bundleId) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundColor(selectedApps.contains(app.bundleId) ? .blue : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        
                        AppRowView(app: app)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isMultiSelectMode {
                            toggleAppSelection(app)
                        }
                    }
                    .contextMenu {
                        Button(role: .destructive) {
                            selectedApp = app
                            showUninstallConfirm = true
                        } label: {
                            Label("卸载应用", systemImage: "trash")
                        }
                        
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(app.bundleId, forType: .string)
                        } label: {
                            Label("复制 Bundle ID", systemImage: "doc.on.doc")
                        }
                        
                        if !isMultiSelectMode {
                            Divider()
                            Button {
                                isMultiSelectMode = true
                                selectedApps.insert(app.bundleId)
                            } label: {
                                Label("选择多个应用", systemImage: "checkmark.circle")
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
            
        }
        .frame(minWidth: 400, minHeight: 500)
        .onAppear {
            NSLog("[InstalledAppsView] onAppear 被触发")
            print("[InstalledAppsView] onAppear 被触发")
            loadApps()
        }
        .alert("确认卸载", isPresented: $showUninstallConfirm) {
            Button("取消", role: .cancel) { }
            Button("卸载", role: .destructive) {
                if let app = selectedApp {
                    uninstallApp(app)
                }
            }
        } message: {
            if let app = selectedApp {
                Text("确定要卸载 \"\(app.bestDisplayName)\" 吗？\n\n此操作不可撤销。")
            }
        }
        .alert("确认批量卸载", isPresented: $showBatchUninstallConfirm) {
            Button("取消", role: .cancel) { }
            Button("卸载 \(selectedApps.count) 个应用", role: .destructive) {
                batchUninstallApps()
            }
        } message: {
            let appNames = apps.filter { selectedApps.contains($0.bundleId) }.map { $0.bestDisplayName }
            let displayNames = appNames.prefix(5).joined(separator: "、")
            let suffix = appNames.count > 5 ? "等 \(appNames.count) 个应用" : ""
            Text("确定要卸载以下应用吗？\n\n\(displayNames)\(suffix)\n\n此操作不可撤销。")
        }
        .overlay {
            if isUninstalling {
                Color.black.opacity(0.3)
                VStack {
                    ProgressView()
                        .scaleEffect(1.5)
                    if let progress = batchUninstallProgress {
                        Text("正在卸载 (\(progress.current)/\(progress.total))...")
                            .padding(.top)
                    } else {
                        Text("正在卸载...")
                            .padding(.top)
                    }
                }
                .padding(30)
                .background(Color(nsColor: .windowBackgroundColor))
                .cornerRadius(12)
                .shadow(radius: 10)
            }
        }
    }
    
    private func loadApps() {
        isLoading = true
        errorMessage = nil
        
        NSLog("[InstalledAppsView] loadApps() 开始，设备 UDID: %@", deviceUDID)
        print("[InstalledAppsView] loadApps() 开始，设备 UDID: \(deviceUDID)")
        
        Task {
            // 通过 pymobiledevice3 获取应用列表（包含图标）
            print("[InstalledAppsView] 尝试通过 pymobiledevice3 获取应用列表...")
            let pymobileApps = await loadAppsViaPymobiledevice()
            print("[InstalledAppsView] pymobiledevice3 返回: \(pymobileApps == nil ? "nil" : "\(pymobileApps!.count) 个应用")")
            
            if let pymobileApps = pymobileApps, !pymobileApps.isEmpty {
                // 成功通过 pymobiledevice3 获取到应用列表
                print("[InstalledAppsView] 通过 pymobiledevice3 加载了 \(pymobileApps.count) 个应用")
                
                // 统计图标数量
                let appsWithIcon = pymobileApps.filter { $0.iconBase64 != nil }.count
                print("[InstalledAppsView] 其中 \(appsWithIcon) 个应用有本地图标")
                
                // 转换为 InstalledApp 类型
                let fetchedApps = pymobileApps.map { deviceApp -> InstalledApp in
                    var app = InstalledApp(
                        bundleId: deviceApp.bundleId,
                        version: deviceApp.version,
                        displayName: deviceApp.displayName
                    )
                    // 解码 Base64 图标数据
                    if let base64String = deviceApp.iconBase64,
                       let iconData = Data(base64Encoded: base64String) {
                        app.localIconData = iconData
                    }
                    return app
                }
                
                await MainActor.run {
                    self.apps = fetchedApps
                    self.isLoading = false
                }
                // 完全由 Python 脚本获取图标，不再从 App Store 在线获取
            } else {
                // pymobiledevice3 获取失败时显示错误
                print("[InstalledAppsView] pymobiledevice3 获取失败")
                await MainActor.run {
                    self.errorMessage = "无法获取已安装应用列表，请确保设备已连接并信任此电脑"
                    self.isLoading = false
                }
            }
        }
    }
    
    /// 通过 pymobiledevice3 获取应用列表（包含图标）
    private func loadAppsViaPymobiledevice() async -> [DeviceInstalledApp]? {
        do {
            let deviceApps = try await LibimobiledeviceManager.shared.getInstalledAppsWithIcons(udid: deviceUDID)
            return deviceApps
        } catch {
            print("[InstalledAppsView] pymobiledevice3 获取应用列表失败: \(error)")
            return nil
        }
    }
    
    private func uninstallApp(_ app: InstalledApp) {
        isUninstalling = true
        
        Task {
            do {
                try await LibimobiledeviceManager.shared.uninstallApp(udid: deviceUDID, bundleId: app.bundleId)
                await MainActor.run {
                    self.apps.removeAll { $0.bundleId == app.bundleId }
                    self.isUninstalling = false
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = "卸载失败: \(error.localizedDescription)"
                    self.isUninstalling = false
                }
            }
        }
    }
    
    // MARK: - 批量操作方法
    
    /// 切换应用选择状态
    private func toggleAppSelection(_ app: InstalledApp) {
        if selectedApps.contains(app.bundleId) {
            selectedApps.remove(app.bundleId)
        } else {
            selectedApps.insert(app.bundleId)
        }
    }
    
    /// 批量卸载选中的应用
    private func batchUninstallApps() {
        let appsToUninstall = apps.filter { selectedApps.contains($0.bundleId) }
        guard !appsToUninstall.isEmpty else { return }
        
        isUninstalling = true
        batchUninstallProgress = (current: 0, total: appsToUninstall.count)
        
        Task {
            var failedApps: [String] = []
            
            for (index, app) in appsToUninstall.enumerated() {
                await MainActor.run {
                    batchUninstallProgress = (current: index + 1, total: appsToUninstall.count)
                }
                
                do {
                    try await LibimobiledeviceManager.shared.uninstallApp(udid: deviceUDID, bundleId: app.bundleId)
                    await MainActor.run {
                        self.apps.removeAll { $0.bundleId == app.bundleId }
                        self.selectedApps.remove(app.bundleId)
                    }
                } catch {
                    failedApps.append(app.bestDisplayName)
                }
            }
            
            await MainActor.run {
                self.isUninstalling = false
                self.batchUninstallProgress = nil
                self.isMultiSelectMode = false
                
                if !failedApps.isEmpty {
                    let failedList = failedApps.prefix(5).joined(separator: "、")
                    let suffix = failedApps.count > 5 ? "等 \(failedApps.count) 个应用" : ""
                    self.errorMessage = "部分应用卸载失败: \(failedList)\(suffix)"
                }
            }
        }
    }
}

/// 应用行视图
struct AppRowView: View {
    let app: InstalledApp
    
    var body: some View {
        HStack(spacing: 12) {
            // 应用图标 - 优先使用本地图标
            AppIconView(iconURL: app.iconURL, localIconData: app.localIconData)
                .frame(width: 40, height: 40)
            
            VStack(alignment: .leading, spacing: 2) {
                // 使用 bestDisplayName（优先使用 App Store 名称）
                Text(app.bestDisplayName)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                
                // 显示开发商（如果有）或 Bundle ID
                if let seller = app.appStoreSeller, !seller.isEmpty {
                    Text(seller)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                } else {
                    Text(app.bundleId)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            
            Spacer()
            
            Text("v\(app.version)")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(4)
        }
        .padding(.vertical, 4)
    }
}

/// 应用图标视图（异步加载）
struct AppIconView: View {
    let iconURL: URL?
    let localIconData: Data?
    
    init(iconURL: URL?, localIconData: Data? = nil) {
        self.iconURL = iconURL
        self.localIconData = localIconData
    }
    
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.accentColor.opacity(0.1))
            
            // 优先使用本地图标数据
            if let data = localIconData, let nsImage = NSImage(data: data) {
                Image(nsImage: nsImage)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .cornerRadius(8)
            } else if let url = iconURL {
                // 其次使用远程 URL - 使用缓存来避免重复加载
                CachedAsyncImage(url: url)
            } else {
                // 没有任何图标来源时显示默认图标
                Image(systemName: "app.fill")
                    .foregroundColor(.accentColor)
            }
        }
    }
}

/// 缓存的异步图片视图
struct CachedAsyncImage: View {
    let url: URL
    @State private var image: NSImage?
    @State private var isLoading = true
    @State private var loadFailed = false
    @State private var hasStartedLoading = false
    
    // 简单的内存缓存（使用 actor 来保证线程安全）
    private static let cache = ImageCache()
    
    var body: some View {
        Group {
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .cornerRadius(8)
            } else if loadFailed {
                Image(systemName: "app.fill")
                    .foregroundColor(.accentColor)
            } else if isLoading {
                ProgressView()
                    .scaleEffect(0.5)
            } else {
                Image(systemName: "app.fill")
                    .foregroundColor(.accentColor)
            }
        }
        .onAppear {
            // 只在首次出现时加载
            if !hasStartedLoading {
                hasStartedLoading = true
                loadImage()
            }
        }
    }
    
    private func loadImage() {
        isLoading = true
        Task {
            // 先检查缓存
            if let cached = await CachedAsyncImage.cache.get(url) {
                await MainActor.run {
                    self.image = cached
                    self.isLoading = false
                }
                return
            }
            
            // 异步加载图片
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                if let nsImage = NSImage(data: data) {
                    // 缓存图片
                    await CachedAsyncImage.cache.set(url, image: nsImage)
                    
                    await MainActor.run {
                        self.image = nsImage
                        self.isLoading = false
                    }
                } else {
                    await MainActor.run {
                        self.loadFailed = true
                        self.isLoading = false
                    }
                }
            } catch {
                await MainActor.run {
                    self.loadFailed = true
                    self.isLoading = false
                }
            }
        }
    }
}

/// 线程安全的图片缓存
private actor ImageCache {
    private var cache: [URL: NSImage] = [:]
    
    func get(_ url: URL) -> NSImage? {
        return cache[url]
    }
    
    func set(_ url: URL, image: NSImage) {
        cache[url] = image
    }
}

// MARK: - 系统日志视图

/// 系统日志实时查看视图
struct SyslogView: View {
    let deviceUDID: String
    let deviceName: String
    @Environment(\.dismiss) private var dismiss
    
    @State private var logLines: [LogLine] = []
    @State private var isRunning = false
    @State private var process: Process?
    @State private var searchText = ""
    @State private var autoScroll = true
    @State private var filterLevel: LogLevel = .all
    
    private var filteredLogs: [LogLine] {
        var result = logLines
        
        if filterLevel != .all {
            result = result.filter { $0.level == filterLevel }
        }
        
        if !searchText.isEmpty {
            result = result.filter { $0.content.localizedCaseInsensitiveContains(searchText) }
        }
        
        return result
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // 标题栏带关闭按钮
            HStack {
                Text("\(deviceName) - 系统日志")
                    .font(.headline)
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("关闭")
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // 工具栏
            HStack {
                // 搜索框
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("搜索日志...", text: $searchText)
                        .textFieldStyle(.plain)
                    if !searchText.isEmpty {
                        Button(action: { searchText = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(6)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(6)
                .frame(maxWidth: 200)
                
                // 过滤级别
                Picker("级别", selection: $filterLevel) {
                    ForEach(LogLevel.allCases, id: \.self) { level in
                        Text(level.displayName).tag(level)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 100)
                
                Spacer()
                
                // 自动滚动开关
                Toggle(isOn: $autoScroll) {
                    Image(systemName: "arrow.down.to.line")
                }
                .toggleStyle(.button)
                .help("自动滚动到最新日志")
                
                // 清空日志
                Button(action: { logLines.removeAll() }) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("清空日志")
                
                // 开始/停止按钮
                Button(action: toggleSyslog) {
                    Image(systemName: isRunning ? "stop.fill" : "play.fill")
                    Text(isRunning ? "停止" : "开始")
                }
                .buttonStyle(.borderedProminent)
                .tint(isRunning ? .red : .accentColor)
            }
            .padding()
            
            Divider()
            
            // 日志内容
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(filteredLogs) { line in
                            LogLineView(line: line)
                                .id(line.id)
                        }
                    }
                    .padding(.horizontal)
                }
                .onChange(of: logLines.count) { oldValue, newValue in
                    if autoScroll, let lastLine = filteredLogs.last {
                        withAnimation {
                            proxy.scrollTo(lastLine.id, anchor: .bottom)
                        }
                    }
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
            
            Divider()
            
            // 状态栏
            HStack {
                Circle()
                    .fill(isRunning ? .green : .gray)
                    .frame(width: 8, height: 8)
                Text(isRunning ? "正在监听日志..." : "已停止")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                Text("\(logLines.count) 条日志")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .frame(minWidth: 600, minHeight: 400)
        .onDisappear {
            stopSyslog()
        }
    }
    
    private func toggleSyslog() {
        if isRunning {
            stopSyslog()
        } else {
            startSyslog()
        }
    }
    
    private func startSyslog() {
        Task {
            do {
                isRunning = true
                process = try await LibimobiledeviceManager.shared.startSyslog(udid: deviceUDID) { output in
                    let lines = output.components(separatedBy: "\n")
                    for line in lines where !line.isEmpty {
                        let logLine = LogLine(content: line)
                        // 确保在主线程更新 UI 状态
                        DispatchQueue.main.async {
                            self.logLines.append(logLine)
                            
                            // 限制日志条数，避免内存占用过多
                            if self.logLines.count > 10000 {
                                self.logLines.removeFirst(1000)
                            }
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    isRunning = false
                    logLines.append(LogLine(content: "错误: \(error.localizedDescription)", level: .error))
                }
            }
        }
    }
    
    private func stopSyslog() {
        process?.terminate()
        process = nil
        isRunning = false
    }
}

/// 日志行
struct LogLine: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let content: String
    let level: LogLevel
    
    init(content: String, level: LogLevel? = nil) {
        self.content = content
        
        if let level = level {
            self.level = level
        } else {
            // 自动检测日志级别
            let lowercased = content.lowercased()
            if lowercased.contains("error") || lowercased.contains("fail") {
                self.level = .error
            } else if lowercased.contains("warning") || lowercased.contains("warn") {
                self.level = .warning
            } else if lowercased.contains("debug") {
                self.level = .debug
            } else {
                self.level = .info
            }
        }
    }
}

/// 日志级别
enum LogLevel: String, CaseIterable {
    case all
    case error
    case warning
    case info
    case debug
    
    var displayName: String {
        switch self {
        case .all: return "全部"
        case .error: return "错误"
        case .warning: return "警告"
        case .info: return "信息"
        case .debug: return "调试"
        }
    }
    
    var color: Color {
        switch self {
        case .all: return .primary
        case .error: return .red
        case .warning: return .orange
        case .info: return .primary
        case .debug: return .gray
        }
    }
}

/// 日志行视图
struct LogLineView: View {
    let line: LogLine
    
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(line.timestamp, style: .time)
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: 70, alignment: .leading)
            
            Circle()
                .fill(line.level.color)
                .frame(width: 6, height: 6)
                .padding(.top, 4)
            
            Text(line.content)
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(line.level.color)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - 设备信息视图

/// 设备详细信息视图
struct DeviceInfoView: View {
    let deviceUDID: String
    let deviceName: String
    @Environment(\.dismiss) private var dismiss
    
    @State private var deviceInfo: String = ""
    @State private var isLoading = true
    @State private var errorMessage: String?
    
    var body: some View {
        VStack(spacing: 0) {
            // 标题栏带关闭按钮
            HStack {
                Text("\(deviceName) - 设备信息")
                    .font(.headline)
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("关闭")
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            if isLoading {
                VStack {
                    Spacer()
                    ProgressView()
                        .scaleEffect(1.5)
                    Text("正在获取设备信息...")
                        .foregroundColor(.secondary)
                        .padding(.top)
                    Spacer()
                }
            } else if let error = errorMessage {
                VStack {
                    Spacer()
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 48))
                        .foregroundColor(.orange)
                    Text("获取失败")
                        .font(.headline)
                        .padding(.top)
                    Text(error)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Button("重试") {
                        loadDeviceInfo()
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.top)
                    Spacer()
                }
            } else {
                ScrollView {
                    Text(deviceInfo)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .background(Color(nsColor: .textBackgroundColor))
                
                Divider()
                
                HStack {
                    Spacer()
                    
                    Button("复制信息") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(deviceInfo, forType: .string)
                    }
                    .buttonStyle(.borderless)
                    
                    Button(action: loadDeviceInfo) {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                }
                .padding()
            }
        }
        .frame(minWidth: 400, minHeight: 400)
        .onAppear {
            loadDeviceInfo()
        }
    }
    
    private func loadDeviceInfo() {
        isLoading = true
        errorMessage = nil
        
        Task {
            do {
                let info = try await LibimobiledeviceManager.shared.getDeviceInfo(udid: deviceUDID)
                await MainActor.run {
                    self.deviceInfo = info
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                    self.isLoading = false
                }
            }
        }
    }
}

// MARK: - 文件管理视图

/// 设备文件管理器视图
/// 使用 ifuse 挂载设备文件系统进行浏览和管理
struct FileManagerView: View {
    let deviceUDID: String
    let deviceName: String
    @Environment(\.dismiss) private var dismiss
    
    // 状态
    @State private var isMounted = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var currentPath: String = "/"
    @State private var files: [DeviceFile] = []
    @State private var selectedFiles: Set<String> = []
    @State private var isMultiSelectMode = false
    @State private var navigationPath: [String] = []
    
    // 依赖检查
    @State private var ifuseInstalled = false
    @State private var macFuseInstalled = false
    @State private var dependencyCheckDone = false
    
    // 挂载点路径
    private var mountPoint: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library")
            .appendingPathComponent("Application Support")
            .appendingPathComponent("IPATool")
            .appendingPathComponent("Mount")
            .appendingPathComponent(deviceUDID)
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // 标题栏
            HStack {
                Text("\(deviceName) - 文件管理")
                    .font(.headline)
                Spacer()
                
                // 挂载状态指示
                if isMounted {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 8, height: 8)
                        Text("已挂载")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }
                
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("关闭")
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // 主内容区
            if !dependencyCheckDone || isLoading {
                // 加载中
                VStack {
                    Spacer()
                    ProgressView()
                        .scaleEffect(1.5)
                    Text(dependencyCheckDone ? "正在处理..." : "正在检查依赖...")
                        .foregroundColor(.secondary)
                        .padding(.top)
                    Spacer()
                }
            } else if !ifuseInstalled || !macFuseInstalled {
                // 依赖未安装提示
                dependencyMissingView
            } else if let error = errorMessage {
                // 错误视图
                errorView(error)
            } else if !isMounted {
                // 未挂载视图
                unmountedView
            } else {
                // 文件浏览器
                fileBrowserView
            }
        }
        .frame(minWidth: 600, minHeight: 500)
        .onAppear {
            checkDependencies()
        }
        .onDisappear {
            // 视图关闭时卸载
            if isMounted {
                Task {
                    await unmountDevice()
                }
            }
        }
    }
    
    // MARK: - 依赖缺失视图
    
    private var dependencyMissingView: some View {
        VStack(spacing: 20) {
            Spacer()
            
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundColor(.orange)
            
            Text("需要安装依赖")
                .font(.title2)
                .fontWeight(.semibold)
            
            VStack(alignment: .leading, spacing: 12) {
                // macFUSE 状态
                HStack {
                    Image(systemName: macFuseInstalled ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundColor(macFuseInstalled ? .green : .red)
                    Text("macFUSE")
                        .fontWeight(.medium)
                    Spacer()
                    if !macFuseInstalled {
                        Link("下载", destination: URL(string: "https://osxfuse.github.io/")!)
                            .font(.caption)
                    }
                }
                
                // ifuse 状态
                HStack {
                    Image(systemName: ifuseInstalled ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundColor(ifuseInstalled ? .green : .red)
                    Text("ifuse")
                        .fontWeight(.medium)
                    Spacer()
                    if !ifuseInstalled {
                        Text("brew install ifuse")
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .cornerRadius(4)
                    }
                }
            }
            .padding()
            .frame(maxWidth: 400)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(12)
            
            Text("安装说明")
                .font(.headline)
                .padding(.top)
            
            VStack(alignment: .leading, spacing: 8) {
                Text("1. 首先安装 macFUSE（需要重启电脑）")
                Text("2. 然后在终端运行: brew install ifuse")
                Text("3. 重新打开此功能")
            }
            .font(.caption)
            .foregroundColor(.secondary)
            
            HStack(spacing: 12) {
                Button("刷新检查") {
                    checkDependencies()
                }
                
                Button("复制安装命令") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("brew install ifuse", forType: .string)
                }
            }
            .padding(.top)
            
            Spacer()
        }
        .padding()
    }
    
    // MARK: - 错误视图
    
    private func errorView(_ error: String) -> some View {
        VStack(spacing: 16) {
            Spacer()
            
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 48))
                .foregroundColor(.orange)
            
            Text("操作失败")
                .font(.headline)
            
            Text(error)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            Button("重试") {
                errorMessage = nil
                if !isMounted {
                    Task {
                        await mountDevice()
                    }
                } else {
                    loadFiles()
                }
            }
            .buttonStyle(.borderedProminent)
            
            Spacer()
        }
    }
    
    // MARK: - 未挂载视图
    
    private var unmountedView: some View {
        VStack(spacing: 20) {
            Spacer()
            
            Image(systemName: "externaldrive.badge.plus")
                .font(.system(size: 48))
                .foregroundColor(.blue)
            
            Text("挂载设备文件系统")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text("点击下方按钮挂载设备，即可浏览和管理设备上的文件")
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            
            VStack(alignment: .leading, spacing: 8) {
                Label("支持浏览设备媒体文件", systemImage: "photo")
                Label("支持上传和下载文件", systemImage: "arrow.up.arrow.down")
                Label("支持删除文件", systemImage: "trash")
            }
            .font(.caption)
            .foregroundColor(.secondary)
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(8)
            
            Button {
                Task {
                    await mountDevice()
                }
            } label: {
                Label("挂载设备", systemImage: "externaldrive.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            
            Spacer()
        }
    }
    
    // MARK: - 文件浏览器视图
    
    private var fileBrowserView: some View {
        VStack(spacing: 0) {
            // 路径导航栏
            HStack {
                // 返回按钮
                Button {
                    goBack()
                } label: {
                    Image(systemName: "chevron.left")
                }
                .disabled(navigationPath.isEmpty)
                .buttonStyle(.borderless)
                
                // 路径面包屑
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        Button {
                            navigateTo("/")
                        } label: {
                            Image(systemName: "house")
                        }
                        .buttonStyle(.borderless)
                        
                        ForEach(Array(pathComponents.enumerated()), id: \.offset) { index, component in
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                            
                            Button(component) {
                                let path = "/" + pathComponents.prefix(index + 1).joined(separator: "/")
                                navigateTo(path)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                
                Spacer()
                
                // 操作按钮
                if isMultiSelectMode {
                    Text("已选择 \(selectedFiles.count) 项")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Button {
                        downloadSelectedFiles()
                    } label: {
                        Image(systemName: "arrow.down.circle")
                    }
                    .disabled(selectedFiles.isEmpty)
                    .help("下载选中文件")
                    
                    Button {
                        deleteSelectedFiles()
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(.red)
                    }
                    .disabled(selectedFiles.isEmpty)
                    .help("删除选中文件")
                    
                    Button("完成") {
                        isMultiSelectMode = false
                        selectedFiles.removeAll()
                    }
                } else {
                    Button {
                        isMultiSelectMode = true
                    } label: {
                        Image(systemName: "checkmark.circle")
                    }
                    .help("批量选择")
                    
                    Button {
                        uploadFile()
                    } label: {
                        Image(systemName: "arrow.up.circle")
                    }
                    .help("上传文件")
                    
                    Button {
                        loadFiles()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("刷新")
                }
                
                // 在 Finder 中打开
                Button {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: mountPoint.appendingPathComponent(currentPath).path)
                } label: {
                    Image(systemName: "folder")
                }
                .help("在 Finder 中打开")
                
                // 卸载按钮
                Button {
                    Task {
                        await unmountDevice()
                    }
                } label: {
                    Image(systemName: "eject")
                }
                .help("卸载设备")
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
            
            Divider()
            
            // 文件列表
            if files.isEmpty {
                VStack {
                    Spacer()
                    Image(systemName: "folder")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("此文件夹为空")
                        .foregroundColor(.secondary)
                    Spacer()
                }
            } else {
                List(files) { file in
                    HStack(spacing: 12) {
                        // 选择框
                        if isMultiSelectMode {
                            Button {
                                toggleFileSelection(file)
                            } label: {
                                Image(systemName: selectedFiles.contains(file.path) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(selectedFiles.contains(file.path) ? .blue : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        
                        // 文件图标
                        Image(systemName: file.isDirectory ? "folder.fill" : file.iconName)
                            .font(.title2)
                            .foregroundColor(file.isDirectory ? .blue : .secondary)
                            .frame(width: 32)
                        
                        // 文件信息
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name)
                                .lineLimit(1)
                            
                            if !file.isDirectory {
                                Text(file.formattedSize)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        Spacer()
                        
                        // 修改日期
                        Text(file.formattedDate)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if isMultiSelectMode {
                            toggleFileSelection(file)
                        } else if file.isDirectory {
                            navigateTo(file.path)
                        }
                    }
                    .contextMenu {
                        if file.isDirectory {
                            Button {
                                navigateTo(file.path)
                            } label: {
                                Label("打开", systemImage: "folder")
                            }
                        } else {
                            Button {
                                downloadFile(file)
                            } label: {
                                Label("下载", systemImage: "arrow.down.circle")
                            }
                        }
                        
                        Divider()
                        
                        Button {
                            NSWorkspace.shared.selectFile(mountPoint.appendingPathComponent(file.path).path, inFileViewerRootedAtPath: "")
                        } label: {
                            Label("在 Finder 中显示", systemImage: "folder")
                        }
                        
                        Divider()
                        
                        Button(role: .destructive) {
                            deleteFile(file)
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
                .listStyle(.plain)
            }
            
            // 底部状态栏
            Divider()
            HStack {
                Text("\(files.count) 个项目")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text("挂载点: \(mountPoint.path)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }
    
    // MARK: - 路径组件
    
    private var pathComponents: [String] {
        currentPath.split(separator: "/").map(String.init)
    }
    
    // MARK: - 方法
    
    /// 检查依赖
    private func checkDependencies() {
        isLoading = true
        
        Task {
            // 检查 ifuse
            let ifusePaths = ["/opt/homebrew/bin/ifuse", "/usr/local/bin/ifuse"]
            let ifuseFound = ifusePaths.contains { FileManager.default.fileExists(atPath: $0) }
            
            // 检查 macFUSE（通过检查库文件）
            let fusePaths = [
                "/Library/Filesystems/macfuse.fs",
                "/usr/local/lib/libfuse.dylib",
                "/opt/homebrew/lib/libfuse.dylib"
            ]
            let fuseFound = fusePaths.contains { FileManager.default.fileExists(atPath: $0) }
            
            await MainActor.run {
                ifuseInstalled = ifuseFound
                macFuseInstalled = fuseFound
                dependencyCheckDone = true
                isLoading = false
            }
        }
    }
    
    /// 挂载设备
    private func mountDevice() async {
        await MainActor.run {
            isLoading = true
            errorMessage = nil
        }
        
        do {
            // 创建挂载点目录
            try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
            
            // 获取 ifuse 路径
            let ifusePath = ["/opt/homebrew/bin/ifuse", "/usr/local/bin/ifuse"]
                .first { FileManager.default.fileExists(atPath: $0) }
            
            guard let ifuse = ifusePath else {
                throw NSError(domain: "FileManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "ifuse 未找到"])
            }
            
            // 执行挂载命令
            let process = Process()
            process.executableURL = URL(fileURLWithPath: ifuse)
            process.arguments = ["-u", deviceUDID, mountPoint.path]
            
            let errorPipe = Pipe()
            process.standardError = errorPipe
            
            try process.run()
            process.waitUntilExit()
            
            if process.terminationStatus != 0 {
                let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                let errorString = String(data: errorData, encoding: .utf8) ?? "未知错误"
                throw NSError(domain: "FileManager", code: Int(process.terminationStatus), 
                             userInfo: [NSLocalizedDescriptionKey: "挂载失败: \(errorString)"])
            }
            
            await MainActor.run {
                isMounted = true
                isLoading = false
                currentPath = "/"
                loadFiles()
            }
        } catch {
            await MainActor.run {
                errorMessage = error.localizedDescription
                isLoading = false
            }
        }
    }
    
    /// 卸载设备
    private func unmountDevice() async {
        await MainActor.run {
            isLoading = true
        }
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/umount")
        process.arguments = [mountPoint.path]
        
        try? process.run()
        process.waitUntilExit()
        
        await MainActor.run {
            isMounted = false
            isLoading = false
            files = []
            currentPath = "/"
            navigationPath = []
        }
    }
    
    /// 加载文件列表
    private func loadFiles() {
        let fullPath = mountPoint.appendingPathComponent(currentPath)
        
        do {
            let contents = try FileManager.default.contentsOfDirectory(
                at: fullPath,
                includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            
            files = contents.compactMap { url -> DeviceFile? in
                let resourceValues = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                let isDirectory = resourceValues?.isDirectory ?? false
                let size = resourceValues?.fileSize ?? 0
                let modDate = resourceValues?.contentModificationDate ?? Date()
                
                let relativePath = url.path.replacingOccurrences(of: mountPoint.path, with: "")
                
                return DeviceFile(
                    name: url.lastPathComponent,
                    path: relativePath,
                    isDirectory: isDirectory,
                    size: Int64(size),
                    modificationDate: modDate
                )
            }.sorted { file1, file2 in
                // 文件夹优先，然后按名称排序
                if file1.isDirectory != file2.isDirectory {
                    return file1.isDirectory
                }
                return file1.name.localizedCaseInsensitiveCompare(file2.name) == .orderedAscending
            }
        } catch {
            errorMessage = "加载文件列表失败: \(error.localizedDescription)"
        }
    }
    
    /// 导航到指定路径
    private func navigateTo(_ path: String) {
        if path != currentPath {
            navigationPath.append(currentPath)
        }
        currentPath = path
        selectedFiles.removeAll()
        loadFiles()
    }
    
    /// 返回上一级
    private func goBack() {
        if let previousPath = navigationPath.popLast() {
            currentPath = previousPath
            selectedFiles.removeAll()
            loadFiles()
        }
    }
    
    /// 切换文件选择
    private func toggleFileSelection(_ file: DeviceFile) {
        if selectedFiles.contains(file.path) {
            selectedFiles.remove(file.path)
        } else {
            selectedFiles.insert(file.path)
        }
    }
    
    /// 下载文件
    private func downloadFile(_ file: DeviceFile) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = file.name
        panel.canCreateDirectories = true
        
        panel.begin { response in
            if response == .OK, let url = panel.url {
                let sourcePath = mountPoint.appendingPathComponent(file.path)
                do {
                    try FileManager.default.copyItem(at: sourcePath, to: url)
                    NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
                } catch {
                    self.errorMessage = "下载失败: \(error.localizedDescription)"
                }
            }
        }
    }
    
    /// 下载选中的文件
    private func downloadSelectedFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "选择保存位置"
        
        panel.begin { response in
            if response == .OK, let url = panel.url {
                for path in selectedFiles {
                    let file = files.first { $0.path == path }
                    guard let file = file, !file.isDirectory else { continue }
                    
                    let sourcePath = mountPoint.appendingPathComponent(file.path)
                    let destPath = url.appendingPathComponent(file.name)
                    
                    do {
                        try FileManager.default.copyItem(at: sourcePath, to: destPath)
                    } catch {
                        self.errorMessage = "下载 \(file.name) 失败: \(error.localizedDescription)"
                    }
                }
                NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path)
                selectedFiles.removeAll()
                isMultiSelectMode = false
            }
        }
    }
    
    /// 上传文件
    private func uploadFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = "上传"
        
        panel.begin { response in
            if response == .OK {
                let destDir = mountPoint.appendingPathComponent(currentPath)
                
                for url in panel.urls {
                    let destPath = destDir.appendingPathComponent(url.lastPathComponent)
                    
                    do {
                        try FileManager.default.copyItem(at: url, to: destPath)
                    } catch {
                        self.errorMessage = "上传 \(url.lastPathComponent) 失败: \(error.localizedDescription)"
                    }
                }
                loadFiles()
            }
        }
    }
    
    /// 删除文件
    private func deleteFile(_ file: DeviceFile) {
        let sourcePath = mountPoint.appendingPathComponent(file.path)
        
        do {
            try FileManager.default.removeItem(at: sourcePath)
            loadFiles()
        } catch {
            errorMessage = "删除失败: \(error.localizedDescription)"
        }
    }
    
    /// 删除选中的文件
    private func deleteSelectedFiles() {
        for path in selectedFiles {
            let sourcePath = mountPoint.appendingPathComponent(path)
            try? FileManager.default.removeItem(at: sourcePath)
        }
        selectedFiles.removeAll()
        isMultiSelectMode = false
        loadFiles()
    }
}

/// 设备文件模型
struct DeviceFile: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modificationDate: Date
    
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: modificationDate)
    }
    
    var iconName: String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "jpg", "jpeg", "png", "gif", "heic", "heif":
            return "photo"
        case "mp4", "mov", "m4v", "avi":
            return "video"
        case "mp3", "m4a", "wav", "aac":
            return "music.note"
        case "pdf":
            return "doc.text"
        case "zip", "rar", "7z":
            return "doc.zipper"
        case "txt", "md", "json", "xml":
            return "doc.plaintext"
        default:
            return "doc"
        }
    }
}

// MARK: - 备份与恢复视图

/// 备份与恢复视图
struct BackupRestoreView: View {
    let deviceUDID: String
    let deviceName: String
    @Environment(\.dismiss) private var dismiss
    
    // 状态
    @State private var isBackingUp = false
    @State private var isRestoring = false
    @State private var backupProcess: Process?
    @State private var restoreProcess: Process?
    @State private var progressLog: [String] = []
    @State private var errorMessage: String?
    @State private var showRestorePanel = false
    @State private var selectedBackupPath: URL?
    @State private var autoScroll = true
    
    // 备份目录
    private var backupDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents")
            .appendingPathComponent("IPATool")
            .appendingPathComponent("Backups")
            .appendingPathComponent(deviceName.replacingOccurrences(of: " ", with: "_"))
    }
    
    // 已有的备份列表
    @State private var existingBackups: [BackupInfo] = []
    
    var body: some View {
        VStack(spacing: 0) {
            // 标题栏
            HStack {
                Text("\(deviceName) - 备份与恢复")
                    .font(.headline)
                Spacer()
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("关闭")
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))
            
            Divider()
            
            // 主内容区
            if isBackingUp || isRestoring {
                // 进行中的操作视图
                operationInProgressView
            } else {
                // 操作选择视图
                operationSelectionView
            }
        }
        .frame(minWidth: 600, minHeight: 500)
        .onAppear {
            loadExistingBackups()
        }
        .onDisappear {
            // 关闭时终止进程
            backupProcess?.terminate()
            restoreProcess?.terminate()
        }
    }
    
    // MARK: - 进行中的操作视图
    
    private var operationInProgressView: some View {
        VStack(spacing: 0) {
            // 操作状态
            HStack {
                ProgressView()
                    .scaleEffect(0.8)
                Text(isBackingUp ? "正在备份设备..." : "正在恢复设备...")
                    .font(.headline)
                Spacer()
                
                Button("取消") {
                    cancelOperation()
                }
                .buttonStyle(.bordered)
            }
            .padding()
            .background(Color.blue.opacity(0.1))
            
            Divider()
            
            // 日志输出
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(progressLog.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(lineColor(for: line))
                                .textSelection(.enabled)
                                .id(index)
                        }
                    }
                    .padding()
                }
                .background(Color(nsColor: .textBackgroundColor))
                .onChange(of: progressLog.count) { oldValue, newValue in
                    if autoScroll {
                        withAnimation {
                            proxy.scrollTo(progressLog.count - 1, anchor: .bottom)
                        }
                    }
                }
            }
            
            // 状态栏
            Divider()
            HStack {
                Toggle(isOn: $autoScroll) {
                    Text("自动滚动")
                        .font(.caption)
                }
                .toggleStyle(.checkbox)
                
                Spacer()
                
                Text("\(progressLog.count) 行日志")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }
    
    // MARK: - 操作选择视图
    
    private var operationSelectionView: some View {
        VStack(spacing: 20) {
            // 备份部分
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "arrow.up.doc")
                        .font(.title2)
                        .foregroundColor(.blue)
                    Text("备份设备")
                        .font(.title3)
                        .fontWeight(.semibold)
                    Spacer()
                }
                
                Text("将设备数据完整备份到本地电脑，包括应用数据、照片、联系人等。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("备份保存位置:")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(backupDirectory.path)
                            .font(.caption)
                            .foregroundColor(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    
                    Spacer()
                    
                    Button("选择位置") {
                        selectBackupLocation()
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(8)
                
                HStack {
                    Spacer()
                    Button {
                        startBackup()
                    } label: {
                        Label("开始备份", systemImage: "arrow.up.doc.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.blue.opacity(0.3), lineWidth: 1)
            )
            
            // 恢复部分
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "arrow.down.doc")
                        .font(.title2)
                        .foregroundColor(.orange)
                    Text("恢复设备")
                        .font(.title3)
                        .fontWeight(.semibold)
                    Spacer()
                }
                
                Text("从备份恢复设备数据。请确保设备已解锁并信任此电脑。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                // 已有备份列表
                if existingBackups.isEmpty {
                    HStack {
                        Image(systemName: "tray")
                            .foregroundColor(.secondary)
                        Text("暂无可用备份")
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("选择其他备份") {
                            selectBackupToRestore()
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding()
                    .background(Color(nsColor: .controlBackgroundColor))
                    .cornerRadius(8)
                } else {
                    VStack(spacing: 8) {
                        ForEach(existingBackups) { backup in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(backup.name)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                    Text(backup.formattedDate)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                
                                Spacer()
                                
                                Text(backup.formattedSize)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                
                                Button("恢复") {
                                    selectedBackupPath = backup.path
                                    startRestore(from: backup.path)
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding()
                            .background(Color(nsColor: .controlBackgroundColor))
                            .cornerRadius(8)
                        }
                    }
                    
                    HStack {
                        Spacer()
                        Button("选择其他备份") {
                            selectBackupToRestore()
                        }
                        .buttonStyle(.bordered)
                        
                        Button {
                            NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: backupDirectory.path)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.bordered)
                        .help("在 Finder 中打开备份目录")
                    }
                }
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.orange.opacity(0.3), lineWidth: 1)
            )
            
            Spacer()
            
            // 错误信息
            if let error = errorMessage {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundColor(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                    Spacer()
                    Button("关闭") {
                        errorMessage = nil
                    }
                    .buttonStyle(.borderless)
                }
                .padding()
                .background(Color.red.opacity(0.1))
                .cornerRadius(8)
            }
        }
        .padding()
    }
    
    // MARK: - 辅助方法
    
    /// 根据日志内容返回颜色
    private func lineColor(for line: String) -> Color {
        let lowercased = line.lowercased()
        if lowercased.contains("error") || lowercased.contains("fail") {
            return .red
        } else if lowercased.contains("warning") || lowercased.contains("warn") {
            return .orange
        } else if lowercased.contains("success") || lowercased.contains("complete") {
            return .green
        }
        return .primary
    }
    
    /// 加载已有备份
    private func loadExistingBackups() {
        existingBackups = []
        
        guard FileManager.default.fileExists(atPath: backupDirectory.path) else { return }
        
        do {
            let contents = try FileManager.default.contentsOfDirectory(
                at: backupDirectory,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey, .totalFileAllocatedSizeKey],
                options: [.skipsHiddenFiles]
            )
            
            for url in contents {
                let resourceValues = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentModificationDateKey])
                guard resourceValues?.isDirectory == true else { continue }
                
                // 计算目录大小
                let size = directorySize(at: url)
                let modDate = resourceValues?.contentModificationDate ?? Date()
                
                existingBackups.append(BackupInfo(
                    name: url.lastPathComponent,
                    path: url,
                    date: modDate,
                    size: size
                ))
            }
            
            // 按日期排序，最新的在前
            existingBackups.sort { $0.date > $1.date }
        } catch {
            print("加载备份列表失败: \(error)")
        }
    }
    
    /// 计算目录大小
    private func directorySize(at url: URL) -> Int64 {
        var size: Int64 = 0
        let resourceKeys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: resourceKeys,
            options: [],
            errorHandler: nil
        ) else { return 0 }
        
        for case let fileURL as URL in enumerator {
            guard let resourceValues = try? fileURL.resourceValues(forKeys: Set(resourceKeys)),
                  resourceValues.isRegularFile == true,
                  let fileSize = resourceValues.totalFileAllocatedSize else { continue }
            size += Int64(fileSize)
        }
        
        return size
    }
    
    /// 选择备份位置
    private func selectBackupLocation() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "选择备份位置"
        
        panel.begin { response in
            if response == .OK, let _ = panel.url {
                // 这里可以更新备份位置
                // 由于 backupDirectory 是计算属性，需要添加状态变量来支持自定义位置
            }
        }
    }
    
    /// 选择要恢复的备份
    private func selectBackupToRestore() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.prompt = "选择备份"
        panel.message = "选择要恢复的备份目录"
        
        panel.begin { response in
            if response == .OK, let url = panel.url {
                startRestore(from: url)
            }
        }
    }
    
    /// 开始备份
    private func startBackup() {
        isBackingUp = true
        progressLog = []
        errorMessage = nil
        
        Task {
            do {
                // 创建备份目录
                try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
                
                backupProcess = try await LibimobiledeviceManager.shared.backupDevice(
                    udid: deviceUDID,
                    outputDirectory: backupDirectory
                ) { output in
                    let lines = output.components(separatedBy: "\n")
                    for line in lines where !line.isEmpty {
                        // 确保在主线程更新 UI 状态
                        DispatchQueue.main.async {
                            self.progressLog.append(line)
                        }
                    }
                }
                
                // 等待进程结束
                backupProcess?.waitUntilExit()
                
                await MainActor.run {
                    if backupProcess?.terminationStatus == 0 {
                        progressLog.append("✅ 备份完成!")
                    } else {
                        progressLog.append("❌ 备份失败，退出代码: \(backupProcess?.terminationStatus ?? -1)")
                    }
                    isBackingUp = false
                    loadExistingBackups()
                }
            } catch {
                await MainActor.run {
                    errorMessage = "备份失败: \(error.localizedDescription)"
                    isBackingUp = false
                }
            }
        }
    }
    
    /// 开始恢复
    private func startRestore(from backupPath: URL) {
        isRestoring = true
        progressLog = []
        errorMessage = nil
        
        Task {
            do {
                restoreProcess = try await LibimobiledeviceManager.shared.restoreDevice(
                    udid: deviceUDID,
                    backupDirectory: backupPath
                ) { output in
                    let lines = output.components(separatedBy: "\n")
                    for line in lines where !line.isEmpty {
                        // 确保在主线程更新 UI 状态
                        DispatchQueue.main.async {
                            self.progressLog.append(line)
                        }
                    }
                }
                
                // 等待进程结束
                restoreProcess?.waitUntilExit()
                
                await MainActor.run {
                    if restoreProcess?.terminationStatus == 0 {
                        progressLog.append("✅ 恢复完成!")
                    } else {
                        progressLog.append("❌ 恢复失败，退出代码: \(restoreProcess?.terminationStatus ?? -1)")
                    }
                    isRestoring = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = "恢复失败: \(error.localizedDescription)"
                    isRestoring = false
                }
            }
        }
    }
    
    /// 取消操作
    private func cancelOperation() {
        backupProcess?.terminate()
        restoreProcess?.terminate()
        isBackingUp = false
        isRestoring = false
        progressLog.append("⚠️ 操作已取消")
    }
}

/// 备份信息模型
struct BackupInfo: Identifiable {
    let id = UUID()
    let name: String
    let path: URL
    let date: Date
    let size: Int64
    
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

// MARK: - 崩溃日志查看视图

/// 崩溃日志视图
/// 支持在应用内查看、下载和管理设备崩溃日志
struct CrashLogsView: View {
    let deviceUDID: String
    let deviceName: String
    @Environment(\.dismiss) private var dismiss
    
    // 状态
    @State private var isLoading = true
    @State private var isDownloading = false
    @State private var crashLogFiles: [CrashLogFile] = []
    @State private var selectedFile: CrashLogFile?
    @State private var fileContentLines: [String] = []  // 按行存储内容
    @State private var errorMessage: String?
    @State private var searchText: String = ""
    @State private var showDeleteConfirm = false
    @State private var fileToDelete: CrashLogFile?
    @State private var isLoadingContent = false  // 文件内容加载状态
    @State private var loadingProgress: String = ""  // 加载进度提示
    @State private var currentLoadingFile: URL?  // 当前正在加载的文件
    
    /// 崩溃日志保存目录
    private var crashLogsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Documents")
            .appendingPathComponent("IPATool")
            .appendingPathComponent("CrashLogs")
            .appendingPathComponent(deviceName.replacingOccurrences(of: " ", with: "_"))
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // 标题栏
            HStack {
                Text("崩溃日志 - \(deviceName)")
                    .font(.headline)
                Spacer()
                
                // 从设备下载按钮
                Button {
                    downloadFromDevice()
                } label: {
                    if isDownloading {
                        ProgressView()
                            .scaleEffect(0.7)
                    } else {
                        Label("从设备下载", systemImage: "arrow.down.circle")
                    }
                }
                .disabled(isDownloading)
                
                // 刷新按钮
                Button {
                    loadCrashLogs()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isLoading || isDownloading)
                
                // 在 Finder 中打开
                Button {
                    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: crashLogsDirectory.path)
                } label: {
                    Image(systemName: "folder")
                }
                
                Button("关闭") {
                    dismiss()
                }
            }
            .padding()
            
            Divider()
            
            // 错误信息
            if let error = errorMessage {
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(Color.orange.opacity(0.1))
            }
            
            // 主内容区
            HSplitView {
                // 左侧：文件列表
                VStack(spacing: 0) {
                    // 搜索框
                    TextField("搜索文件...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .padding(8)
                    
                    Divider()
                    
                    if isLoading {
                        VStack {
                            Spacer()
                            ProgressView("加载中...")
                            Spacer()
                        }
                    } else if filteredFiles.isEmpty {
                        VStack(spacing: 12) {
                            Spacer()
                            Image(systemName: "doc.text.magnifyingglass")
                                .font(.largeTitle)
                                .foregroundColor(.secondary)
                            Text("暂无崩溃日志")
                                .foregroundColor(.secondary)
                            Text("点击\"从设备下载\"获取设备上的崩溃日志")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        List(filteredFiles, id: \.self, selection: $selectedFile) { file in
                            HStack {
                                Image(systemName: file.icon)
                                    .foregroundColor(file.color)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name)
                                        .font(.caption)
                                        .lineLimit(1)
                                    Text(file.formattedDate)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(file.formattedSize)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.vertical, 2)
                            .contextMenu {
                                Button("在 Finder 中显示") {
                                    NSWorkspace.shared.selectFile(file.path.path, inFileViewerRootedAtPath: "")
                                }
                                Button("删除", role: .destructive) {
                                    fileToDelete = file
                                    showDeleteConfirm = true
                                }
                            }
                        }
                        .listStyle(.sidebar)
                    }
                    
                    // 底部状态栏
                    HStack {
                        Text("\(filteredFiles.count) 个文件")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(NSColor.controlBackgroundColor))
                }
                .frame(minWidth: 250, maxWidth: 350)
                
                // 右侧：文件内容
                VStack(spacing: 0) {
                    if let selected = selectedFile {
                        // 文件信息栏
                        HStack {
                            Image(systemName: selected.icon)
                                .foregroundColor(selected.color)
                            Text(selected.name)
                                .font(.caption)
                                .fontWeight(.medium)
                            Spacer()
                            
                            // 加载状态指示
                            if isLoadingContent {
                                HStack(spacing: 4) {
                                    ProgressView()
                                        .controlSize(.small)
                                    Text(loadingProgress)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            
                            Text(selected.formattedSize)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            // 复制按钮
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(fileContentLines.joined(separator: "\n"), forType: .string)
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .help("复制内容")
                            .disabled(isLoadingContent || fileContentLines.isEmpty)
                        }
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                        .background(Color(NSColor.controlBackgroundColor))
                        
                        Divider()
                        
                        // 文件内容
                        if isLoadingContent && fileContentLines.isEmpty {
                            VStack(spacing: 12) {
                                Spacer()
                                ProgressView()
                                    .controlSize(.regular)
                                Text("正在加载文件内容...")
                                    .foregroundColor(.secondary)
                                Text(loadingProgress)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Spacer()
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            // 使用 LazyVStack 按行延迟渲染，避免一次性渲染大量文本导致卡顿
                            ScrollView {
                                LazyVStack(alignment: .leading, spacing: 0) {
                                    ForEach(Array(fileContentLines.enumerated()), id: \.offset) { index, line in
                                        Text(line)
                                            .font(.system(size: 11, design: .monospaced))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .textSelection(.enabled)
                                    }
                                    
                                    // 加载中提示
                                    if isLoadingContent {
                                        HStack {
                                            ProgressView()
                                                .controlSize(.small)
                                            Text(loadingProgress)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        .padding(.vertical, 8)
                                    }
                                }
                                .padding()
                            }
                        }
                    } else {
                        VStack(spacing: 12) {
                            Spacer()
                            Image(systemName: "doc.text")
                                .font(.system(size: 48))
                                .foregroundColor(.secondary)
                            Text("选择一个文件查看内容")
                                .foregroundColor(.secondary)
                            Spacer()
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 400)
            }
        }
        .frame(minWidth: 800, minHeight: 500)
        .onAppear {
            loadCrashLogs()
        }
        .onChange(of: selectedFile) { _, newValue in
            if let file = newValue {
                loadFileContent(file)
            } else {
                fileContentLines = []
            }
        }
        .alert("删除文件", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let file = fileToDelete {
                    deleteFile(file)
                }
            }
        } message: {
            Text("确定要删除 \(fileToDelete?.name ?? "") 吗？")
        }
    }
    
    /// 过滤后的文件列表
    private var filteredFiles: [CrashLogFile] {
        if searchText.isEmpty {
            return crashLogFiles
        }
        return crashLogFiles.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }
    
    /// 加载本地崩溃日志
    private func loadCrashLogs() {
        let directoryPath = crashLogsDirectory.path
        let directory = crashLogsDirectory
        
        NSLog("[CrashLogsView] loadCrashLogs 开始, 目录: %@", directoryPath)
        print("[CrashLogsView] loadCrashLogs 开始, 目录: \(directoryPath)")
        
        // 直接在主线程同步执行（扫描本地文件很快）
        var files: [CrashLogFile] = []
        
        // 递归扫描目录
        let directoryExists = FileManager.default.fileExists(atPath: directoryPath)
        NSLog("[CrashLogsView] 目录存在: %@", directoryExists ? "是" : "否")
        print("[CrashLogsView] 目录存在: \(directoryExists)")
        
        if directoryExists {
            NSLog("[CrashLogsView] 开始扫描目录...")
            print("[CrashLogsView] 开始扫描目录...")
            files = scanDirectory(directory)
            NSLog("[CrashLogsView] 扫描完成, 找到 %d 个文件", files.count)
            print("[CrashLogsView] 扫描完成, 找到 \(files.count) 个文件")
        }
        
        // 按日期排序（最新的在前）
        files.sort { $0.date > $1.date }
        
        NSLog("[CrashLogsView] 更新 UI, 文件数: %d", files.count)
        print("[CrashLogsView] 更新 UI, 文件数: \(files.count)")
        
        crashLogFiles = files
        isLoading = false
        
        // 自动选择第一个文件
        if !files.isEmpty && selectedFile == nil {
            selectedFile = files.first
        }
    }
    
    /// 递归扫描目录
    private func scanDirectory(_ directory: URL) -> [CrashLogFile] {
        var files: [CrashLogFile] = []
        
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return files
        }
        
        for case let fileURL as URL in enumerator {
            do {
                let resourceValues = try fileURL.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey])
                
                guard resourceValues.isRegularFile == true else { continue }
                
                // 只包含崩溃日志相关文件
                let ext = fileURL.pathExtension.lowercased()
                guard ["ips", "crash", "log", "txt", "plist", "synced"].contains(ext) ||
                      fileURL.lastPathComponent.contains("crash") ||
                      fileURL.lastPathComponent.contains("Crash") else { continue }
                
                let file = CrashLogFile(
                    name: fileURL.lastPathComponent,
                    path: fileURL,
                    date: resourceValues.contentModificationDate ?? Date.distantPast,
                    size: Int64(resourceValues.fileSize ?? 0)
                )
                files.append(file)
            } catch {
                // 忽略无法读取的文件
            }
        }
        
        return files
    }
    
    /// 加载文件内容
    private func loadFileContent(_ file: CrashLogFile) {
        // 如果已经在加载同一个文件，则跳过
        if currentLoadingFile == file.path && isLoadingContent {
            return
        }
        
        // 设置加载状态
        currentLoadingFile = file.path
        isLoadingContent = true
        loadingProgress = "准备加载..."
        fileContentLines = []  // 清空之前的内容
        
        // 使用 Task 在后台处理，捕获需要的值避免并发问题
        let fileURL = file.path
        let fileSize = file.size
        
        Task {
            let fileLines = await loadFileContentAsync(fileURL: fileURL, fileSize: fileSize)
            
            await MainActor.run {
                if self.currentLoadingFile == fileURL {
                    self.fileContentLines = fileLines
                    self.isLoadingContent = false
                    self.loadingProgress = ""
                }
            }
        }
    }
    
    /// 异步加载文件内容
    private func loadFileContentAsync(fileURL: URL, fileSize: Int64) async -> [String] {
        // 使用逐行读取的方式，避免一次性加载整个文件
        let maxLines = 10000  // 最多显示 10000 行
        let maxBytes = 300 * 1024  // 最多读取 300KB
        
        await MainActor.run {
            self.loadingProgress = "正在读取..."
        }
        
        // 使用流式读取
        guard let inputStream = InputStream(url: fileURL) else {
            return ["无法打开文件"]
        }
        
        inputStream.open()
        defer { inputStream.close() }
        
        var lines: [String] = []
        var buffer = Data()
        let bufferSize = 8192  // 8KB 读取缓冲区
        var readBuffer = [UInt8](repeating: 0, count: bufferSize)
        var totalBytesRead = 0
        var firstBatchSent = false
        
        while inputStream.hasBytesAvailable && lines.count < maxLines && totalBytesRead < maxBytes {
            // 检查是否应该继续
            let shouldContinue = await MainActor.run { self.currentLoadingFile == fileURL }
            if !shouldContinue { return lines }
            
            let bytesRead = inputStream.read(&readBuffer, maxLength: bufferSize)
            if bytesRead <= 0 { break }
            
            buffer.append(contentsOf: readBuffer[0..<bytesRead])
            totalBytesRead += bytesRead
            
            // 尝试从 buffer 中提取完整的行
            if let text = String(data: buffer, encoding: .utf8) {
                let textLines = text.components(separatedBy: "\n")
                
                // 保留最后一个不完整的行到 buffer
                if textLines.count > 1 {
                    for i in 0..<(textLines.count - 1) {
                        if lines.count < maxLines {
                            lines.append(textLines[i])
                        }
                    }
                    // 最后一行可能不完整，保留到 buffer
                    if let lastLineData = textLines.last?.data(using: .utf8) {
                        buffer = lastLineData
                    } else {
                        buffer = Data()
                    }
                }
            }
            
            // 每读取一些数据就更新 UI（前 100 行快速显示）
            if !firstBatchSent && lines.count >= 50 {
                firstBatchSent = true
                let currentLines = lines
                let lineCount = currentLines.count
                await MainActor.run {
                    if self.currentLoadingFile == fileURL {
                        self.fileContentLines = currentLines
                        self.loadingProgress = "已加载 \(lineCount) 行..."
                    }
                }
            }
            
            // 更新进度（每 50KB）
            if totalBytesRead % (50 * 1024) < bufferSize {
                let loadedSize = ByteCountFormatter.string(fromByteCount: Int64(totalBytesRead), countStyle: .file)
                let totalSize = ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
                let lineCount = lines.count
                await MainActor.run {
                    if self.currentLoadingFile == fileURL {
                        self.loadingProgress = "\(loadedSize) / \(totalSize), \(lineCount) 行"
                    }
                }
                // 让出一些时间给主线程
                try? await Task.sleep(nanoseconds: 5_000_000)  // 5ms
            }
        }
        
        // 处理 buffer 中剩余的内容
        if !buffer.isEmpty, let remainingText = String(data: buffer, encoding: .utf8), !remainingText.isEmpty {
            if lines.count < maxLines {
                lines.append(remainingText)
            }
        }
        
        // 如果达到限制，添加提示
        if lines.count >= maxLines {
            lines.append("")
            lines.append("... 已达到显示上限（\(maxLines) 行）...")
        } else if totalBytesRead >= maxBytes {
            lines.append("")
            lines.append("... 已达到显示上限（300KB）...")
        }
        
        return lines
    }
    
    /// 从设备下载崩溃日志
    private func downloadFromDevice() {
        let libManager = LibimobiledeviceManager.shared
        
        guard libManager.isToolAvailable(.idevicecrashreport) else {
            errorMessage = "崩溃日志工具不可用"
            return
        }
        
        isDownloading = true
        errorMessage = nil
        
        Task {
            do {
                // 创建目录
                try FileManager.default.createDirectory(at: crashLogsDirectory, withIntermediateDirectories: true)
                
                // 下载崩溃日志
                try await libManager.getCrashLogs(udid: deviceUDID, outputDirectory: crashLogsDirectory)
                
                await MainActor.run {
                    isDownloading = false
                    loadCrashLogs()
                }
            } catch {
                await MainActor.run {
                    isDownloading = false
                    errorMessage = "下载失败: \(error.localizedDescription)"
                }
            }
        }
    }
    
    /// 删除文件
    private func deleteFile(_ file: CrashLogFile) {
        do {
            try FileManager.default.removeItem(at: file.path)
            crashLogFiles.removeAll { $0.path == file.path }
            if selectedFile?.path == file.path {
                selectedFile = crashLogFiles.first
            }
        } catch {
            errorMessage = "删除失败: \(error.localizedDescription)"
        }
    }
}

/// 崩溃日志文件模型
struct CrashLogFile: Identifiable, Hashable {
    var id: URL { path }
    let name: String
    let path: URL
    let date: Date
    let size: Int64
    
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
    
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    
    /// 根据文件类型返回图标
    var icon: String {
        let ext = path.pathExtension.lowercased()
        switch ext {
        case "ips", "crash":
            return "ladybug"
        case "log":
            return "doc.text"
        case "plist":
            return "list.bullet.rectangle"
        default:
            return "doc"
        }
    }
    
    /// 根据文件类型返回颜色
    var color: Color {
        let ext = path.pathExtension.lowercased()
        switch ext {
        case "ips", "crash":
            return .red
        case "log":
            return .blue
        case "plist":
            return .orange
        default:
            return .gray
        }
    }
}
