//
//  DownloadsView.swift
//  IPATool
//
//  下载管理视图 - 显示和管理所有下载任务
//
//  功能说明：
//  1. 显示所有下载任务列表（等待中、下载中、已完成、失败）
//  2. 提供筛选功能，按状态过滤任务
//  3. 支持暂停、继续、取消下载操作
//  4. 已完成的任务可以在 Finder 中显示或安装到设备
//  5. 显示下载进度、速度和文件大小
//
//  视图结构：
//  ┌────────────────────────────────────────────────┐
//  │  工具栏                                         │
//  │  [全部] [下载中] [已完成] [失败]     统计信息   │
//  ├────────────────────────────────────────────────┤
//  │  下载任务列表                                   │
//  │  ┌──────────────────────────────────────────┐  │
//  │  │ [图标] 应用名称 v版本                     │  │
//  │  │        ⚪ 状态 | 账号信息                 │  │
//  │  │        ████████░░░░ 50%                  │  │
//  │  │        12.5 MB / 25 MB    1.2 MB/s  [⏸] │  │
//  │  └──────────────────────────────────────────┘  │
//  │  ┌──────────────────────────────────────────┐  │
//  │  │ ...更多任务...                           │  │
//  │  └──────────────────────────────────────────┘  │
//  └────────────────────────────────────────────────┘
//

import SwiftUI

// MARK: - 下载管理主视图
/// 下载管理视图，显示所有下载任务及其状态
struct DownloadsView: View {
    // MARK: - 环境对象
    /// 下载管理器，管理所有下载任务
    @EnvironmentObject var downloadManager: DownloadManager
    
    // MARK: - 状态属性
    /// 当前选择的筛选条件
    @State private var filter: DownloadFilter = .all
    /// 是否显示清除确认对话框
    @State private var showClearConfirm = false
    /// 是否处于批量选择模式
    @State private var isSelectMode = false
    /// 选中的任务 ID 集合
    @State private var selectedTaskIds: Set<UUID> = []
    /// 是否显示批量删除确认对话框
    @State private var showBatchDeleteConfirm = false
    /// 是否显示批量安装弹窗
    @State private var showBatchInstallSheet = false
    
    // MARK: - 筛选枚举
    /// 下载任务筛选类型
    /// - all: 显示全部任务
    /// - downloading: 只显示下载中的任务
    /// - completed: 只显示已完成的任务
    /// - failed: 只显示失败的任务
    enum DownloadFilter: String, CaseIterable {
        case all = "全部"
        case downloading = "下载中"
        case completed = "已完成"
        case failed = "失败"
    }
    
