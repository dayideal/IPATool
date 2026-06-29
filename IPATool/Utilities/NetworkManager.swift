//
//  NetworkManager.swift
//  IPATool
//
//  网络请求管理器
//  ============
//  这个文件提供了统一的网络请求管理功能
//  
//  主要功能：
//  1. 网络状态监控 - 检测网络连接状态和类型
//  2. HTTP 请求封装 - GET、POST 请求的便捷方法
//  3. 文件下载 - 下载文件到指定位置
//  4. 请求头构建 - App Store 和认证相关的请求头
//
//  设计模式：
//  - 单例模式：全局共享一个网络管理器实例
//  - 观察者模式：使用 @Published 属性发布网络状态变化
//
//  技术要点：
//  - 使用 Network 框架监控网络状态
//  - 使用 URLSession 进行网络请求
//  - 支持 JSON 和 PropertyList 格式
//

import Foundation      // 基础框架，提供 URLSession
import Network         // 网络框架，提供网络状态监控

// ============================================================================
// MARK: - NetworkManager 主类
// ============================================================================

/// 网络请求管理器
/// 
/// 提供网络状态监控和 HTTP 请求的统一接口
/// 使用单例模式，确保全局共享同一个配置
///
/// 使用示例：
/// ```swift
/// // 检查网络状态
/// if NetworkManager.shared.isConnected {
///     let (data, response) = try await NetworkManager.shared.get(url: myURL)
/// }
/// ```
class NetworkManager: ObservableObject {
    
    // ========================================================================
    // MARK: - 单例
    // ========================================================================
    
    /// 共享实例
    static let shared = NetworkManager()
    
    // ========================================================================
    // MARK: - 发布的属性（用于 UI 绑定）
    // ========================================================================
    
    /// 网络是否连接
    /// @Published 使得 SwiftUI 视图可以自动响应变化
    @Published var isConnected: Bool = true
    
    /// 当前连接类型
    @Published var connectionType: ConnectionType = .unknown
    
    // ========================================================================
    // MARK: - 私有属性
    // ========================================================================
    
    /// 网络路径监控器
    /// NWPathMonitor 是 Network 框架提供的网络状态监控类
    private let monitor = NWPathMonitor()
    
    /// 监控器运行的队列
    /// 使用独立的后台队列避免阻塞主线程
    private let monitorQueue = DispatchQueue(label: "NetworkMonitor")
    
    /// URL 会话
    /// 用于发送网络请求
    private let session: URLSession
    
    // ========================================================================
    // MARK: - 初始化
    // ========================================================================
    
    /// 私有初始化方法
    /// 配置 URLSession 并启动网络监控
    private init() {
        
        // 创建自定义的会话配置
        let config = URLSessionConfiguration.default
        
        // 请求超时时间（30秒）
        config.timeoutIntervalForRequest = 30
        
        // 资源加载超时时间（5分钟）
        config.timeoutIntervalForResource = 300
        
        // 等待网络连接
        // 如果网络暂时不可用，会等待而不是立即失败
        config.waitsForConnectivity = true
        
        // 默认请求头
        config.httpAdditionalHeaders = [
            "User-Agent": NetworkManager.userAgent
        ]
        
        // 创建会话
        session = URLSession(configuration: config)
        
        // 启动网络监控
        startMonitoring()
    }
    
    // ========================================================================
    // MARK: - 网络状态监控 (Connection Monitoring)
    // ========================================================================
    
    /// 开始监控网络状态
    /// 
    /// 监控器会在网络状态变化时回调
    /// 回调在后台队列执行，需要切换到主线程更新 UI
    private func startMonitoring() {
        
        // 设置路径更新处理器
        monitor.pathUpdateHandler = { [weak self] path in
            
            // 切换到主线程更新 @Published 属性
            DispatchQueue.main.async {
                
                // 检查网络是否可用
                // .satisfied 表示网络路径可用
                self?.isConnected = path.status == .satisfied
                
                // 判断连接类型
                if path.usesInterfaceType(.wifi) {
                    self?.connectionType = .wifi
                } else if path.usesInterfaceType(.cellular) {
                    self?.connectionType = .cellular
                } else if path.usesInterfaceType(.wiredEthernet) {
                    self?.connectionType = .ethernet
                } else {
                    self?.connectionType = .unknown
                }
            }
        }
        
        // 在后台队列启动监控
        monitor.start(queue: monitorQueue)
    }
    
    // ========================================================================
    // MARK: - HTTP 请求方法 (Request Methods)
    // ========================================================================
    
