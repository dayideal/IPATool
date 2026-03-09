//
//  IPADownloader.swift
//  IPATool
//
//  IPA 文件下载服务
//  ================
//  这个文件负责从 Apple 服务器下载 IPA 文件
//
//  主要功能：
//  1. 下载 IPA 文件 - 支持进度显示
//  2. 暂停/恢复下载 - 支持断点续传
//  3. 取消下载
//  4. 文件管理 - 列出、删除已下载的文件
//  5. 磁盘空间管理
//  6. Sinf 数据注入 - 写入 DRM 信息到 IPA
//
//  技术要点：
//  - 使用 URLSessionDownloadDelegate 处理下载回调
//  - 支持后台下载
//  - 计算下载速度
//  - 自动处理文件命名和存储
//  - 使用 ZIPFoundation 处理 IPA 文件（ZIP 格式）
//

import Foundation      // 基础框架
import AppKit          // macOS 应用框架，用于 NSWorkspace（在 Finder 中显示文件）
import Compression     // 压缩框架，用于处理 ZIP 文件

// ============================================================================
// MARK: - IPADownloader 下载器类
// ============================================================================

/// IPA 文件下载器
/// 
/// 负责处理 IPA 文件的下载、暂停、恢复和取消
/// 使用 URLSession 的下载任务，支持大文件下载和进度追踪
///
/// 使用示例：
/// ```swift
/// let downloader = IPADownloader()
/// let fileURL = try await downloader.download(
///     from: downloadURL,
///     app: appInfo,
///     progressHandler: { progress, downloaded, total, speed in
///         print("下载进度: \(progress * 100)%")
///     }
/// )
/// ```
class IPADownloader: NSObject {
    
    // ========================================================================
    // MARK: - 属性定义
    // ========================================================================
    
    /// 下载会话
    /// 使用自定义配置的 URLSession 进行下载
    /// 设置为 downloadSession 而不是普通的 dataTask
    private var downloadSession: URLSession!
    
    /// 进度回调处理器
    /// 参数：(进度百分比, 已下载字节, 总字节, 下载速度)
    /// 进度百分比：0.0 ~ 1.0
    /// 下载速度：字节/秒
    private var progressHandler: ((Double, Int64, Int64, Double) -> Void)?
    
    /// 完成回调处理器
    /// 返回成功时的文件 URL 或错误信息
    private var completionHandler: ((Result<URL, Error>) -> Void)?
    
    /// 当前下载任务
    /// 用于暂停、恢复或取消下载
    private var downloadTask: URLSessionDownloadTask?
    
    /// 恢复数据
    /// 暂停下载时保存的数据，用于断点续传
    private var resumeData: Data?
    
    /// 上次更新时间
    /// 用于计算下载速度
    private var lastUpdateTime: Date?
    
    /// 上次已下载的字节数
    /// 用于计算下载速度
    private var lastDownloadedBytes: Int64 = 0
    
    /// 上次计算的下载速度
    /// 保持速度值在更新间隔之间不变
    private var lastSpeed: Double = 0
    
    /// 当前下载的应用信息
    private var currentApp: AppInfo?
    
    /// 当前下载的 Sinf 数据
    private var currentSinfs: [AppStoreAPI.SinfData] = []
    
    // ========================================================================
    // MARK: - 下载目录
    // ========================================================================
    
    /// 下载目录路径
    /// 
    /// IPA 文件存储在用户的 Downloads/IPATool 目录下
    /// 如果目录不存在会自动创建
    ///
    /// - Returns: 下载目录的 URL
    static var downloadDirectory: URL {
        // 获取用户的下载目录
        let paths = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)
        // 在下载目录下创建 IPATool 子目录
        let ipaFolder = paths[0].appendingPathComponent("IPATool", isDirectory: true)
        
