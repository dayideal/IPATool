//
//  AppIconFetcher.swift
//  IPATool
//
//  通过 Bundle ID 从 App Store 获取应用图标和详细信息
//

import Foundation
import AppKit

/// 应用简要信息（从 iTunes API 获取）
struct AppLookupInfo {
    let bundleId: String
    let trackId: Int
    let name: String
    let iconURL: URL?
    let seller: String?
    let version: String?
}

/// 应用图标和信息获取服务
/// 使用 iTunes Search API 根据 Bundle ID 获取应用图标和详细信息
class AppIconFetcher {
    
    // MARK: - 单例
    
    static let shared = AppIconFetcher()
    
    // MARK: - 属性
    
    /// 图标 URL 缓存（Bundle ID -> 图标 URL）
    private var iconURLCache: [String: URL] = [:]
    
    /// 图标图片缓存（URL -> NSImage）
    private var imageCache: [URL: NSImage] = [:]
    
    /// 应用信息缓存（Bundle ID -> AppLookupInfo）
    private var appInfoCache: [String: AppLookupInfo] = [:]
    
    /// 正在进行的请求（避免重复请求）
    private var pendingRequests: [String: Task<URL?, Never>] = [:]
    
    /// 正在进行的应用信息请求
    private var pendingAppInfoRequests: [String: Task<AppLookupInfo?, Never>] = [:]
    
    /// 缓存访问队列
    private let cacheQueue = DispatchQueue(label: "com.ipatool.iconCache", attributes: .concurrent)
    
    // MARK: - 初始化
    
    private init() {}
    
    // MARK: - 公共方法
    
    /// 获取应用详细信息
    /// - Parameters:
    ///   - bundleId: 应用的 Bundle ID
    ///   - countryCode: 国家代码（默认为 CN）
    /// - Returns: 应用信息，如果获取失败则返回 nil
    func getAppInfo(for bundleId: String, countryCode: String = "CN") async -> AppLookupInfo? {
        // 先检查缓存
        if let cachedInfo = getCachedAppInfo(for: bundleId) {
            return cachedInfo
        }
        
        // 检查是否有正在进行的请求
        if let pendingTask = getPendingAppInfoRequest(for: bundleId) {
            return await pendingTask.value
        }
        
        // 创建新的请求任务
        let task = Task<AppLookupInfo?, Never> { [weak self] in
            guard let self = self else { return nil }
            return await self.fetchAppInfo(bundleId: bundleId, countryCode: countryCode)
        }
        
        // 存储正在进行的请求
        setPendingAppInfoRequest(task, for: bundleId)
        
        let result = await task.value
        
        // 移除已完成的请求
        removePendingAppInfoRequest(for: bundleId)
        
        return result
    }
    
    /// 批量获取应用详细信息
    /// - Parameters:
    ///   - bundleIds: Bundle ID 数组
    ///   - countryCode: 国家代码
    /// - Returns: Bundle ID 到应用信息的映射字典
    func getAppInfos(for bundleIds: [String], countryCode: String = "CN") async -> [String: AppLookupInfo] {
        var results: [String: AppLookupInfo] = [:]
        
        // 使用 TaskGroup 并行获取
        await withTaskGroup(of: (String, AppLookupInfo?).self) { group in
            for bundleId in bundleIds {
                group.addTask {
                    let info = await self.getAppInfo(for: bundleId, countryCode: countryCode)
                    return (bundleId, info)
                }
            }
            
            for await (bundleId, info) in group {
                if let info = info {
                    results[bundleId] = info
                }
            }
        }
        
        return results
    }
    