    /// 发送 GET 请求
    /// 
    /// - Parameters:
    ///   - url: 请求的 URL
    ///   - headers: 可选的额外请求头
    /// - Returns: (数据, 响应) 元组
    /// - Throws: 网络错误
    func get(url: URL, headers: [String: String]? = nil) async throws -> (Data, URLResponse) {
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        
        // 添加自定义请求头
        headers?.forEach { key, value in
            request.addValue(value, forHTTPHeaderField: key)
        }
        
        return try await session.data(for: request)
    }
    
    /// 发送 POST 请求
    /// 
    /// - Parameters:
    ///   - url: 请求的 URL
    ///   - body: 请求体数据
    ///   - contentType: 内容类型（默认 JSON）
    ///   - headers: 可选的额外请求头
    /// - Returns: (数据, 响应) 元组
    /// - Throws: 网络错误
    func post(
        url: URL,
        body: Data?,
        contentType: ContentType = .json,
        headers: [String: String]? = nil
    ) async throws -> (Data, URLResponse) {
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.addValue(contentType.rawValue, forHTTPHeaderField: "Content-Type")
        
        headers?.forEach { key, value in
            request.addValue(value, forHTTPHeaderField: key)
        }
        
        return try await session.data(for: request)
    }
    
    /// 发送 JSON POST 请求
    /// 
    /// 自动将 Encodable 对象编码为 JSON
    ///
    /// - Parameters:
    ///   - url: 请求的 URL
    ///   - body: 要发送的对象（必须遵循 Encodable）
    ///   - headers: 可选的额外请求头
    /// - Returns: (数据, 响应) 元组
    /// - Throws: 编码错误或网络错误
    func postJSON<T: Encodable>(
        url: URL,
        body: T,
        headers: [String: String]? = nil
    ) async throws -> (Data, URLResponse) {
        let jsonData = try JSONEncoder().encode(body)
        return try await post(url: url, body: jsonData, contentType: .json, headers: headers)
    }
    
    /// 发送 Property List POST 请求
    /// 
    /// Apple 的很多 API 使用 plist 格式
    ///
    /// - Parameters:
    ///   - url: 请求的 URL
    ///   - body: 字典格式的数据
    ///   - headers: 可选的额外请求头
    /// - Returns: (数据, 响应) 元组
    /// - Throws: 序列化错误或网络错误
    func postPlist(
        url: URL,
        body: [String: Any],
        headers: [String: String]? = nil
    ) async throws -> (Data, URLResponse) {
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: body,
            format: .xml,       // 使用 XML 格式的 plist
            options: 0
        )
        return try await post(url: url, body: plistData, contentType: .plist, headers: headers)
    }
    
    // ========================================================================
    // MARK: - 文件下载 (Download)
    // ========================================================================
    
    /// 下载文件
    /// 
    /// 将文件从 URL 下载到指定的本地路径
    ///
    /// - Parameters:
    ///   - url: 文件的下载地址
    ///   - destination: 本地保存路径
    /// - Throws: 网络错误或文件操作错误
    func download(from url: URL, to destination: URL) async throws {
        
        // 下载到临时文件
        let (tempURL, _) = try await session.download(from: url)
        
        let fileManager = FileManager.default
        
        // 如果目标文件已存在，先删除
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        
        // 移动临时文件到目标位置
        try fileManager.moveItem(at: tempURL, to: destination)
    }
    
    // ========================================================================
    // MARK: - User Agent 静态属性
    // ========================================================================
    
    /// 默认的 User-Agent
    /// 标识为 IPATool 应用
    static var userAgent: String {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        return "IPATool/1.0 macOS/\(osVersion)"
    }
    
    /// iTunes User-Agent
    /// 模拟 iTunes 客户端
    static var itunesUserAgent: String {
        "iTunes/12.12.9 (Macintosh; OS X 10.15.7) AppleWebKit/605.1.15"
    }
    
    /// App Store User-Agent
    /// 模拟 Apple Configurator 客户端
    static var appStoreUserAgent: String {
        "Configurator/2.15 (Macintosh; OS X 13.0; 22A380) AppleWebKit/2603.3.8"
    }
}

// ============================================================================
// MARK: - 支持类型定义 (Supporting Types)
// ============================================================================

/// 网络连接类型枚举
/// 
/// 表示设备当前的网络连接方式
enum ConnectionType: String {
    case wifi = "WiFi"              // 无线网络
    case cellular = "蜂窝网络"       // 移动数据（iOS 设备）
    case ethernet = "有线网络"       // 以太网
    case unknown = "未知"            // 未知类型
}

/// HTTP 内容类型枚举
/// 
/// 定义常用的 Content-Type 值
enum ContentType: String {
    case json = "application/json"                          // JSON 格式
    case plist = "application/x-apple-plist"                // Apple Property List 格式
    case xml = "application/xml"                            // XML 格式
    case form = "application/x-www-form-urlencoded"         // 表单格式
}