        // 如果目录不存在，创建它
        if !FileManager.default.fileExists(atPath: ipaFolder.path) {
            try? FileManager.default.createDirectory(at: ipaFolder, withIntermediateDirectories: true)
        }
        
        return ipaFolder
    }
    
    // ========================================================================
    // MARK: - 初始化方法
    // ========================================================================
    
    /// 初始化下载器
    /// 
    /// 配置 URLSession，设置超时时间
    /// - 请求超时：30秒
    /// - 资源超时：1小时（允许下载大文件）
    override init() {
        super.init()
        
        // 创建自定义的 URLSession 配置
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30      // 请求超时时间（秒）
        config.timeoutIntervalForResource = 3600   // 资源下载超时时间（1小时）
        
        // 创建 URLSession，设置代理为 self，回调在主线程执行
        // delegate: 接收下载进度和完成回调
        // delegateQueue: .main 确保回调在主线程，方便更新 UI
        downloadSession = URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }
    
    // ========================================================================
    // MARK: - 下载控制方法
    // ========================================================================
    
    /// 下载 IPA 文件
    /// 
    /// 从指定 URL 下载 IPA 文件到本地
    /// 
    /// - Parameters:
    ///   - url: 下载链接（从 AppStoreAPI.getDownloadURL 获取）
    ///   - app: 应用信息，用于生成文件名
    ///   - progressHandler: 进度回调
    ///     - Double: 进度（0.0 ~ 1.0）
    ///     - Int64: 已下载字节数
    ///     - Int64: 总字节数
    ///     - Double: 下载速度（字节/秒）
    /// - Returns: 下载完成后的本地文件 URL
    /// - Throws: 下载错误
    ///
    /// 使用 async/await 封装回调式 API
    func download(
        from url: URL,
        app: AppInfo,
        progressHandler: @escaping (Double, Int64, Int64, Double) -> Void
    ) async throws -> URL {
        // 调用新版本的下载方法，不传入 sinf 数据
        return try await download(from: url, app: app, sinfs: [], progressHandler: progressHandler)
    }
    
    /// 下载 IPA 文件（带 Sinf 数据）
    ///
    /// 从指定 URL 下载 IPA 文件到本地，并注入 Sinf 数据
    ///
    /// - Parameters:
    ///   - url: 下载链接（从 AppStoreAPI.getDownloadURL 获取）
    ///   - app: 应用信息，用于生成文件名
    ///   - sinfs: Sinf 数据数组（DRM 信息）
    ///   - progressHandler: 进度回调
    /// - Returns: 下载完成后的本地文件 URL
    /// - Throws: 下载错误
    func download(
        from url: URL,
        app: AppInfo,
        sinfs: [AppStoreAPI.SinfData],
        progressHandler: @escaping (Double, Int64, Int64, Double) -> Void
    ) async throws -> URL {
        
        // 保存进度回调和应用信息
        self.progressHandler = progressHandler
        self.currentApp = app
        self.currentSinfs = sinfs
        
        // 使用 withCheckedThrowingContinuation 将回调转换为 async/await
        // 这是 Swift 并发中连接同步/异步代码的桥梁
        return try await withCheckedThrowingContinuation { continuation in
            
            // 保存完成回调
            self.completionHandler = { result in
                continuation.resume(with: result)
            }
            
            // 生成安全的文件名
            // 使用 bundleId 作为主要文件名，版本号作为后缀
            // 这样文件名与下载链接中的包名保持一致
            let fileName = "\(app.bundleId)_\(app.version).ipa"
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: ":", with: "_")
            let destinationURL = Self.downloadDirectory.appendingPathComponent(fileName)
            
            // 检查文件是否已存在
            // 如果已存在，直接返回，避免重复下载
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                continuation.resume(returning: destinationURL)
                return
            }
            
            // 创建下载请求
            var request = URLRequest(url: url)
            request.addValue("*/*", forHTTPHeaderField: "Accept")  // 接受任何类型的响应
            
            // 创建并启动下载任务
            downloadTask = downloadSession.downloadTask(with: request)
            downloadTask?.resume()
            
            // 初始化速度计算的起始状态
            lastUpdateTime = Date()
            lastDownloadedBytes = 0
            lastSpeed = 0
        }
    }
    
    /// 使用 DownloadInfo 下载 IPA 文件
    ///
    /// 这是推荐的下载方法，自动处理 Sinf 数据
    ///
    /// - Parameters:
    ///   - downloadInfo: 下载信息（包含 URL 和 Sinf 数据）
    ///   - app: 应用信息
    ///   - progressHandler: 进度回调
    /// - Returns: 下载完成后的本地文件 URL
    func download(
        downloadInfo: AppStoreAPI.DownloadInfo,
        app: AppInfo,
        progressHandler: @escaping (Double, Int64, Int64, Double) -> Void
    ) async throws -> URL {
        // 从 metadata 中获取实际下载的版本号，而不是使用 app.version（搜索结果中的最新版本）
        var actualApp = app
        if let actualVersion = downloadInfo.actualVersion {
            actualApp = AppInfo(
                trackId: app.trackId,
                bundleId: app.bundleId,
                name: app.name,
                version: actualVersion,  // 使用实际下载的版本号
                seller: app.seller,
                iconURL: app.iconURL,
                description: app.description,
                releaseNotes: app.releaseNotes,
                releaseDate: app.releaseDate,
                price: app.price,
                formattedPrice: app.formattedPrice,
                currency: app.currency,
                fileSizeBytes: app.fileSizeBytes,
                minimumOsVersion: app.minimumOsVersion,
                supportedDevices: app.supportedDevices,
                screenshots: app.screenshots,
                genres: app.genres,
                rating: app.rating,
                ratingCount: app.ratingCount,
                contentRating: app.contentRating
            )
            secureLog("[IPADownloader] 使用实际版本号: \(actualVersion)", level: .debug)
        }
        
        return try await download(
            from: downloadInfo.downloadURL,
            app: actualApp,
            sinfs: downloadInfo.sinfs,
            progressHandler: progressHandler
        )
    }
    
    /// 暂停下载
    /// 
    /// 保存当前下载进度，可以稍后恢复
    /// 暂停时会生成 resumeData，包含已下载的部分和位置信息
    func pause() {
        // 取消任务并保存恢复数据
        downloadTask?.cancel(byProducingResumeData: { [weak self] data in
            self?.resumeData = data
        })
    }
    
    /// 恢复下载
    /// 
    /// 从上次暂停的位置继续下载
    /// 需要有之前保存的 resumeData
    func resume() {
        // 确保有恢复数据
        guard let resumeData = resumeData else { return }
        
        // 使用恢复数据创建新的下载任务
        downloadTask = downloadSession.downloadTask(withResumeData: resumeData)
        downloadTask?.resume()
        
        // 清空恢复数据（已经使用）
        self.resumeData = nil
    }
    
    /// 取消下载
    /// 
    /// 完全取消下载，不保存进度
    func cancel() {
        downloadTask?.cancel()
        downloadTask = nil
        resumeData = nil
    }
    
    // ========================================================================
    // MARK: - 文件管理方法 (File Management)
    // ========================================================================
    
    /// 获取已下载的 IPA 列表
    /// 
    /// 扫描下载目录，返回所有已下载的 IPA 文件
    /// 按下载日期降序排列（最新的在前面）
    ///
    /// - Returns: IPA 文件信息数组
    static func getDownloadedIPAs() -> [IPAFile] {
        let fileManager = FileManager.default
        
        // 获取下载目录的所有文件
        guard let files = try? fileManager.contentsOfDirectory(
            at: downloadDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .creationDateKey],  // 预取文件大小和创建日期
            options: .skipsHiddenFiles  // 跳过隐藏文件
        ) else {
            return []
        }
        
        // 过滤和转换文件
        return files.compactMap { url -> IPAFile? in
            // 只处理 .ipa 文件
            guard url.pathExtension.lowercased() == "ipa" else { return nil }
            
            // 获取文件属性
            let attributes = try? fileManager.attributesOfItem(atPath: url.path)
            let fileSize = (attributes?[.size] as? Int64) ?? 0
            let creationDate = (attributes?[.creationDate] as? Date) ?? Date()
            
            // 创建 IPAFile 对象
            return IPAFile(
                url: url,
                name: url.deletingPathExtension().lastPathComponent,  // 不含扩展名的文件名
                fileSize: fileSize,
                downloadDate: creationDate
            )
        }.sorted { $0.downloadDate > $1.downloadDate }  // 按日期降序排列
    }
    
    /// 删除 IPA 文件
    /// 
    /// - Parameter url: 要删除的文件 URL
    /// - Throws: 删除失败时抛出错误
    static func deleteIPA(at url: URL) throws {
        try FileManager.default.removeItem(at: url)
    }
    
    /// 在 Finder 中显示文件
    /// 
    /// 打开 Finder 并选中指定文件
    /// 
    /// - Parameter url: 要显示的文件 URL
    static func revealInFinder(_ url: URL) {
        // NSWorkspace 是 macOS 的工作区管理器
        // selectFile 会在 Finder 中显示并选中文件
        NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
    }
    
    /// 获取磁盘使用情况
    /// 
    /// 计算下载目录的已用空间和系统可用空间
    ///
    /// - Returns: (已用空间, 可用空间) 元组，单位为字节
    static func getDiskUsage() -> (used: Int64, available: Int64) {
        let fileManager = FileManager.default
        
        // 计算已用空间（遍历所有文件累加大小）
        var usedSpace: Int64 = 0
        if let files = try? fileManager.contentsOfDirectory(
            at: downloadDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: .skipsHiddenFiles
        ) {
            for file in files {
                if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    usedSpace += Int64(size)
                }
            }
        }
        
        // 获取系统可用空间
        var availableSpace: Int64 = 0
        if let values = try? downloadDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) {
            availableSpace = values.volumeAvailableCapacityForImportantUsage ?? 0
        }
        
        return (usedSpace, availableSpace)
    }
}

