//
//  IPAToolApp.swift
//  IPATool
//
//  ================================================
//  IPATool - iOS 应用安装助手
//  ================================================
//
//  主要功能：
//  1. 多区 Apple ID 账号管理 - 支持中国、美国、日本等18个地区
//  2. App Store 应用搜索 - 搜索任意地区的应用
//  3. IPA 文件下载 - 下载已购买应用的 IPA 文件
//  4. 应用安装 - 将 IPA 安装到连接的 iOS 设备
//
//  开发环境：macOS 14.0+, Swift 5.9, SwiftUI
//
//  ================================================

import SwiftUI
import AppKit

// ============================================================
// MARK: - 应用程序入口
// ============================================================
// @main 标记表示这是应用的入口点
// 当应用启动时，系统会自动创建 IPAToolApp 的实例

@main
struct IPAToolApp: App {
    
    // ========================================
    // MARK: 全局状态管理器
    // ========================================
    // @StateObject 用于创建和管理 ObservableObject 对象
    // 当这些对象的 @Published 属性变化时，界面会自动更新
    
    /// 账号管理器 - 管理所有已添加的 Apple ID 账号
    /// 包括登录、登出、切换账号等功能
    @StateObject private var accountManager = AccountManager.shared
    
    /// 下载管理器 - 管理所有的下载任务
    /// 包括添加下载、暂停、继续、取消等功能
    @StateObject private var downloadManager = DownloadManager.shared
    
    /// 安全检查是否通过
    @State private var securityCheckPassed = false
    
    /// 安全检查错误信息
    @State private var securityError: String?
    
    // ========================================
    // MARK: 初始化
    // ========================================
    
    init() {
        // 在应用启动时执行安全检查
        performInitialSecurityCheck()
    }
    
    /// 执行初始安全检查
    private func performInitialSecurityCheck() {
        // 使用 SecurityManager 进行安全检查
        let passed = SecurityManager.shared.performSecurityCheck()
        
        #if DEBUG
        // 调试模式下总是允许运行
        // securityCheckPassed 会在 onAppear 中设置
        #else
        if !passed {
            // Release 模式下，安全检查失败会记录日志
            NSLog("[Security] Initial security check failed")
        }
        #endif
    }
    
    // ========================================
    // MARK: 应用主体结构
    // ========================================
    /// 外观模式设置
    @AppStorage("appearanceMode") private var appearanceMode = "system"
    
    var body: some Scene {
        
        // 主窗口组 - 应用的主界面
        WindowGroup {
            // 直接显示主界面
            ContentView()
                .environmentObject(accountManager)
                .environmentObject(downloadManager)
                .frame(minWidth: 900, minHeight: 600)
                .onAppear {
                    // 应用启动时设置外观模式
                    applyAppearanceMode(appearanceMode)
                    
                    // 设置周期性安全检查（每 60 秒执行一次）
                    setupPeriodicSecurityCheck()
                }
        }
        // 隐藏标题栏，使用自定义的无边框窗口样式
        .windowStyle(.hiddenTitleBar)
        // 自定义菜单栏命令
        .commands {
            // 替换默认的"新建"菜单项（通常是 Cmd+N）
            CommandGroup(replacing: .newItem) { }
            
            // ========================================
            // "账号"菜单
            // ========================================
            CommandMenu("账号") {
                // 添加账号菜单项
                Button("添加账号...") {
                    // 通过通知中心发送消息，通知界面显示添加账号弹窗
                    NotificationCenter.default.post(name: .addAccount, object: nil)
                }
                // 设置快捷键 Cmd+N
                .keyboardShortcut("n", modifiers: [.command])
                
                Divider()  // 分隔线
                
                // 刷新所有账号状态
                Button("刷新所有账号") {
                    // 使用 Task 创建异步任务
                    Task {
                        await accountManager.refreshAllAccounts()
                    }
                }
                // 设置快捷键 Cmd+R
                .keyboardShortcut("r", modifiers: [.command])
            }
            
            // ========================================
            // "下载"菜单
            // ========================================
            CommandMenu("下载") {
                Button("暂停所有") {
                    downloadManager.pauseAll()
                }
                
                Button("继续所有") {
                    downloadManager.resumeAll()
                }
                
                Divider()
                
                Button("清除已完成") {
                    downloadManager.clearCompleted()
                }
            }
        }
        
        // ========================================
        // 设置窗口
        // ========================================
        // 当用户点击"设置..."菜单时显示的窗口
        Settings {
            SettingsView()
                .environmentObject(accountManager)
        }
    }
    