// ============================================================================
// MARK: - App Store 请求头扩展
// ============================================================================

extension NetworkManager {
    
    /// 构建 App Store 请求头
    /// 
    /// 包含访问 App Store API 所需的所有请求头
    ///
    /// - Parameters:
    ///   - storefront: 商店地区
    ///   - dsid: 目录服务 ID（可选，需要认证时使用）
    ///   - token: 认证令牌（可选）
    /// - Returns: 请求头字典
    static func appStoreHeaders(
        storefront: Storefront,
        dsid: String? = nil,
        token: String? = nil
    ) -> [String: String] {
        
        var headers: [String: String] = [
            // 模拟 Apple Configurator 的 User-Agent
            "User-Agent": appStoreUserAgent,
            // 商店前端标识（地区 + 版本）
            "X-Apple-Store-Front": "\(storefront.storefrontID),32",
            // 语言设置
            "X-Apple-I-Locale": storefront.languageCode,
            // 接受的响应格式
            "Accept": "application/json, text/javascript, */*; q=0.01",
            // 接受的语言
            "Accept-Language": "\(storefront.languageCode),en;q=0.9"
        ]
        
        // 如果提供了 dsid，添加到请求头
        if let dsid = dsid {
            headers["X-Dsid"] = dsid
        }
        
        // 如果提供了 token，添加到请求头
        if let token = token {
            headers["X-Token"] = token
        }
        
        return headers
    }
    
    /// 构建认证请求头
    /// 
    /// 用于 Apple ID 登录认证的请求头
    ///
    /// - Parameters:
    ///   - scnt: 会话计数器令牌（可选）
    ///   - sessionId: 会话 ID（可选）
    /// - Returns: 请求头字典
    static func authHeaders(
        scnt: String? = nil,
        sessionId: String? = nil
    ) -> [String: String] {
        
        var headers: [String: String] = [
            // 模拟 Xcode 客户端
            "User-Agent": "Xcode",
            "Accept": "application/json",
            "Content-Type": "application/json",
            // OAuth 客户端标识
            "X-Apple-OAuth-Client-Id": "XABBG36SBA",
            "X-Apple-OAuth-Client-Type": "firstPartyAuth",
            // Widget Key（Apple 的一种验证机制）
            "X-Apple-Widget-Key": "XABBG36SBA",
            // 客户端信息（浏览器和时区）
            "X-Apple-I-FD-Client-Info": "{\"U\":\"Mozilla/5.0\",\"L\":\"en-US\",\"Z\":\"GMT+08:00\"}"
        ]
        
        // 添加会话相关的头
        if let scnt = scnt {
            headers["scnt"] = scnt
        }
        
        if let sessionId = sessionId {
            headers["X-Apple-ID-Session-Id"] = sessionId
        }
        
        return headers
    }
}

// ============================================================================
// MARK: - 网络错误定义 (Error Handling)
// ============================================================================

/// 网络错误枚举
/// 
/// 定义可能发生的网络相关错误
/// 遵循 LocalizedError 提供用户友好的错误消息
enum NetworkError: LocalizedError {
    
    /// 无网络连接
    case noConnection
    
    /// 请求超时
    case timeout
    
    /// 服务器错误（包含 HTTP 状态码）
    case serverError(Int)
    
    /// 数据解析失败
    case decodingFailed
    
    /// 无效的响应
    case invalidResponse
    
    /// 未知错误
    case unknown(Error)
    
    /// 用户友好的错误描述
    var errorDescription: String? {
        switch self {
        case .noConnection:
            return "网络连接不可用"
        case .timeout:
            return "请求超时"
        case .serverError(let code):
            return "服务器错误 (\(code))"
        case .decodingFailed:
            return "数据解析失败"
        case .invalidResponse:
            return "无效的响应"
        case .unknown(let error):
            return error.localizedDescription
        }
    }
}

// ============================================================================
// MARK: - URLResponse 扩展
// ============================================================================

/// URLResponse 便捷扩展
/// 
/// 提供获取 HTTP 状态码和判断成功与否的便捷方法
extension URLResponse {
    
    /// 获取 HTTP 状态码
    /// 如果不是 HTTP 响应则返回 nil
    var httpStatusCode: Int? {
        (self as? HTTPURLResponse)?.statusCode
    }
    
    /// 判断请求是否成功
    /// 状态码 200-299 视为成功
    var isSuccess: Bool {
        guard let code = httpStatusCode else { return false }
        return (200...299).contains(code)
    }
}