// ============================================================================
// MARK: - URLSessionDownloadDelegate 实现
// ============================================================================

/// 下载代理扩展
/// 
/// 实现 URLSessionDownloadDelegate 协议来接收下载进度和完成事件
/// 这些方法由 URLSession 在下载过程中自动调用
extension IPADownloader: URLSessionDownloadDelegate {
    
    /// 下载完成回调
    ///
    /// 当下载任务完成时调用
    /// 需要将临时文件移动到目标位置，并注入 Sinf 数据
    ///
    /// - Parameters:
    ///   - session: URLSession 实例
    ///   - downloadTask: 完成的下载任务
    ///   - location: 临时文件的位置（系统自动清理，需要立即移走）
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // 验证 HTTP 响应
        guard let httpResponse = downloadTask.response as? HTTPURLResponse,
              httpResponse.statusCode == 200 else {
            completionHandler?(.failure(DownloadError.serverError))
            return
        }
        
        // 生成文件名
        // 使用 bundleId 作为主要文件名，版本号作为后缀
        // 这样文件名与下载链接中的包名保持一致
        let fileName: String
        if let app = currentApp {
            fileName = "\(app.bundleId)_\(app.version).ipa"
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: ":", with: "_")
        } else {
            fileName = downloadTask.response?.suggestedFilename ?? "download.ipa"
        }
        let destinationURL = Self.downloadDirectory.appendingPathComponent(fileName)
        
        do {
            // 如果目标文件已存在，先删除
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            
            // 移动临时文件到目标位置
            // 必须在这个回调返回前完成，否则临时文件会被系统删除
            try FileManager.default.moveItem(at: location, to: destinationURL)
            
            // 如果有 Sinf 数据，在后台线程注入到 IPA 文件中
            // 这样可以避免阻塞主线程，防止 UI 卡顿
            if !currentSinfs.isEmpty {
                let sinfsToInject = currentSinfs
                let completionCallback = completionHandler
                
                // 清理状态（在开始后台任务前）
                currentApp = nil
                currentSinfs = []
                
                // 在后台线程执行 Sinf 注入
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    do {
                        secureLog("[IPADownloader] 后台注入 \(sinfsToInject.count) 个 Sinf 数据...", level: .debug)
                        try self?.injectSinfs(to: destinationURL, sinfs: sinfsToInject)
                        
                        // 回到主线程通知成功
                        DispatchQueue.main.async {
                            completionCallback?(.success(destinationURL))
                        }
                    } catch {
                        // 回到主线程通知失败
                        DispatchQueue.main.async {
                            completionCallback?(.failure(error))
                        }
                    }
                }
            } else {
                // 没有 Sinf 数据，直接完成
                // 清理状态
                currentApp = nil
                currentSinfs = []
                
                // 通知下载成功
                completionHandler?(.success(destinationURL))
            }
        } catch {
            completionHandler?(.failure(error))
        }
    }
    
    /// 注入 Sinf 数据到 IPA 文件
    ///
    /// Sinf 数据是 Apple 的 DRM 信息，需要写入到 IPA 包中
    ///
    /// 注入逻辑：
    /// 1. 优先读取 SC_Info/Manifest.plist 中的 SinfPaths
    /// 2. 如果没有 Manifest，使用 Info.plist 的 CFBundleExecutable 作为 sinf 文件名
    ///
    /// - Parameters:
    ///   - ipaURL: IPA 文件路径
    ///   - sinfs: Sinf 数据数组
    private func injectSinfs(to ipaURL: URL, sinfs: [AppStoreAPI.SinfData]) throws {
        guard !sinfs.isEmpty else {
            secureLog("[IPADownloader] 没有 Sinf 数据需要注入", level: .debug)
            return
        }
        
        // 创建临时解压目录
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        
        defer {
            // 清理临时目录
            try? FileManager.default.removeItem(at: tempDir)
        }
        
        // 解压 IPA 文件
        let unzipProcess = Process()
        unzipProcess.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzipProcess.arguments = ["-q", ipaURL.path, "-d", tempDir.path]
        try unzipProcess.run()
        unzipProcess.waitUntilExit()
        
        guard unzipProcess.terminationStatus == 0 else {
            secureLog("[IPADownloader] 解压 IPA 失败", level: .error)
            throw DownloadError.writeError
        }
        
        // 查找 .app 目录（排除 Watch 扩展）
        let payloadDir = tempDir.appendingPathComponent("Payload")
        guard let contents = try? FileManager.default.contentsOfDirectory(at: payloadDir, includingPropertiesForKeys: nil),
              let appDir = contents.first(where: { $0.pathExtension == "app" && !$0.path.contains("/Watch/") }) else {
            secureLog("[IPADownloader] 未找到 .app 目录", level: .error)
            throw DownloadError.writeError
        }
        
        let bundleName = appDir.deletingPathExtension().lastPathComponent
        secureLog("[IPADownloader] Bundle 名称: \(bundleName)", level: .debug)
        
        // 尝试读取 Manifest.plist 获取 SinfPaths
        let scInfoDir = appDir.appendingPathComponent("SC_Info")
        let manifestPath = scInfoDir.appendingPathComponent("Manifest.plist")
        
        var sinfPaths: [String]? = nil
        
        if FileManager.default.fileExists(atPath: manifestPath.path) {
            secureLog("[IPADownloader] 找到 Manifest.plist", level: .debug)
            if let manifestData = try? Data(contentsOf: manifestPath),
               let manifest = try? PropertyListSerialization.propertyList(from: manifestData, format: nil) as? [String: Any],
               let paths = manifest["SinfPaths"] as? [String] {
                sinfPaths = paths
                secureLog("[IPADownloader] Manifest SinfPaths: \(paths)", level: .debug)
            }
        }
        
        // 确保 SC_Info 目录存在
        if !FileManager.default.fileExists(atPath: scInfoDir.path) {
            try FileManager.default.createDirectory(at: scInfoDir, withIntermediateDirectories: true)
        }
        
        if let sinfPaths = sinfPaths, !sinfPaths.isEmpty {
            // 使用 Manifest.plist 中的路径
            // 按顺序匹配 sinf 数据和路径
            for (index, relativePath) in sinfPaths.enumerated() {
                guard index < sinfs.count else {
                    secureLog("[IPADownloader] 警告：SinfPaths 数量 (\(sinfPaths.count)) 大于 sinf 数据数量 (\(sinfs.count))", level: .warning)
                    break
                }
                
                let sinf = sinfs[index]
                // relativePath 是相对于 .app 目录的路径，如 "SC_Info/xxx.sinf"
                let fullPath = appDir.appendingPathComponent(relativePath)
                
                // 确保父目录存在
                let parentDir = fullPath.deletingLastPathComponent()
                if !FileManager.default.fileExists(atPath: parentDir.path) {
                    try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
                }
                
                // 检查文件是否已存在
                if FileManager.default.fileExists(atPath: fullPath.path) {
                    secureLog("[IPADownloader] Sinf 文件已存在，跳过: \(relativePath)", level: .debug)
                    continue
                }
                
                try sinf.sinf.write(to: fullPath)
                secureLog("[IPADownloader] 写入 Sinf (从 Manifest): \(relativePath)", level: .debug)
            }
        } else {
            // 没有 Manifest，使用 Info.plist 的 CFBundleExecutable
            secureLog("[IPADownloader] 没有 Manifest.plist，使用 Info.plist", level: .debug)
            
            let infoPlistPath = appDir.appendingPathComponent("Info.plist")
            guard let infoData = try? Data(contentsOf: infoPlistPath),
                  let info = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
                  let bundleExecutable = info["CFBundleExecutable"] as? String else {
                secureLog("[IPADownloader] 无法读取 CFBundleExecutable", level: .error)
                throw DownloadError.writeError
            }
            
            secureLog("[IPADownloader] CFBundleExecutable: \(bundleExecutable)", level: .debug)
            
            // 使用第一个 sinf 数据，写入为 SC_Info/{CFBundleExecutable}.sinf
            let sinf = sinfs[0]
            let sinfPath = scInfoDir.appendingPathComponent("\(bundleExecutable).sinf")
            
            if FileManager.default.fileExists(atPath: sinfPath.path) {
                secureLog("[IPADownloader] Sinf 文件已存在，跳过: \(sinfPath.lastPathComponent)", level: .debug)
            } else {
                try sinf.sinf.write(to: sinfPath)
                secureLog("[IPADownloader] 写入 Sinf (从 Info.plist): \(sinfPath.lastPathComponent)", level: .debug)
            }
        }
        
        // 删除原始 IPA 文件
        try FileManager.default.removeItem(at: ipaURL)
        
        // 重新压缩为 IPA
        let zipProcess = Process()
        zipProcess.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zipProcess.currentDirectoryURL = tempDir
        zipProcess.arguments = ["-qr", ipaURL.path, "Payload"]
        try zipProcess.run()
        zipProcess.waitUntilExit()
        
        guard zipProcess.terminationStatus == 0 else {
            secureLog("[IPADownloader] 重新压缩 IPA 失败", level: .error)
            throw DownloadError.writeError
        }
        
        secureLog("[IPADownloader] Sinf 数据注入完成", level: .info)
    }
    
    /// 下载进度回调
    /// 
    /// 下载过程中定期调用，用于更新进度显示
    ///
    /// - Parameters:
    ///   - session: URLSession 实例
    ///   - downloadTask: 下载任务
    ///   - bytesWritten: 本次写入的字节数
    ///   - totalBytesWritten: 已下载的总字节数
    ///   - totalBytesExpectedToWrite: 预期的总字节数（文件大小）
    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        // 计算进度百分比
        // 如果服务器未提供总大小（-1），则进度为 0
        let progress = totalBytesExpectedToWrite > 0
            ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            : 0
        
        // 计算下载速度
        let now = Date()
        
        if let lastTime = lastUpdateTime {
            let timeDiff = now.timeIntervalSince(lastTime)
            // 每 0.3 秒更新一次速度，避免频繁波动
            if timeDiff >= 0.3 {
                let bytesDiff = totalBytesWritten - lastDownloadedBytes
                // 使用指数移动平均算法平滑速度值
                let newSpeed = Double(bytesDiff) / timeDiff  // 字节/秒
                // 如果是首次计算速度，直接使用新值；否则进行平滑处理
                if lastSpeed <= 0 {
                    lastSpeed = newSpeed
                } else {
                    // 平滑因子 0.3，使速度变化更平滑
                    lastSpeed = lastSpeed * 0.7 + newSpeed * 0.3
                }
                lastUpdateTime = now
                lastDownloadedBytes = totalBytesWritten
            }
        } else {
            // 首次调用，初始化时间和字节数
            lastUpdateTime = now
            lastDownloadedBytes = totalBytesWritten
        }
        
        // 调用进度回调，始终使用 lastSpeed（不会为 0）
        progressHandler?(progress, totalBytesWritten, totalBytesExpectedToWrite, lastSpeed)
    }
    
    /// 任务完成（或失败）回调
    /// 
    /// 当下载任务结束时调用（包括失败的情况）
    ///
    /// - Parameters:
    ///   - session: URLSession 实例
    ///   - task: URLSession 任务
    ///   - error: 错误信息（成功时为 nil）
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error = error {
            // 检查是否是用户主动取消
            if (error as NSError).code == NSURLErrorCancelled {
                return  // 取消不算错误，不通知
            }
            // 其他错误通知失败
            completionHandler?(.failure(error))
        }
        // 注意：成功的情况在 didFinishDownloadingTo 中处理
    }
}