    // ========================================
    // MARK: 外观模式辅助方法
    // ========================================
    
    /// 应用外观模式
    /// - Parameter mode: 外观模式字符串 ("system", "light", "dark")
    private func applyAppearanceMode(_ mode: String) {
        let appearance: NSAppearance?
        switch mode {
        case "light":
            appearance = NSAppearance(named: .aqua)
        case "dark":
            appearance = NSAppearance(named: .darkAqua)
        default:
            // "system" - 跟随系统设置
            appearance = nil
        }
        NSApp.appearance = appearance
    }
    
    /// 设置周期性安全检查
    ///
    /// 每隔一定时间执行安全检查，防止运行时被调试或修改
    private func setupPeriodicSecurityCheck() {
        // 创建后台定时器，每 60 秒执行一次安全检查
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            SecurityManager.shared.periodicSecurityCheck()
        }
    }
}

// ============================================================
// MARK: - 自定义通知名称
// ============================================================
// 使用通知中心在不同视图之间传递消息
// 这是一种松耦合的通信方式

extension Notification.Name {
    /// 添加账号通知 - 触发显示添加账号弹窗
    static let addAccount = Notification.Name("addAccount")
    
    /// 下载开始通知
    static let downloadStarted = Notification.Name("downloadStarted")
    
    /// 下载完成通知
    static let downloadCompleted = Notification.Name("downloadCompleted")
    
    /// 下载失败通知
    static let downloadFailed = Notification.Name("downloadFailed")
}

// ============================================================
// MARK: - 已保存的下载记录（用于持久化存储）
// ============================================================
// 由于 DownloadTask 是一个类且包含运行时状态，
// 我们创建一个轻量级的可序列化结构来保存必要信息

struct SavedDownloadRecord: Codable, Identifiable {
    /// 唯一标识符
    let id: UUID
    
    /// 应用信息
    let app: AppInfo
    
    /// 账号邮箱（用于显示）
    let accountEmail: String
    
    /// 账号地区
    let accountStorefront: Storefront
    
    /// 本地文件路径
    let localPath: String
    
    /// 下载时间
    let downloadDate: Date
    
    /// 实际下载的版本号
    let downloadedVersion: String?
    
    /// 选中的版本号字符串
    let selectedVersionString: String?
    
    /// 下载链接（可选，用于复制分享）
    let downloadURLString: String?
    
    /// 创建时间戳（用于排序）
    let createdAt: Date
    
    /// 从 DownloadTask 创建保存记录（在主线程调用）
    @MainActor
    init(from task: DownloadTask) {
        self.id = task.id
        self.app = task.app
        self.accountEmail = task.account.email
        self.accountStorefront = task.account.storefront
        self.localPath = task.localPath?.path ?? ""
        self.downloadDate = task.startTime
        self.downloadedVersion = task.downloadedVersion
        self.selectedVersionString = task.selectedVersionString
        self.downloadURLString = task.downloadURL?.absoluteString
        self.createdAt = Date()
    }
    
    /// 转换为 DownloadTask（用于 UI 显示）
    @MainActor
    func toDownloadTask() -> DownloadTask {
        // 创建一个临时账号对象用于显示
        let account = AppleAccount(
            email: accountEmail,
            storefront: accountStorefront,
            isLoggedIn: false
        )
        
        let task = DownloadTask(
            app: app,
            account: account,
            versionId: nil,
            selectedVersionString: selectedVersionString
        )
        
        // 设置已完成状态
        task.status = .completed
        task.progress = 1.0
        task.localPath = localPath.isEmpty ? nil : URL(fileURLWithPath: localPath)
        task.downloadedVersion = downloadedVersion
        task.downloadURL = downloadURLString.flatMap { URL(string: $0) }
        
        // 恢复 task 的 id
        task.restoreId(id)
        
        return task
    }
}