    /// 获取应用图标 URL
    /// - Parameters:
    ///   - bundleId: 应用的 Bundle ID
    ///   - countryCode: 国家代码（默认为 CN）
    /// - Returns: 图标 URL，如果获取失败则返回 nil
    func getIconURL(for bundleId: String, countryCode: String = "CN") async -> URL? {
        // 先检查缓存
        if let cachedURL = getCachedURL(for: bundleId) {
            return cachedURL
        }
        
        // 检查是否有正在进行的请求
        if let pendingTask = getPendingRequest(for: bundleId) {
            return await pendingTask.value
        }
        
        // 创建新的请求任务
        let task = Task<URL?, Never> { [weak self] in
            guard let self = self else { return nil }
            
            // 清理 bundleId - 去除可能的空格和特殊字符
            let cleanedBundleId = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
            
            // 如果 bundleId 为空或无效，直接返回
            guard !cleanedBundleId.isEmpty else {
                print("[AppIconFetcher] bundleId 为空")
                return nil
            }
            
            // 使用 iTunes Search API 搜索应用
            // URL encode bundle ID to handle special characters
            guard let encodedBundleId = cleanedBundleId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                print("[AppIconFetcher] bundleId 编码失败: \(cleanedBundleId)")
                return nil
            }
            
            let urlString = "https://itunes.apple.com/lookup?bundleId=\(encodedBundleId)&country=\(countryCode)"
            guard let url = URL(string: urlString) else {
                print("[AppIconFetcher] URL 构建失败: \(urlString)")
                return nil
            }
            
            do {
                // 配置请求，设置更短的超时时间避免阻塞
                var request = URLRequest(url: url)
                request.timeoutInterval = 15
                request.setValue("application/json", forHTTPHeaderField: "Accept")
                
                let (data, response) = try await URLSession.shared.data(for: request)
                
                guard let httpResponse = response as? HTTPURLResponse else {
                    print("[AppIconFetcher] 非 HTTP 响应: \(cleanedBundleId)")
                    return nil
                }
                
                guard httpResponse.statusCode == 200 else {
                    print("[AppIconFetcher] HTTP 状态码错误: \(httpResponse.statusCode) for \(cleanedBundleId)")
                    return nil
                }
                
                // 解析 JSON 响应
                guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    print("[AppIconFetcher] JSON 解析失败: \(cleanedBundleId)")
                    return nil
                }
                
                guard let resultCount = json["resultCount"] as? Int, resultCount > 0 else {
                    // 没有找到应用，尝试其他国家/地区
                    if countryCode == "CN" {
                        return await self.getIconURL(for: bundleId, countryCode: "US")
                    } else if countryCode == "US" {
                        // 尝试日本商店
                        return await self.getIconURL(for: bundleId, countryCode: "JP")
                    }
                    print("[AppIconFetcher] 未找到应用: \(cleanedBundleId) (country: \(countryCode))")
                    return nil
                }
                
                guard let results = json["results"] as? [[String: Any]],
                      let firstResult = results.first else {
                    print("[AppIconFetcher] results 解析失败: \(cleanedBundleId)")
                    return nil
                }
                
                // 尝试获取图标 URL - 优先使用原始分辨率
                var artworkUrlString: String?
                
                // 首先尝试 artworkUrl512
                if let url512 = firstResult["artworkUrl512"] as? String, !url512.isEmpty {
                    artworkUrlString = url512
                }
                // 然后尝试 artworkUrl100 (最常见)
                else if let url100 = firstResult["artworkUrl100"] as? String, !url100.isEmpty {
                    // 直接使用 100x100，不做替换（512 可能不存在）
                    artworkUrlString = url100
                }
                // 最后尝试 artworkUrl60
                else if let url60 = firstResult["artworkUrl60"] as? String, !url60.isEmpty {
                    artworkUrlString = url60
                }
                
                guard let urlStr = artworkUrlString, let iconURL = URL(string: urlStr) else {
                    print("[AppIconFetcher] artworkUrl 解析失败: \(cleanedBundleId)")
                    // 如果 CN 失败，尝试 US
                    if countryCode == "CN" {
                        return await self.getIconURL(for: bundleId, countryCode: "US")
                    }
                    return nil
                }
                
                // 缓存结果
                self.cacheURL(iconURL, for: bundleId)
                
                return iconURL
                
            } catch {
                print("[AppIconFetcher] 获取图标失败: \(bundleId), 错误: \(error)")
                return nil
            }
        }
        
        // 存储正在进行的请求
        setPendingRequest(task, for: bundleId)
        
        let result = await task.value
        
        // 移除已完成的请求
        removePendingRequest(for: bundleId)
        
        return result
    }
    
    /// 批量获取应用图标 URL
    /// - Parameters:
    ///   - bundleIds: Bundle ID 数组
    ///   - countryCode: 国家代码
    /// - Returns: Bundle ID 到图标 URL 的映射字典
    func getIconURLs(for bundleIds: [String], countryCode: String = "CN") async -> [String: URL] {
        var results: [String: URL] = [:]
        
        // 使用 TaskGroup 并行获取
        await withTaskGroup(of: (String, URL?).self) { group in
            for bundleId in bundleIds {
                group.addTask {
                    let url = await self.getIconURL(for: bundleId, countryCode: countryCode)
                    return (bundleId, url)
                }
            }
            
            for await (bundleId, url) in group {
                if let url = url {
                    results[bundleId] = url
                }
            }
        }
        
        return results
    }
    
    /// 获取图标图片（带缓存）
    /// - Parameter url: 图标 URL
    /// - Returns: NSImage，如果获取失败则返回 nil
    func getIconImage(from url: URL) async -> NSImage? {
        // 检查图片缓存
        if let cachedImage = getCachedImage(for: url) {
            return cachedImage
        }
        
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let image = NSImage(data: data) {
                cacheImage(image, for: url)
                return image
            }
        } catch {
            print("[AppIconFetcher] 下载图标图片失败: \(url), 错误: \(error)")
        }
        
        return nil
    }
    
    /// 清空缓存
    func clearCache() {
        cacheQueue.async(flags: .barrier) {
            self.iconURLCache.removeAll()
            self.imageCache.removeAll()
            self.appInfoCache.removeAll()
        }
    }
    
    // MARK: - 私有方法 - 获取应用信息
    
    /// 从 iTunes API 获取应用信息
    private func fetchAppInfo(bundleId: String, countryCode: String) async -> AppLookupInfo? {
        // 清理 bundleId
        let cleanedBundleId = bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard !cleanedBundleId.isEmpty else {
            return nil
        }
        
        guard let encodedBundleId = cleanedBundleId.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }
        
        let urlString = "https://itunes.apple.com/lookup?bundleId=\(encodedBundleId)&country=\(countryCode)"
        guard let url = URL(string: urlString) else {
            return nil
        }
        
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                return nil
            }
            
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let resultCount = json["resultCount"] as? Int,
                  resultCount > 0,
                  let results = json["results"] as? [[String: Any]],
                  let firstResult = results.first else {
                // 尝试其他地区
                if countryCode == "CN" {
                    return await fetchAppInfo(bundleId: bundleId, countryCode: "US")
                } else if countryCode == "US" {
                    return await fetchAppInfo(bundleId: bundleId, countryCode: "JP")
                }
                return nil
            }
            
            // 解析应用信息
            guard let trackId = firstResult["trackId"] as? Int,
                  let name = firstResult["trackName"] as? String else {
                return nil
            }
            
            var iconURL: URL? = nil
            if let url512 = firstResult["artworkUrl512"] as? String, !url512.isEmpty {
                iconURL = URL(string: url512)
            } else if let url100 = firstResult["artworkUrl100"] as? String, !url100.isEmpty {
                iconURL = URL(string: url100)
            } else if let url60 = firstResult["artworkUrl60"] as? String, !url60.isEmpty {
                iconURL = URL(string: url60)
            }
            
            let seller = firstResult["sellerName"] as? String ?? firstResult["artistName"] as? String
            let version = firstResult["version"] as? String
            
            let info = AppLookupInfo(
                bundleId: cleanedBundleId,
                trackId: trackId,
                name: name,
                iconURL: iconURL,
                seller: seller,
                version: version
            )
            
            // 缓存结果
            cacheAppInfo(info, for: cleanedBundleId)
            
            // 同时缓存图标 URL
            if let iconURL = iconURL {
                cacheURL(iconURL, for: cleanedBundleId)
            }
            
            return info
            
        } catch {
            print("[AppIconFetcher] 获取应用信息失败: \(bundleId), 错误: \(error)")
            return nil
        }
    }
    
    // MARK: - 私有方法 - 缓存操作
    
    private func getCachedURL(for bundleId: String) -> URL? {
        cacheQueue.sync {
            iconURLCache[bundleId]
        }
    }
    
    private func cacheURL(_ url: URL, for bundleId: String) {
        cacheQueue.async(flags: .barrier) {
            self.iconURLCache[bundleId] = url
        }
    }
    
    private func getCachedImage(for url: URL) -> NSImage? {
        cacheQueue.sync {
            imageCache[url]
        }
    }
    
    private func cacheImage(_ image: NSImage, for url: URL) {
        cacheQueue.async(flags: .barrier) {
            self.imageCache[url] = image
        }
    }
    
    private func getCachedAppInfo(for bundleId: String) -> AppLookupInfo? {
        cacheQueue.sync {
            appInfoCache[bundleId]
        }
    }
    
    private func cacheAppInfo(_ info: AppLookupInfo, for bundleId: String) {
        cacheQueue.async(flags: .barrier) {
            self.appInfoCache[bundleId] = info
        }
    }
    
    private func getPendingRequest(for bundleId: String) -> Task<URL?, Never>? {
        cacheQueue.sync {
            pendingRequests[bundleId]
        }
    }
    
    private func setPendingRequest(_ task: Task<URL?, Never>, for bundleId: String) {
        cacheQueue.async(flags: .barrier) {
            self.pendingRequests[bundleId] = task
        }
    }
    
    private func removePendingRequest(for bundleId: String) {
        cacheQueue.async(flags: .barrier) {
            self.pendingRequests.removeValue(forKey: bundleId)
        }
    }
    
    private func getPendingAppInfoRequest(for bundleId: String) -> Task<AppLookupInfo?, Never>? {
        cacheQueue.sync {
            pendingAppInfoRequests[bundleId]
        }
    }
    
    private func setPendingAppInfoRequest(_ task: Task<AppLookupInfo?, Never>, for bundleId: String) {
        cacheQueue.async(flags: .barrier) {
            self.pendingAppInfoRequests[bundleId] = task
        }
    }
    
    private func removePendingAppInfoRequest(for bundleId: String) {
        cacheQueue.async(flags: .barrier) {
            self.pendingAppInfoRequests.removeValue(forKey: bundleId)
        }
    }
}