    // MARK: - 视图主体
    var body: some View {
        VStack(spacing: 0) {
            // ==================== 工具栏 ====================
            HStack {
                // 筛选选择器 - 使用分段控件样式
                Picker("筛选", selection: $filter) {
                    ForEach(DownloadFilter.allCases, id: \.self) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)  // 分段控件样式
                .frame(maxWidth: 300)
                
                Spacer()
                
                // 批量选择模式下显示选中数量和操作按钮
                if isSelectMode {
                    HStack(spacing: 12) {
                        Text("已选择 \(selectedTaskIds.count) 项")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        // 全选/取消全选
                        Button {
                            if selectedTaskIds.count == completedDownloads.count {
                                selectedTaskIds.removeAll()
                            } else {
                                selectedTaskIds = Set(completedDownloads.map { $0.id })
                            }
                        } label: {
                            Text(selectedTaskIds.count == completedDownloads.count ? "取消全选" : "全选")
                                .font(.caption)
                        }
                        
                        // 批量安装按钮
                        Button {
                            showBatchInstallSheet = true
                        } label: {
                            Label("批量安装", systemImage: "iphone.and.arrow.forward")
                        }
                        .disabled(selectedTaskIds.isEmpty)
                        
                        // 批量删除按钮
                        Button {
                            showBatchDeleteConfirm = true
                        } label: {
                            Label("批量删除", systemImage: "trash")
                                .foregroundColor(.red)
                        }
                        .disabled(selectedTaskIds.isEmpty)
                        
                        // 退出选择模式
                        Button {
                            isSelectMode = false
                            selectedTaskIds.removeAll()
                        } label: {
                            Text("完成")
                                .fontWeight(.medium)
                        }
                    }
                } else {
                    // 下载统计信息（只在有任务时显示）
                    if !downloadManager.downloads.isEmpty {
                        HStack(spacing: 16) {
                            // 下载中数量
                            Label("\(downloadingCount) 下载中", systemImage: "arrow.down.circle")
                                .foregroundColor(.blue)
                            // 已完成数量
                            Label("\(completedCount) 已完成", systemImage: "checkmark.circle")
                                .foregroundColor(.green)
                            // 失败数量（只在有失败时显示）
                            if failedCount > 0 {
                                Label("\(failedCount) 失败", systemImage: "exclamationmark.circle")
                                    .foregroundColor(.red)
                            }
                        }
                        .font(.caption)
                    }
                    
                    // 更多操作菜单
                    Menu {
                        // 批量选择
                        Button {
                            isSelectMode = true
                        } label: {
                            Label("批量选择", systemImage: "checkmark.circle")
                        }
                        .disabled(completedDownloads.isEmpty)
                        
                        Divider()
                        
                        // 暂停全部
                        Button {
                            downloadManager.pauseAll()
                        } label: {
                            Label("暂停全部", systemImage: "pause.circle")
                        }
                        
                        // 继续全部
                        Button {
                            downloadManager.resumeAll()
                        } label: {
                            Label("继续全部", systemImage: "play.circle")
                        }
                        
                        Divider()
                        
                        // 清除已完成
                        Button {
                            showClearConfirm = true
                        } label: {
                            Label("清除已完成", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .padding()
            
            Divider()
            
            // ==================== 下载任务列表 ====================
            if filteredDownloads.isEmpty {
                // 空状态视图
                VStack(spacing: 16) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 64))
                        .foregroundColor(.secondary)
                    
                    Text(emptyMessage)
                        .font(.headline)
                        .foregroundColor(.secondary)
                    
                    // 只在"全部"筛选时显示提示
                    if filter == .all {
                        Text("搜索并下载应用，任务将显示在这里")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // 任务列表
                List {
                    ForEach(filteredDownloads) { task in
                        DownloadTaskRowWithStatus(
                            task: task,
                            isSelected: selectedTaskIds.contains(task.id),
                            onToggleSelect: {
                                // 如果未进入选择模式，先进入
                                if !isSelectMode {
                                    isSelectMode = true
                                }
                                // 切换选中状态
                                if selectedTaskIds.contains(task.id) {
                                    selectedTaskIds.remove(task.id)
                                    // 如果取消选中后没有任何选中项，退出选择模式
                                    if selectedTaskIds.isEmpty {
                                        isSelectMode = false
                                    }
                                } else {
                                    selectedTaskIds.insert(task.id)
                                }
                            }
                        )
                    }
                    .onDelete(perform: deleteDownloads)  // 支持滑动删除
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("下载")
        // 清除确认对话框
        .alert("清除已完成的下载", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) {
                downloadManager.clearCompleted()
            }
        } message: {
            Text("这将从列表中移除所有已完成和失败的下载任务。已下载的 IPA 文件不会被删除。")
        }
        // 批量删除确认对话框
        .alert("批量删除", isPresented: $showBatchDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("仅移除记录") {
                batchRemoveRecords()
            }
            Button("删除文件", role: .destructive) {
                batchDeleteFiles()
            }
        } message: {
            Text("确定要删除选中的 \(selectedTaskIds.count) 个下载任务吗？\n\n「仅移除记录」将保留已下载的文件\n「删除文件」将同时删除本地文件")
        }
        // 批量安装弹窗
        .sheet(isPresented: $showBatchInstallSheet) {
            BatchInstallSheet(
                tasks: selectedCompletedTasks,
                onDismiss: {
                    showBatchInstallSheet = false
                    isSelectMode = false
                    selectedTaskIds.removeAll()
                }
            )
        }
    }
    
    // MARK: - 计算属性
    
    /// 根据筛选条件过滤后的下载任务列表
    private var filteredDownloads: [DownloadTask] {
        switch filter {
        case .all:
            // 返回所有任务
            return downloadManager.downloads
        case .downloading:
            // 返回下载中、等待中、暂停的任务
            return downloadManager.downloads.filter { $0.status == .downloading || $0.status == .pending || $0.status == .paused }
        case .completed:
            // 返回已完成的任务
            return downloadManager.downloads.filter { $0.status == .completed }
        case .failed:
            // 返回失败的任务
            return downloadManager.downloads.filter { $0.status == .failed }
        }
    }
    
    /// 正在下载的任务数量
    private var downloadingCount: Int {
        downloadManager.downloads.filter { $0.status == .downloading }.count
    }
    
    /// 已完成的任务数量
    private var completedCount: Int {
        downloadManager.downloads.filter { $0.status == .completed }.count
    }
    
    /// 失败的任务数量
    private var failedCount: Int {
        downloadManager.downloads.filter { $0.status == .failed }.count
    }
    
    /// 已完成的下载任务（用于批量选择）
    private var completedDownloads: [DownloadTask] {
        downloadManager.downloads.filter { $0.status == .completed }
    }
    
    /// 选中的已完成下载任务
    private var selectedCompletedTasks: [DownloadTask] {
        completedDownloads.filter { selectedTaskIds.contains($0.id) }
    }
    
    /// 根据筛选条件返回对应的空状态提示文本
    private var emptyMessage: String {
        switch filter {
        case .all:
            return "暂无下载任务"
        case .downloading:
            return "没有正在进行的下载"
        case .completed:
            return "没有已完成的下载"
        case .failed:
            return "没有失败的下载"
        }
    }
    
    // MARK: - 方法
    
    /// 删除指定位置的下载任务
    /// - Parameter offsets: 要删除的任务索引集合
    private func deleteDownloads(at offsets: IndexSet) {
        for index in offsets {
            let task = filteredDownloads[index]
            downloadManager.removeDownload(task)
        }
    }
    
    /// 批量移除记录（不删除文件）
    private func batchRemoveRecords() {
        for task in selectedCompletedTasks {
            downloadManager.removeDownload(task)
        }
        isSelectMode = false
        selectedTaskIds.removeAll()
    }
    
    /// 批量删除文件
    private func batchDeleteFiles() {
        for task in selectedCompletedTasks {
            // 删除本地文件
            if let path = task.localPath {
                try? FileManager.default.removeItem(at: path)
            }
            // 移除下载记录
            downloadManager.removeDownload(task)
        }
        isSelectMode = false
        selectedTaskIds.removeAll()
    }
}

// MARK: - 批量安装弹窗
/// 批量安装弹窗视图
struct BatchInstallSheet: View {
    /// 要安装的任务列表
    let tasks: [DownloadTask]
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
            
            Text("已选择 \(tasks.count) 个应用")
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
                        ForEach(tasks) { task in
                            HStack {
                                // 应用图标
                                AsyncImage(url: task.app.iconURL) { image in
                                    image.resizable().aspectRatio(contentMode: .fill)
                                } placeholder: {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(Color.gray.opacity(0.2))
                                }
                                .frame(width: 32, height: 32)
                                .cornerRadius(8)
                                
                                // 应用名称
                                Text(task.app.name)
                                    .lineLimit(1)
                                
                                Spacer()
                                
                                // 安装状态
                                statusView(for: task.id)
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
                    for task in tasks {
                        if let path = task.localPath {
                            installer.openInSideloadly(path)
                        }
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
    private func statusView(for taskId: UUID) -> some View {
        switch installStatus[taskId] {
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
        for task in tasks {
            installStatus[task.id] = .pending
        }
        
        Task {
            for task in tasks {
                guard let path = task.localPath else {
                    await MainActor.run {
                        installStatus[task.id] = .failed("文件不存在")
                    }
                    continue
                }
                
                await MainActor.run {
                    installStatus[task.id] = .installing
                }
                
                do {
                    try await installer.installIPA(path, to: device)
                    await MainActor.run {
                        installStatus[task.id] = .success
                    }
                } catch {
                    await MainActor.run {
                        installStatus[task.id] = .failed(error.localizedDescription)
                    }
                }
            }
            
            await MainActor.run {
                isInstalling = false
            }
        }
    }
}

// MARK: - 下载任务行视图
/// 单个下载任务的行视图
/// 显示应用信息、下载进度和操作按钮
struct DownloadTaskRow: View {
    // MARK: - 属性
    /// 要显示的下载任务（ObservedObject 监听状态变化）
    @ObservedObject var task: DownloadTask
    /// 下载管理器
    @EnvironmentObject var downloadManager: DownloadManager
    
    /// 是否显示安装选项弹窗
    @State private var showInstallOptions = false
    
    var body: some View {
        HStack(spacing: 12) {
            // ==================== 应用图标 ====================
            AsyncImage(url: task.app.iconURL) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.gray.opacity(0.2))
            }
            .frame(width: 50, height: 50)
            .cornerRadius(12)
            
            // ==================== 任务信息 ====================
            VStack(alignment: .leading, spacing: 4) {
                // 应用名称和版本
                HStack {
                    Text(task.app.name)
                        .font(.headline)
                        .lineLimit(1)
                    
                    // 显示版本号：优先显示实际下载的版本，其次是选中的版本，最后是应用当前版本
                    Text("v\(task.downloadedVersion ?? task.selectedVersionString ?? task.app.version)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    // 如果是历史版本，显示标签
                    if task.selectedVersionString != nil && task.selectedVersionString != task.app.version {
                        Text("历史版本")
                            .font(.caption2)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.2))
                            .foregroundColor(.orange)
                            .cornerRadius(4)
                    }
                }
                
                // 状态和账号信息
                HStack(spacing: 8) {
                    // 状态指示器（彩色圆点 + 状态文字）
                    HStack(spacing: 4) {
                        Circle()
                            .fill(task.status.color)  // 根据状态显示不同颜色
                            .frame(width: 8, height: 8)
                        Text(task.status.rawValue)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    // 下载使用的账号信息
                    HStack(spacing: 4) {
                        Text(task.account.regionFlag)  // 地区旗帜
                        Text(task.account.email)       // 账号邮箱
                            .lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                
                // 下载进度条（只在下载中显示）
                if task.status == .downloading {
                    VStack(alignment: .leading, spacing: 2) {
                        // 进度条
                        ProgressView(value: task.progress)
                        
                        // 下载详情：已下载/总大小 和 下载速度
                        HStack {
                            Text("\(formatBytes(task.downloadedSize)) / \(formatBytes(task.totalSize))")
                            Spacer()
                            Text(formatSpeed(task.speed))
                        }
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    }
                }
                
                // 错误信息（如果有）
                if let error = task.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .lineLimit(2)
                }
            }
            
            Spacer()
            
            // ==================== 操作按钮 ====================
            HStack(spacing: 8) {
                // 根据不同状态显示不同的操作按钮
                switch task.status {
                case .pending:
                    // 等待中 - 显示开始按钮
                    Button {
                        Task { await task.start() }
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(.plain)
                    
                case .downloading:
                    // 下载中 - 显示暂停按钮
                    Button {
                        task.pause()
                    } label: {
                        Image(systemName: "pause.fill")
                    }
                    .buttonStyle(.plain)
                    
                case .paused:
                    // 已暂停 - 显示继续按钮
                    Button {
                        task.resume()
                    } label: {
                        Image(systemName: "play.fill")
                    }
                    .buttonStyle(.plain)
                    
                case .completed:
                    // 已完成 - 显示安装和打开文件夹按钮
                    if let path = task.localPath {
                        // 安装到设备按钮（使用更直观的图标）
                        Button {
                            showInstallOptions = true
                        } label: {
                            Image(systemName: "iphone.and.arrow.forward")
                                .foregroundColor(.blue)
                        }
                        .buttonStyle(.plain)
                        .help("安装到设备")
                        
                        // 在 Finder 中显示按钮
                        Button {
                            // 使用 NSWorkspace 在 Finder 中选中文件
                            NSWorkspace.shared.selectFile(path.path, inFileViewerRootedAtPath: "")
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.plain)
                        .help("在 Finder 中显示")
                    }
                    
                case .failed:
                    // 失败 - 显示重试按钮
                    Button {
                        Task { await task.start() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                    .help("重试")
                    
                case .cancelled:
                    // 已取消 - 显示重新下载按钮
                    Button {
                        Task { await task.start() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.plain)
                }
                
                // 删除/移除按钮（所有状态都显示）
                Button {
                    downloadManager.removeDownload(task)
                } label: {
                    Image(systemName: "xmark")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("移除")
            }
        }
        .padding(.vertical, 8)
        // 右键菜单
        .contextMenu {
            // 已完成的下载支持更多操作
            if task.status == .completed {
                if let path = task.localPath {
                    Button {
                        NSWorkspace.shared.selectFile(path.path, inFileViewerRootedAtPath: "")
                    } label: {
                        Label("在 Finder 中显示", systemImage: "folder")
                    }
                    
                    Button {
                        showInstallOptions = true
                    } label: {
                        Label("安装到设备...", systemImage: "iphone.and.arrow.forward")
                    }
                    
                    Divider()
                }
                
                // 复制下载链接
                if let downloadURL = task.downloadURL {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(downloadURL.absoluteString, forType: .string)
                    } label: {
                        Label("复制下载链接", systemImage: "doc.on.doc")
                    }
                }
                
                // 复制 Bundle ID
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(task.app.bundleId, forType: .string)
                } label: {
                    Label("复制 Bundle ID", systemImage: "doc.on.clipboard")
                }
                
                Divider()
            }
            
            // 所有状态都可以删除
            Button(role: .destructive) {
                downloadManager.removeDownload(task)
            } label: {
                Label("移除", systemImage: "trash")
            }
        }
        // 安装选项弹窗
        .sheet(isPresented: $showInstallOptions) {
            if let path = task.localPath {
                InstallOptionsSheet(ipaURL: path)
            }
        }
    }
    
    // MARK: - 格式化方法
    
    /// 格式化字节数为可读字符串
    /// - Parameter bytes: 字节数
    /// - Returns: 格式化后的字符串，如 "12.5 MB"
    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
    
    /// 格式化下载速度
    /// - Parameter bytesPerSecond: 每秒字节数
    /// - Returns: 格式化后的速度字符串，如 "1.2 MB/s"
    private func formatSpeed(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond <= 0 {
            return "-"
        }
        
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB]  // 只使用 KB 和 MB 单位
        
        return "\(formatter.string(fromByteCount: Int64(bytesPerSecond)))/s"
    }
}

// MARK: - 带状态图标的下载任务行
/// 包含左侧状态图标和下载任务信息的完整行视图
/// 使用 @ObservedObject 监听 task 状态变化，确保图标能正确更新
struct DownloadTaskRowWithStatus: View {
    /// 下载任务
    @ObservedObject var task: DownloadTask
    /// 是否被选中
    let isSelected: Bool
    /// 切换选中状态的回调
    let onToggleSelect: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            // 左侧状态/选择图标区域
            statusIcon
                .frame(width: 24, height: 24)
            
            DownloadTaskRow(task: task)
        }
    }
    
    /// 根据任务状态显示不同的图标
    @ViewBuilder
    private var statusIcon: some View {
        switch task.status {
        case .completed:
            // 已完成的任务显示勾选框（用于批量操作）
            Button {
                onToggleSelect()
            } label: {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundColor(isSelected ? .blue : .secondary)
            }
            .buttonStyle(.plain)
            
        case .downloading:
            // 下载中显示动画进度圆环
            ZStack {
                Circle()
                    .stroke(Color.blue.opacity(0.2), lineWidth: 2)
                Circle()
                    .trim(from: 0, to: task.progress)
                    .stroke(Color.blue, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.down")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.blue)
            }
            .frame(width: 22, height: 22)
            
        case .paused:
            // 暂停状态显示暂停图标
            Image(systemName: "pause.circle")
                .font(.title3)
                .foregroundColor(.orange)
            
        case .pending:
            // 等待中显示时钟图标
            Image(systemName: "clock.circle")
                .font(.title3)
                .foregroundColor(.secondary)
            
        case .failed:
            // 失败显示错误图标
            Image(systemName: "exclamationmark.circle")
                .font(.title3)
                .foregroundColor(.red)
            
        case .cancelled:
            // 已取消显示空圆圈
            Image(systemName: "circle")
                .font(.title3)
                .foregroundColor(.secondary)
        }
    }
}

// MARK: - 下载进度概览视图
/// 在侧边栏或状态栏显示当前下载进度的小组件
struct DownloadProgressOverview: View {
    @EnvironmentObject var downloadManager: DownloadManager
    
    var body: some View {
        // 查找第一个正在下载的任务
        if let currentDownload = downloadManager.downloads.first(where: { $0.status == .downloading }) {
            HStack(spacing: 8) {
                // 小图标
                AsyncImage(url: currentDownload.app.iconURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.gray.opacity(0.2))
                }
                .frame(width: 24, height: 24)
                .cornerRadius(4)
                
                // 名称和进度
                VStack(alignment: .leading, spacing: 2) {
                    Text(currentDownload.app.name)
                        .font(.caption)
                        .lineLimit(1)
                    
                    ProgressView(value: currentDownload.progress)
                        .frame(width: 100)
                }
            }
            .padding(8)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }
}

// MARK: - 预览
#Preview {
    DownloadsView()
        .environmentObject(DownloadManager.shared)
}