// ============================================================
// MARK: - 下载管理器
// ============================================================
// 负责管理所有的下载任务
// 使用单例模式，确保全局只有一个实例

@MainActor  // 确保在主线程上运行，因为要更新 UI
class DownloadManager: ObservableObject {
    
    /// 单例实例 - 全局共享的下载管理器
    static let shared = DownloadManager()
    
    // ========================================
    // MARK: 发布的属性（Published Properties）
    // ========================================
    // @Published 属性变化时会自动通知订阅者更新界面
    
    /// 所有下载任务列表
    @Published var downloads: [DownloadTask] = []
    
    /// 当前正在进行的下载数量
    @Published var activeDownloads: Int = 0
    
    // ========================================
    // MARK: 持久化存储
    // ========================================
    
    /// 存储文件路径
    private var storageURL: URL {
        let paths = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        let appSupportDir = paths[0].appendingPathComponent("IPATool", isDirectory: true)
        
        // 确保目录存在
        if !FileManager.default.fileExists(atPath: appSupportDir.path) {
            try? FileManager.default.createDirectory(at: appSupportDir, withIntermediateDirectories: true)
        }
        
        return appSupportDir.appendingPathComponent("download_records.json")
    }
    
    // 私有构造函数，防止外部创建实例
    private init() {
        // 启动时加载保存的下载记录
        loadDownloadRecords()
    }
    
    // ========================================
    // MARK: 公开方法
    // ========================================
    
    /// 添加新的下载任务
    /// - Parameters:
    ///   - app: 要下载的应用信息
    ///   - account: 用于下载的 Apple ID 账号
    ///   - versionId: 指定版本ID（可选，nil表示下载最新版本）
    ///   - selectedVersionString: 用户选择的版本号字符串（用于显示）
    /// - Returns: 创建的下载任务对象
    func addDownload(app: AppInfo, account: AppleAccount, versionId: String? = nil, selectedVersionString: String? = nil) -> DownloadTask {
        let task = DownloadTask(app: app, account: account, versionId: versionId, selectedVersionString: selectedVersionString)
        // 插入到列表开头，最新的下载显示在最上面
        downloads.insert(task, at: 0)
        return task
    }
    
    /// 暂停所有正在下载的任务
    func pauseAll() {
        for download in downloads where download.status == .downloading {
            download.pause()
        }
    }
    
    /// 继续所有已暂停的任务
    func resumeAll() {
        for download in downloads where download.status == .paused {
            download.resume()
        }
    }
    
    /// 清除所有已完成和失败的任务
    func clearCompleted() {
        downloads.removeAll { $0.status == .completed || $0.status == .failed }
        // 保存更新后的记录
        saveDownloadRecords()
    }
    
    /// 移除指定的下载任务
    /// - Parameter task: 要移除的任务
    func removeDownload(_ task: DownloadTask) {
        task.cancel()  // 先取消下载
        downloads.removeAll { $0.id == task.id }
        // 保存更新后的记录
        saveDownloadRecords()
    }
    
    /// 标记下载完成并保存记录
    /// - Parameter task: 完成的下载任务
    func markDownloadCompleted(_ task: DownloadTask) {
        // 保存下载记录
        saveDownloadRecords()
    }
    
    // ========================================
    // MARK: 持久化方法
    // ========================================
    