// ============================================================================
// MARK: - 支持类型定义 (Supporting Types)
// ============================================================================

/// IPA 文件信息结构体
/// 
/// 表示一个已下载的 IPA 文件的信息
/// 用于在 UI 中显示已下载列表
struct IPAFile: Identifiable {
    
    /// 唯一标识符（SwiftUI 列表需要）
    let id = UUID()
    
    /// 文件路径
    let url: URL
    
    /// 文件名（不含扩展名）
    let name: String
    
    /// 文件大小（字节）
    let fileSize: Int64
    
    /// 下载日期
    let downloadDate: Date
    
    /// 格式化的文件大小
    /// 例如：1.2 GB, 500 MB
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
    
    /// 格式化的下载日期
    /// 例如：2024年1月1日 下午2:30
    var formattedDate: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: downloadDate)
    }
}

/// 下载错误枚举
/// 
/// 定义下载过程中可能出现的错误
enum DownloadError: LocalizedError {
    
    /// 服务器返回错误（非 200 状态码）
    case serverError
    
    /// 文件不存在
    case fileNotFound
    
    /// 写入文件失败
    case writeError
    
    /// 下载被取消
    case cancelled
    
    /// 错误描述（用于显示给用户）
    var errorDescription: String? {
        switch self {
        case .serverError:
            return "服务器错误"
        case .fileNotFound:
            return "文件不存在"
        case .writeError:
            return "写入文件失败"
        case .cancelled:
            return "下载已取消"
        }
    }
}