    /// 保存下载记录到文件
    func saveDownloadRecords() {
        // 只保存已完成的下载任务
        let completedTasks = downloads.filter { $0.status == .completed }
        let records = completedTasks.map { SavedDownloadRecord(from: $0) }
        
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = .prettyPrinted
            let data = try encoder.encode(records)
            try data.write(to: storageURL)
            secureLog("[DownloadManager] 保存了 \(records.count) 条下载记录", level: .debug)
        } catch {
            secureLog("[DownloadManager] 保存下载记录失败: \(error.localizedDescription)", level: .error)
        }
    }
    
    /// 从文件加载下载记录
    private func loadDownloadRecords() {
        guard FileManager.default.fileExists(atPath: storageURL.path) else {
            secureLog("[DownloadManager] 没有找到保存的下载记录", level: .debug)
            return
        }
        
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let records = try decoder.decode([SavedDownloadRecord].self, from: data)
            
            // 将保存的记录转换为 DownloadTask
            // 同时检查文件是否仍然存在
            for record in records {
                // 检查文件是否存在
                if !record.localPath.isEmpty && FileManager.default.fileExists(atPath: record.localPath) {
                    let task = record.toDownloadTask()
                    downloads.append(task)
                } else {
                    secureLog("[DownloadManager] 跳过不存在的文件: \(record.localPath)", level: .debug)
                }
            }
            
            secureLog("[DownloadManager] 加载了 \(downloads.count) 条下载记录", level: .info)
        } catch {
            secureLog("[DownloadManager] 加载下载记录失败: \(error.localizedDescription)", level: .error)
        }
    }
}

// ============================================================
// MARK: - 下载任务
// ============================================================
// 表示单个下载任务，包含下载状态、进度等信息

@MainActor  // 确保在主线程上运行
class DownloadTask: ObservableObject, Identifiable {
    
    /// 唯一标识符
    /// 使用 nonisolated(unsafe) 确保 Identifiable 协议的一致性不会跨越 actor 边界
    /// 这是安全的，因为 UUID 是值类型，且 id 只在初始化和 restoreId 中被修改
    nonisolated(unsafe) private(set) var id: UUID
    
    /// 恢复保存的 ID（仅在从持久化存储恢复时使用）
    func restoreId(_ savedId: UUID) {
        self.id = savedId
    }
    
    /// 正在下载的应用信息
    let app: AppInfo
    
    /// 用于下载的账号
    let account: AppleAccount
    
    /// 下载开始时间
    let startTime: Date
    
    // ========================================
    // MARK: 下载状态属性
    // ========================================
    
    /// 当前下载状态
    @Published var status: DownloadStatus = .pending
    
    /// 下载进度（0.0 - 1.0）
    @Published var progress: Double = 0
    
    /// 已下载的字节数
    @Published var downloadedSize: Int64 = 0
    
    /// 文件总大小（字节）
    @Published var totalSize: Int64 = 0
    
    /// 当前下载速度（字节/秒）
    @Published var speed: Double = 0
    
    /// 错误信息（如果下载失败）
    @Published var errorMessage: String?
    
    /// 下载完成后的本地文件路径
    @Published var localPath: URL?
    
    /// 实际下载的版本号（下载完成后从 metadata 获取）
    @Published var downloadedVersion: String?
    
    /// 原始下载链接（用于复制分享）
    @Published var downloadURL: URL?
    
    /// 系统下载任务对象
    private var downloadTask: URLSessionDownloadTask?
    
    /// 指定下载的版本ID（可选）
    let versionId: String?
    
    /// 选中的版本号（用户选择的历史版本，用于显示）
    let selectedVersionString: String?
    
    // ========================================
    // MARK: 初始化
    // ========================================
    
    init(app: AppInfo, account: AppleAccount, versionId: String? = nil, selectedVersionString: String? = nil) {
        self.id = UUID()
        self.app = app
        self.account = account
        self.versionId = versionId
        self.selectedVersionString = selectedVersionString
        self.startTime = Date()
    }
    
    // ========================================
    // MARK: 下载控制方法
    // ========================================
    
    /// 开始下载
    /// 这是一个异步方法，会在后台执行下载操作
    ///
    /// 流程：
    /// 1. 尝试获取下载信息（已购买的应用会直接成功）
    /// 2. 如果失败（9610 错误），自动购买应用（带令牌刷新）
    /// 3. 购买成功后重新获取下载链接
    /// 4. 下载 IPA 文件
    func start() async {
        status = .downloading
        
        do {
            let api = AppStoreAPI(account: account)
            var currentAccount = account
            var downloadInfo: AppStoreAPI.DownloadInfo?
            
            // 更新状态提示
            if let versionId = versionId {
                errorMessage = "正在获取指定版本 (\(versionId))..."
            } else {
                errorMessage = "正在检查购买状态..."
            }
            
            // 步骤1：尝试获取下载信息
            do {
                downloadInfo = try await api.getDownloadInfo(trackId: app.trackId, versionId: versionId)
                secureLog("[DownloadTask] 应用已购买，直接获取下载链接成功", level: .info)
            } catch {
                // 检查是否是未购买错误（9610）
                let errorMessage = error.localizedDescription
                if errorMessage.contains("9610") || errorMessage.contains("购买") {
                    secureLog("[DownloadTask] 应用未购买，尝试自动购买...", level: .info)
                    self.errorMessage = "正在购买应用..."
                    
                    // 步骤2：使用 AccountManager 的购买方法（带令牌刷新）
                    do {
                        currentAccount = try await AccountManager.shared.purchaseAppWithTokenRefresh(app, with: account)
                        secureLog("[DownloadTask] 购买成功", level: .info)
                        
                        // 步骤3：购买成功后重新获取下载信息
                        self.errorMessage = "购买成功，正在获取下载链接..."
                        let refreshedApi = AppStoreAPI(account: currentAccount)
                        downloadInfo = try await refreshedApi.getDownloadInfo(trackId: app.trackId, versionId: versionId)
                        secureLog("[DownloadTask] 购买后获取下载链接成功", level: .info)
                    } catch {
                        // 购买失败
                        secureLog("[DownloadTask] 购买失败: \(error.localizedDescription)", level: .error)
                        throw error
                    }
                } else {
                    // 其他错误直接抛出
                    throw error
                }
            }
            
            guard let info = downloadInfo else {
                throw AccountError.unknownError("无法获取下载信息")
            }
            
            // 保存原始下载链接
            self.downloadURL = info.downloadURL
            secureLog("[DownloadTask] 下载链接已保存", level: .debug)
            
            // 保存实际下载的版本号（从 metadata 获取）
            if let actualVersion = info.actualVersion {
                self.downloadedVersion = actualVersion
                secureLog("[DownloadTask] 实际下载版本: \(actualVersion)", level: .info)
            }
            
            // 步骤4：使用 IPADownloader 下载文件（包含 Sinf 数据）
            errorMessage = nil
            let downloader = IPADownloader()
            localPath = try await downloader.download(
                downloadInfo: info,
                app: app,
                // 进度回调 - 在下载过程中持续调用
                progressHandler: { [weak self] progress, downloaded, total, speed in
                    // 使用 Task 切换到主线程更新 UI
                    Task { @MainActor in
                        self?.progress = progress
                        self?.downloadedSize = downloaded
                        self?.totalSize = total
                        self?.speed = speed
                    }
                }
            )
            
            // 下载成功
            status = .completed
            // 保存下载记录到本地存储
            DownloadManager.shared.markDownloadCompleted(self)
            NotificationCenter.default.post(name: .downloadCompleted, object: self)
            
        } catch {
            // 下载失败
            status = .failed
            errorMessage = error.localizedDescription
            NotificationCenter.default.post(name: .downloadFailed, object: self)
        }
    }
    
    /// 暂停下载
    func pause() {
        downloadTask?.suspend()
        status = .paused
    }
    
    /// 继续下载
    func resume() {
        downloadTask?.resume()
        status = .downloading
    }
    
    /// 取消下载
    func cancel() {
        downloadTask?.cancel()
        status = .cancelled
    }
}

// ============================================================
// MARK: - 下载状态枚举
// ============================================================
// 定义下载任务可能的各种状态

enum DownloadStatus: String {
    case pending = "等待中"       // 任务已添加，等待开始
    case downloading = "下载中"   // 正在下载
    case paused = "已暂停"        // 用户暂停了下载
    case completed = "已完成"     // 下载成功完成
    case failed = "失败"          // 下载失败
    case cancelled = "已取消"     // 用户取消了下载
    
    /// 状态对应的颜色，用于 UI 显示
    var color: Color {
        switch self {
        case .pending: return .gray       // 灰色 - 等待中
        case .downloading: return .blue   // 蓝色 - 下载中
        case .paused: return .orange      // 橙色 - 已暂停
        case .completed: return .green    // 绿色 - 已完成
        case .failed: return .red         // 红色 - 失败
        case .cancelled: return .gray     // 灰色 - 已取消
        }
    }
}
