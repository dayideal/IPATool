//
//  AppStoreAPI.swift
//  IPATool
//
//  App Store API 交互服务
//  =====================
//
//  主要功能：
//  1. 用户认证登录 - 使用 Apple ID 登录 App Store
//  2. 双重认证处理 - 支持 Apple 的两步验证
//  3. 应用搜索 - 在 App Store 中搜索应用
//  4. 应用查询 - 通过 Bundle ID 或 Track ID 查找应用
//  5. 已购应用获取 - 获取账号的购买历史
//  6. 应用购买 - 购买或获取免费应用
//  7. 下载链接获取 - 获取 IPA 文件的下载地址
//

import Foundation
import CryptoKit

// ============================================================================
// MARK: - AppStoreAPI 主类
// ============================================================================

class AppStoreAPI {
    
    // ========================================================================
    // MARK: - 属性定义
    // ========================================================================
    
    /// 关联的 Apple 账号
    private let account: AppleAccount
    
    /// 网络管理器实例
    private let networkManager = NetworkManager.shared
    
    // ------------------------------------------------------------------------
    // Apple 服务端点 URL
    // ------------------------------------------------------------------------
    
    /// 认证服务端点
    private let authEndpoint = "https://auth.itunes.apple.com/auth/v1/native/fast/"
    
    /// 购买服务端点
    private let buyEndpoint = "https://buy.itunes.apple.com/WebObjects/MZFinance.woa/wa"
    
    /// 搜索 API 端点
    private let searchEndpoint = "https://itunes.apple.com/search"
    
    /// 查询 API 端点
    private let lookupEndpoint = "https://itunes.apple.com/lookup"
    
    /// 商店服务端点
    private let storeEndpoint = "https://p25-buy.itunes.apple.com/WebObjects/MZFinance.woa/wa"
    
    // ------------------------------------------------------------------------
    // 客户端标识信息
    // ------------------------------------------------------------------------
    
    /// User-Agent 字符串
    private let userAgent = "Configurator/2.17 (Macintosh; OS X 15.2; 24C5089c) AppleWebKit/0620.1.16.11.6"
    
    /// 设备 GUID - 使用系统 MAC 地址（静态，所有账户共享）
    private static let deviceGUID: String = DeviceIdentifier.getOrCreate()
    
    // ========================================================================
    // MARK: - 初始化方法
    // ========================================================================
    
    init(account: AppleAccount) {
        self.account = account
    }
    
    // ========================================================================
    // MARK: - 认证功能 (Authentication)
    // ========================================================================
    
    /// 认证登录结果（内部使用）
    private enum LoginResponse {
        case success(AppleAccount)
        case codeRequired  // 需要 2FA
        case redirect(URL)
        case retry
        case failure(String)
    }
    
    /// 获取认证端点（先从 bag.xml 获取，失败时使用默认值）
    private func fetchAuthEndpoint() async -> URL {
        let defaultEndpoint = URL(string: "https://auth.itunes.apple.com/auth/v1/native/fast/")!
        
        var components = URLComponents()
        components.scheme = "https"
        components.host = "init.itunes.apple.com"
        components.path = "/bag.xml"
        components.queryItems = [URLQueryItem(name: "guid", value: AppStoreAPI.deviceGUID)]
        
        guard let bagURL = components.url else {
            return defaultEndpoint
        }
        
        var request = URLRequest(url: bagURL)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            
            // 提取 plist 数据（bag.xml 可能嵌套在 <Document><Protocol><plist> 中）
            let plistData = extractPlistFromBag(data: data)
            
            guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
                secureLog("[AppStoreAPI] bag.xml: 无法解析 plist，使用默认认证端点")
                return defaultEndpoint
            }
            
            // authenticateAccount 可能在 urlBag 字典中
            let urlBag = plist["urlBag"] as? [String: Any] ?? plist
            
            guard let authURLString = urlBag["authenticateAccount"] as? String,
                  let authURL = URL(string: authURLString) else {
                secureLog("[AppStoreAPI] bag.xml: 未找到 authenticateAccount，使用默认认证端点")
                return defaultEndpoint
            }
            
            secureLog("[AppStoreAPI] bag.xml: 认证端点 = \(authURL)")
            return normalizedAuthEndpoint(from: authURL.absoluteString) ?? authURL
        } catch {
            secureLog("[AppStoreAPI] bag.xml: 请求失败 \(error.localizedDescription)，使用默认认证端点")
            return defaultEndpoint
        }
    }
    
    /// 从 bag.xml 响应中提取 plist 数据
    /// bag XML 响应可能将 plist 嵌套在 <Document><Protocol><plist>...</plist> 中
    private func extractPlistFromBag(data: Data) -> Data {
        guard let xmlString = String(data: data, encoding: .utf8),
              let startRange = xmlString.range(of: "<plist"),
              let endRange = xmlString.range(of: "</plist>") else {
            return data
        }
        return Data(xmlString[startRange.lowerBound..<endRange.upperBound].utf8)
    }

    /// 规范化认证端点 URL
    ///
    /// bag.xml 返回的 authenticateAccount 端点在 auth.itunes.apple.com 主机上
    /// 不包含 /fast/ 子路径，但登录流程需要该子路径。
    /// 不带 /fast/ 的端点会 301 重定向到 HTML 页面，导致认证失败。
    /// 旧版端点保持不变直接通过。
    private func normalizedAuthEndpoint(from urlString: String) -> URL? {
        guard var comps = URLComponents(string: urlString) else { return nil }
        if comps.host == "auth.itunes.apple.com" {
            var path = comps.path
            while path.hasSuffix("/") {
                path.removeLast()
            }
            if !path.hasSuffix("/fast") {
                path += "/fast"
            }
            comps.path = path + "/"
        }
        return comps.url
    }
    
    /// 认证登录
    ///
    /// - Parameters:
    ///   - email: Apple ID
    ///   - password: 密码
    ///   - authCode: 双重认证验证码（可选）
    /// - Returns: 登录结果
    func authenticate(email: String, password: String, authCode: String? = nil) async throws -> LoginResult {
        let code = authCode?.replacingOccurrences(of: " ", with: "") ?? ""
        secureLog("[AppStoreAPI] authenticate 开始: email=\(SecureLogger.shared.maskEmail(email)), hasCode=\(!code.isEmpty)")
        
        // 先从 bag.xml 获取正确的认证端点
        let bagAuthEndpoint = await fetchAuthEndpoint()
        
        // 将 GUID 添加到端点 URL
        var bagComponents = URLComponents(url: bagAuthEndpoint, resolvingAgainstBaseURL: true) ?? URLComponents()
        if bagComponents.queryItems == nil {
            bagComponents.queryItems = []
        }
        if !(bagComponents.queryItems?.contains(where: { $0.name == "guid" }) ?? false) {
            bagComponents.queryItems?.append(URLQueryItem(name: "guid", value: AppStoreAPI.deviceGUID))
        }
        let initialEndpoint = bagComponents.url ?? bagAuthEndpoint
        
        var requestEndpoint = initialEndpoint
        var cookies = account.cookies
        var storeFront = ""
        var pod: String? = account.pod
        var currentAttempt = 1
        var redirectAttempt = 0
        var lastError: Error?
        
        // 重试逻辑
        while currentAttempt <= 2 && redirectAttempt <= 3 {
            defer { currentAttempt += 1 }
            
            do {
                let request = try makeAuthRequest(
                    endpoint: requestEndpoint,
                    email: email,
                    password: password,
                    code: code,
                    cookies: cookies
                )
                
                // 在循环内创建 session
                let session = createNoRedirectSession()
                secureLog("[AppStoreAPI] 发送认证请求 (尝试 \(currentAttempt)/2, 重定向 \(redirectAttempt)/3)")
                let (data, response) = try await session.data(for: request)
                
                guard let httpResponse = response as? HTTPURLResponse else {
                    throw AccountError.networkError(URLError(.badServerResponse))
                }
                
                secureLog("[AppStoreAPI] 收到响应: HTTP \(httpResponse.statusCode), 数据大小: \(data.count) bytes")
                
                // 解析响应（Cookie 会在 parseAuthResponse 中累积到 cookies 变量）
                let result = try parseAuthResponse(
                    data: data,
                    response: httpResponse,
                    email: email,
                    password: password,
                    code: code,
                    cookies: &cookies,
                    storeFront: &storeFront,
                    pod: &pod
                )
                
                switch result {
                case .success(let updatedAccount):
                    secureLog("[AppStoreAPI] 认证成功！")
                    return .success(updatedAccount)
                    
                case .redirect(let url):
                    secureLog("[AppStoreAPI] 处理重定向到: \(url)")
                    requestEndpoint = url
                    currentAttempt -= 1  // 重定向时允许额外一次尝试
                    redirectAttempt += 1
                    continue
                    
                case .codeRequired:
                    secureLog("[AppStoreAPI] 需要双重认证验证码")
                    currentAttempt += 65535  // 停止循环
                    return .requiresTwoFactor
                    
                case .retry:
                    secureLog("[AppStoreAPI] 服务器要求重试...")
                    continue
                    
                case .failure(let message):
                    secureLog("[AppStoreAPI] 认证失败: \(message)")
                    throw AccountError.unknownError(message)
                }
            } catch let error as AccountError {
                // AccountError 直接抛出，不重试
                throw error
            } catch {
                lastError = error
                secureLog("[AppStoreAPI] 认证尝试 \(currentAttempt) 异常: \(error.localizedDescription)")
            }
        }
        
        // 所有重试都失败了
        secureLog("[AppStoreAPI] 所有重试都失败，currentAttempt=\(currentAttempt), redirectAttempt=\(redirectAttempt)")
        
        if let lastError {
            throw lastError
        }
        throw AccountError.unknownError("认证失败，原因未知")
    }
    
    /// 使用验证码进行双重认证
    func verifyTwoFactor(code: String) async throws -> AppleAccount {
        guard let password = try? KeychainHelper.shared.getPassword(for: account.email) else {
            throw AccountError.unknownError("无法获取保存的密码，请重新登录")
        }
        
        let result = try await authenticate(email: account.email, password: password, authCode: code)
        
        switch result {
        case .success(let updatedAccount):
            return updatedAccount
        case .requiresTwoFactor:
            throw AccountError.twoFactorFailed
        case .failure(let error):
            throw error
        }
    }
    
    /// 刷新密码令牌
    /// 使用账号中保存的 Cookie 进行认证
    ///
    /// - Parameter account: 要刷新令牌的账号（包含已保存的 Cookie）
    /// - Returns: 更新后的账号
    static func rotatePasswordToken(for account: AppleAccount) async throws -> AppleAccount {
        guard let password = try? KeychainHelper.shared.getPassword(for: account.email) else {
            throw AccountError.unknownError("无法获取保存的密码，请重新登录")
        }
        
        secureLog("[AppStoreAPI] rotatePasswordToken 开始: email=\(SecureLogger.shared.maskEmail(account.email)), cookies=\(account.cookies.count)")
        
        // 创建临时 API 实例
        let api = AppStoreAPI(account: account)
        
        // 使用账号的 Cookie 进行认证（不传验证码）
        let result = try await api.authenticate(email: account.email, password: password)
        
        switch result {
        case .success(let updatedAccount):
            secureLog("[AppStoreAPI] rotatePasswordToken 成功")
            return updatedAccount
        case .requiresTwoFactor:
            // 如果仍然需要 2FA，说明 Cookie 已过期
            secureLog("[AppStoreAPI] rotatePasswordToken 失败：Cookie 已过期，需要重新登录")
            throw AccountError.unknownError("会话已过期，请重新登录")
        case .failure(let error):
            throw error
        }
    }
    
    // ------------------------------------------------------------------------
    // 私有认证辅助方法
    // ------------------------------------------------------------------------
    
    /// 创建认证端点 URL（GUID 在 URL 参数中）
    private func createAuthEndpoint() throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "auth.itunes.apple.com"
        components.path = "/auth/v1/native/fast/"
        components.queryItems = [
            URLQueryItem(name: "guid", value: AppStoreAPI.deviceGUID)
        ]
        
        guard let url = components.url else {
            throw AccountError.unknownError("无法创建认证 URL")
        }
        return url
    }
    
    /// 创建认证请求
    private func makeAuthRequest(
        endpoint: URL,
        email: String,
        password: String,
        code: String,
        cookies: [Cookie]
    ) throws -> URLRequest {
        // 请求参数
        let parameters: [String: String] = [
            "appleId": email,
            "attempt": code.isEmpty ? "4" : "2",
            "guid": AppStoreAPI.deviceGUID,
            "password": "\(password)\(code)",
            "rmp": "0",
            "why": "signIn"
        ]
        
        let bodyData = try PropertyListSerialization.data(
            fromPropertyList: parameters,
            format: .xml,
            options: 0
        )
        
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = bodyData
        request.timeoutInterval = 30
        
        // 设置请求头
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
        
        // 添加 Cookie
        if let cookieString = cookies.buildCookieString(for: endpoint) {
            request.setValue(cookieString, forHTTPHeaderField: "Cookie")
        }
        
        secureLog("[AppStoreAPI] 请求 URL: \(endpoint)")
        secureLog("[AppStoreAPI] 请求参数: attempt=\(code.isEmpty ? "4" : "2"), guid=\(SecureLogger.shared.maskDeviceId(AppStoreAPI.deviceGUID))")
        
        return request
    }
    
    /// 解析认证响应
    private func parseAuthResponse(
        data: Data,
        response: HTTPURLResponse,
        email: String,
        password: String,
        code: String,
        cookies: inout [Cookie],
        storeFront: inout String,
        pod: inout String?
    ) throws -> LoginResponse {
        // 1. 合并 Cookie
        if let url = response.url {
            cookies.mergeCookies(from: response, url: url)
        }
        
        // 2. 读取 StoreFront 值
        if let storeFrontHeader = response.value(forHTTPHeaderField: "x-set-apple-store-front") ??
                                   response.value(forHTTPHeaderField: "X-Set-Apple-Store-Front") {
            let components = storeFrontHeader.components(separatedBy: "-")
            if let first = components.first, !first.isEmpty {
                storeFront = first
            }
        }
        
        // 3. 读取 pod 值（影响后续购买/下载使用的主机名）
        if let podValue = response.value(forHTTPHeaderField: "pod"), !podValue.isEmpty {
            pod = podValue
            secureLog("[AppStoreAPI] auth: 收到 pod 值: \(podValue)")
        }
        
        secureLog("[AppStoreAPI] HTTP 状态码: \(response.statusCode)")
        secureLog("[AppStoreAPI] StoreFront: \(storeFront)")
        
        // 3. 处理 302 重定向
        if response.statusCode == 302 {
            guard let location = response.value(forHTTPHeaderField: "Location"),
                  let url = URL(string: location) else {
                return .failure("无法获取重定向位置")
            }
            secureLog("[AppStoreAPI] 重定向到: \(location)")
            return .redirect(url)
        }
        
        // 4. 检查响应体是否为空
        guard !data.isEmpty else {
            secureLog("[AppStoreAPI] 响应体为空，HTTP 状态码: \(response.statusCode)")
            return .failure("响应体为空")
        }
        
        // 5. 解析 plist 响应
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return .failure("无法解析响应")
        }
        
        let failureTypeOptional = plist["failureType"] as? String
        let customerMessage = plist["customerMessage"] as? String
        
        // 6. 检查是否需要双重认证
        // 条件：
        // - failureType 存在且为空字符串
        // - code 为空（首次登录，没有验证码）
        // - customerMessage == "MZFinance.BadLogin.Configurator_message"
        if let failureType = failureTypeOptional,
           failureType.isEmpty,
           code.isEmpty,
           customerMessage == "MZFinance.BadLogin.Configurator_message" {
            secureLog("[AppStoreAPI] 检测到需要双重认证")
            return .codeRequired
        }
        
        // 7.5 检查 2FA 验证码是否无效（failureType == "5005"）
        if let failureType = failureTypeOptional, failureType == "5005" {
            secureLog("[AppStoreAPI] 2FA 验证码无效 (failureType: 5005)")
            return .failure("2FA 验证码无效，请重新获取验证码")
        }
        
        // 7. 获取错误消息
        let failureMessage = (plist["dialog"] as? [String: Any])?["explanation"] as? String ?? customerMessage
        
        // 8. 尝试提取账户信息；如果获取失败，使用 failureMessage 作为错误信息
        guard let accountInfo = plist["accountInfo"] as? [String: Any] else {
            // 没有 accountInfo，表示认证失败
            
            // 检查是否有明确的错误类型
            if let failureType = failureTypeOptional {
                if !failureType.isEmpty {
                    // failureType 非空 = 明确的错误（如密码错误）
                    secureLog("[AppStoreAPI] 认证失败，错误类型: \(failureType)")
                    return .failure(failureMessage ?? "账号或密码错误")
                }
                // failureType 为空字符串的情况已在上面的 2FA 检测中处理
            }
            
            // 如果在 2FA 流程中（有验证码），失败通常是验证码错误
            if !code.isEmpty {
                return .failure(failureMessage ?? "验证码错误或已过期")
            }
            
            // 其他情况：可能是密码错误或其他认证问题
            // 使用 failureMessage 或默认的错误消息
            return .failure(failureMessage ?? "账号或密码错误")
        }
        
        guard let address = accountInfo["address"] as? [String: Any] else {
            return .failure(failureMessage ?? "认证失败，缺少地址信息")
        }
        
        // 9. 提取必要字段
        let appleId = accountInfo["appleId"] as? String
        let firstName = address["firstName"] as? String
        let lastName = address["lastName"] as? String
        let passwordToken = plist["passwordToken"] as? String
        let dsPersonId: String?
        
        if let dsId = plist["dsPersonId"] as? String {
            dsPersonId = dsId
        } else if let dsId = plist["dsPersonId"] as? Int {
            dsPersonId = String(dsId)
        } else {
            dsPersonId = nil
        }
        
        // 11. 验证必要字段
        guard let validAppleId = appleId, !validAppleId.isEmpty else {
            return .failure(failureMessage ?? "无法读取 appleId")
        }
        // storeFront 为空时使用账户预设的 storefront ID 作为后备
        // 某些 Apple 服务器响应可能不包含 X-Set-Apple-Store-Front 头部
        let effectiveStoreFront = storeFront.isEmpty ? account.storefront.storefrontID : storeFront
        guard let validFirstName = firstName else {
            return .failure(failureMessage ?? "无法读取 firstName")
        }
        guard let validLastName = lastName else {
            return .failure(failureMessage ?? "无法读取 lastName")
        }
        guard let validPasswordToken = passwordToken else {
            return .failure(failureMessage ?? "无法读取 passwordToken")
        }
        guard let validDsPersonId = dsPersonId else {
            return .failure(failureMessage ?? "无法读取 dsPersonId")
        }
        
        secureLog("[AppStoreAPI] 认证成功!")
        secureLog("[AppStoreAPI] appleId: \(SecureLogger.shared.maskEmail(validAppleId))")
        secureLog("[AppStoreAPI] name: \(validFirstName) \(validLastName)")
        secureLog("[AppStoreAPI] dsPersonId: \(SecureLogger.shared.maskToken(validDsPersonId))")
        secureLog("[AppStoreAPI] effectiveStoreFront: \(effectiveStoreFront)")
        if let podValue = pod {
            secureLog("[AppStoreAPI] pod: \(podValue)")
        }
        
        // 12. 创建更新后的账号
        var updatedAccount = account
        updatedAccount.email = email
        updatedAccount.appleId = validAppleId
        updatedAccount.firstName = validFirstName
        updatedAccount.lastName = validLastName
        updatedAccount.passwordToken = validPasswordToken
        updatedAccount.directoryServicesID = validDsPersonId
        updatedAccount.cookies = cookies
        updatedAccount.isLoggedIn = true
        updatedAccount.lastLoginDate = Date()
        // 保存 pod 值，影响后续购买/下载请求的主机名选择
        updatedAccount.pod = pod
        
        // 根据 effectiveStoreFront 更新地区（优先使用服务器返回的值，否则保留账户原有地区）
        if let storefront = Storefront.allCases.first(where: { $0.storefrontID == effectiveStoreFront }) {
            updatedAccount.storefront = storefront
        }
        
        return .success(updatedAccount)
    }
    
    /// 创建禁用自动重定向的 URLSession
    private func createNoRedirectSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        
        let delegate = NoRedirectDelegate()
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }
    
    // ========================================================================
    // MARK: - 排行榜功能 (Top Charts)
    // ========================================================================
    
    /// 排行榜类型
    enum ChartType: String {
        case topFree = "top-free"
        case topPaid = "top-paid"
        case topGrossing = "top-grossing"
    }
    
    /// 获取 App Store 排行榜
    /// - Parameters:
    ///   - type: 排行榜类型（免费榜、付费榜、畅销榜）
    ///   - genreId: 分类 ID（如 "6014" 为游戏），nil 表示全部分类
    ///   - limit: 获取数量（最大 200）
    func getTopCharts(type: ChartType, genreId: String? = nil, limit: Int = 50) async throws -> [AppInfo] {
        let country = account.storefront.countryCode
        
        // 构建 URL - 如果有分类 ID，则添加到路径中
        // 格式：https://rss.applemarketingtools.com/api/v2/{country}/apps/{type}/{genre}/{limit}/apps.json
        // 或：https://rss.applemarketingtools.com/api/v2/{country}/apps/{type}/{limit}/apps.json
        var urlString: String
        if let genreId = genreId, genreId != "0" {
            urlString = "https://rss.applemarketingtools.com/api/v2/\(country)/apps/\(type.rawValue)/\(genreId)/\(min(limit, 200))/apps.json"
        } else {
            urlString = "https://rss.applemarketingtools.com/api/v2/\(country)/apps/\(type.rawValue)/\(min(limit, 200))/apps.json"
        }
        
        secureLog("[AppStoreAPI] 获取排行榜: type=\(type.rawValue), country=\(country), genreId=\(genreId ?? "全部"), limit=\(limit)")
        
        guard let url = URL(string: urlString) else {
            throw AccountError.unknownError("无效的排行榜 URL")
        }
        
        let (data, response) = try await URLSession.shared.data(from: url)
        
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw AccountError.unknownError("获取排行榜失败")
        }
        
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let feed = json["feed"] as? [String: Any],
              let results = feed["results"] as? [[String: Any]] else {
            throw AccountError.unknownError("解析排行榜数据失败")
        }
        
        secureLog("[AppStoreAPI] 排行榜获取成功，共 \(results.count) 个应用")
        
        var apps: [AppInfo] = []
        for (index, item) in results.enumerated() {
            if let app = parseChartItem(item, rank: index + 1) {
                apps.append(app)
            }
        }
        
        return apps
    }
    
    private func parseChartItem(_ item: [String: Any], rank: Int) -> AppInfo? {
        guard let id = item["id"] as? String,
              let trackId = Int(id),
              let name = item["name"] as? String,
              let artistName = item["artistName"] as? String else {
            return nil
        }
        
        var iconURL: URL? = nil
        if let artworkUrl = item["artworkUrl100"] as? String {
            let largeUrl = artworkUrl.replacingOccurrences(of: "100x100", with: "512x512")
            iconURL = URL(string: largeUrl)
        }
        
        var genres: [String] = []
        if let genreArray = item["genres"] as? [[String: Any]] {
            genres = genreArray.compactMap { $0["name"] as? String }
        }
        
        let bundleId = (item["bundleId"] as? String) ?? "com.unknown.\(trackId)"
        
        return AppInfo(
            trackId: trackId,
            bundleId: bundleId,
            name: name,
            version: "",
            seller: artistName,
            iconURL: iconURL,
            description: nil,
            releaseNotes: nil,
            releaseDate: nil,
            price: 0,
            formattedPrice: "免费",
            currency: "CNY",
            fileSizeBytes: nil,
            minimumOsVersion: nil,
            supportedDevices: [],
            screenshots: [],
            genres: genres,
            rating: nil,
            ratingCount: nil,
            contentRating: nil
        )
    }
    
    // ========================================================================
    // MARK: - 应用搜索功能 (App Search)
    // ========================================================================
    
    func searchApps(query: String, limit: Int = 50) async throws -> [AppInfo] {
        if let results = try? await searchAppsViaWebAPI(query: query, limit: limit), !results.isEmpty {
            return results
        }
        
        return try await searchAppsViaITunes(query: query, limit: limit)
    }
    
    private func searchAppsViaWebAPI(query: String, limit: Int = 50) async throws -> [AppInfo] {
        let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let urlString = "https://search.itunes.apple.com/WebObjects/MZStore.woa/wa/search?clientApplication=Software&term=\(encodedQuery)"
        
        guard let url = URL(string: urlString) else {
            throw AccountError.unknownError("无效的搜索 URL")
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.addValue(buildStorefrontHeader(), forHTTPHeaderField: "X-Apple-Store-Front")
        request.addValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.addValue("application/json", forHTTPHeaderField: "Accept")
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw AccountError.unknownError("搜索失败")
        }
        
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return parseWebSearchResponse(json)
        }
        
        if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
            return parseWebSearchResponse(plist)
        }
        
        throw AccountError.unknownError("无法解析搜索响应")
    }
    
    private func parseWebSearchResponse(_ response: [String: Any]) -> [AppInfo] {
        var apps: [AppInfo] = []
        
        if let bubbles = response["bubbles"] as? [[String: Any]] {
            for bubble in bubbles {
                if let results = bubble["results"] as? [[String: Any]] {
                    for item in results {
                        if let app = parseWebSearchItem(item) {
                            apps.append(app)
                        }
                    }
                }
            }
        }
        
        if let storePlatformData = response["storePlatformData"] as? [String: Any],
           let productsSection = storePlatformData["products"] as? [String: Any],
           let products = productsSection["data"] as? [[String: Any]] {
            for item in products {
                if let app = parseWebSearchItem(item) {
                    apps.append(app)
                }
            }
        }
        
        if let results = response["results"] as? [[String: Any]] {
            for item in results {
                if let app = parseWebSearchItem(item) {
                    apps.append(app)
                }
            }
        }
        
        return apps
    }
    
    private func parseWebSearchItem(_ item: [String: Any]) -> AppInfo? {
        let trackId: Int
        if let id = item["id"] as? Int {
            trackId = id
        } else if let id = item["trackId"] as? Int {
            trackId = id
        } else if let id = item["adamId"] as? Int {
            trackId = id
        } else if let idString = item["id"] as? String, let id = Int(idString) {
            trackId = id
        } else {
            return nil
        }
        
        let name: String
        if let n = item["name"] as? String {
            name = n
        } else if let n = item["trackName"] as? String {
            name = n
        } else if let n = item["title"] as? String {
            name = n
        } else {
            return nil
        }
        
        let seller: String
        if let s = item["artistName"] as? String {
            seller = s
        } else if let s = item["sellerName"] as? String {
            seller = s
        } else if let s = item["artist"] as? String {
            seller = s
        } else {
            seller = "未知开发商"
        }
        
        let bundleId = (item["bundleId"] as? String) ?? "com.unknown.\(trackId)"
        let version = (item["version"] as? String) ?? ""
        
        var iconURL: URL? = nil
        if let artwork = item["artwork"] as? [String: Any],
           let urlStr = artwork["url"] as? String {
            let largeUrl = urlStr
                .replacingOccurrences(of: "{w}", with: "512")
                .replacingOccurrences(of: "{h}", with: "512")
                .replacingOccurrences(of: "{f}", with: "png")
            iconURL = URL(string: largeUrl)
        } else if let urlStr = item["artworkUrl512"] as? String {
            iconURL = URL(string: urlStr)
        } else if let urlStr = item["artworkUrl100"] as? String {
            iconURL = URL(string: urlStr.replacingOccurrences(of: "100x100", with: "512x512"))
        }
        
        var genres: [String] = []
        if let genreNames = item["genres"] as? [[String: Any]] {
            genres = genreNames.compactMap { $0["name"] as? String }
        } else if let genreNames = item["genres"] as? [String] {
            genres = genreNames
        } else if let genre = item["genre"] as? String {
            genres = [genre]
        }
        
        let price = (item["price"] as? Double) ?? 0
        var formattedPrice = "免费"
        if let priceStr = item["formattedPrice"] as? String {
            formattedPrice = priceStr
        } else if price > 0 {
            formattedPrice = String(format: "¥%.2f", price)
        }
        
        let rating = item["averageUserRating"] as? Double
        let ratingCount = item["userRatingCount"] as? Int
        
        return AppInfo(
            trackId: trackId,
            bundleId: bundleId,
            name: name,
            version: version,
            seller: seller,
            iconURL: iconURL,
            description: item["description"] as? String,
            releaseNotes: item["releaseNotes"] as? String,
            releaseDate: nil,
            price: price,
            formattedPrice: formattedPrice,
            currency: "CNY",
            fileSizeBytes: (item["fileSizeBytes"] as? String).flatMap { Int64($0) },
            minimumOsVersion: item["minimumOsVersion"] as? String,
            supportedDevices: [],
            screenshots: [],
            genres: genres,
            rating: rating,
            ratingCount: ratingCount,
            contentRating: item["contentAdvisoryRating"] as? String
        )
    }
    
    private func searchAppsViaITunes(query: String, limit: Int = 50) async throws -> [AppInfo] {
        var components = URLComponents(string: searchEndpoint)!
        components.queryItems = [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "country", value: account.storefront.countryCode),
            URLQueryItem(name: "media", value: "software"),
            URLQueryItem(name: "entity", value: "software"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let result = try JSONDecoder().decode(ITunesSearchResult.self, from: data)
        
        return result.results.map { $0.toAppInfo() }
    }
    
    func lookupApp(bundleId: String) async throws -> AppInfo? {
        var components = URLComponents(string: lookupEndpoint)!
        components.queryItems = [
            URLQueryItem(name: "bundleId", value: bundleId),
            URLQueryItem(name: "country", value: account.storefront.countryCode)
        ]
        
        let url = components.url!
        secureLog("[AppStoreAPI] lookupApp(bundleId) URL: \(url)")
        
        let (data, response) = try await URLSession.shared.data(from: url)
        
        if let httpResponse = response as? HTTPURLResponse {
            secureLog("[AppStoreAPI] lookupApp(bundleId) HTTP Status: \(httpResponse.statusCode)")
        }
        
        let result = try JSONDecoder().decode(ITunesSearchResult.self, from: data)
        secureLog("[AppStoreAPI] lookupApp(bundleId) 结果数量: \(result.resultCount)")
        
        return result.results.first?.toAppInfo()
    }
    
    func lookupApp(trackId: Int) async throws -> AppInfo? {
        var components = URLComponents(string: lookupEndpoint)!
        components.queryItems = [
            URLQueryItem(name: "id", value: String(trackId)),
            URLQueryItem(name: "country", value: account.storefront.countryCode)
        ]
        
        let url = components.url!
        secureLog("[AppStoreAPI] lookupApp(trackId) URL: \(url)")
        
        let (data, response) = try await URLSession.shared.data(from: url)
        
        if let httpResponse = response as? HTTPURLResponse {
            secureLog("[AppStoreAPI] lookupApp(trackId) HTTP Status: \(httpResponse.statusCode)")
        }
        
        let result = try JSONDecoder().decode(ITunesSearchResult.self, from: data)
        secureLog("[AppStoreAPI] lookupApp(trackId) 结果数量: \(result.resultCount)")
        
        return result.results.first?.toAppInfo()
    }
    
    func lookupApps(trackIds: [Int]) async throws -> [Int: AppInfo] {
        guard !trackIds.isEmpty else { return [:] }
        
        let idsString = trackIds.map { String($0) }.joined(separator: ",")
        
        var components = URLComponents(string: lookupEndpoint)!
        components.queryItems = [
            URLQueryItem(name: "id", value: idsString),
            URLQueryItem(name: "country", value: account.storefront.countryCode)
        ]
        
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let result = try JSONDecoder().decode(ITunesSearchResult.self, from: data)
        
        var appMap: [Int: AppInfo] = [:]
        for item in result.results {
            let app = item.toAppInfo()
            appMap[app.trackId] = app
        }
        
        return appMap
    }
    
    // ========================================================================
    // MARK: - 已购应用功能 (Purchased Apps)
    // ========================================================================
    
    func getPurchasedApps() async throws -> [AppInfo] {
        guard account.isLoggedIn, let dsid = account.directoryServicesID else {
            throw AccountError.unknownError("请先登录")
        }
        
        let url = URL(string: "\(storeEndpoint)/purchaseHistory")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue(buildStorefrontHeader(), forHTTPHeaderField: "X-Apple-Store-Front")
        request.addValue(dsid, forHTTPHeaderField: "X-Dsid")
        request.addValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.addValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
        
        // 添加 Cookie
        if let cookieString = account.cookies.buildCookieString(for: url) {
            request.addValue(cookieString, forHTTPHeaderField: "Cookie")
        }
        
        let parameters: [String: Any] = [
            "dsPersonId": dsid
        ]
        
        request.httpBody = try PropertyListSerialization.data(
            fromPropertyList: parameters,
            format: .xml,
            options: 0
        )
        
        let (data, response) = try await URLSession.shared.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw AccountError.unknownError("获取已购应用失败")
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw AccountError.unknownError("解析响应失败")
        }
        
        var trackIds: [Int] = []
        
        if let items = plist["purchaseHistory"] as? [[String: Any]] {
            for item in items {
                if let trackId = item["trackId"] as? Int {
                    trackIds.append(trackId)
                } else if let trackId = item["adamId"] as? Int {
                    trackIds.append(trackId)
                }
            }
        }
        
        guard !trackIds.isEmpty else {
            return []
        }
        
        // 批量查询应用详情
        let appMap = try await lookupApps(trackIds: trackIds)
        return trackIds.compactMap { appMap[$0] }
    }
    
    // ========================================================================
    // MARK: - 应用购买功能 (Purchase)
    // ========================================================================
    
    /// 密码令牌过期错误
    struct PasswordTokenExpiredError: Error {
        let message: String
    }
    
    func purchaseApp(trackId: Int) async throws -> Bool {
        guard account.isLoggedIn,
              let dsid = account.directoryServicesID,
              let passwordToken = account.passwordToken else {
            throw AccountError.unknownError("请先登录")
        }
        
        secureLog("[AppStoreAPI] 购买应用: trackId=\(trackId)")
        
        // 首先尝试使用 STDQ 参数
        do {
            return try await purchaseWithParams(trackId: trackId, dsid: dsid, passwordToken: passwordToken, pricingParameters: "STDQ")
        } catch let error as PasswordTokenExpiredError {
            // 密码令牌过期，向上传递让调用方处理
            throw error
        } catch let error as NSError {
            // 如果是 "item is temporarily unavailable" 错误，尝试 GAME 参数
            if error.localizedDescription.contains("temporarily unavailable") {
                secureLog("[AppStoreAPI] 尝试使用 GAME 参数重新购买...")
                return try await purchaseWithParams(trackId: trackId, dsid: dsid, passwordToken: passwordToken, pricingParameters: "GAME")
            }
            throw error
        }
    }
    
    /// 使用更新后的账户购买应用（用于令牌刷新后重试）
    func purchaseApp(trackId: Int, withAccount updatedAccount: AppleAccount) async throws -> Bool {
        guard updatedAccount.isLoggedIn,
              let dsid = updatedAccount.directoryServicesID,
              let passwordToken = updatedAccount.passwordToken else {
            throw AccountError.unknownError("请先登录")
        }
        
        secureLog("[AppStoreAPI] 使用刷新后的账户购买应用: trackId=\(trackId)")
        
        // 首先尝试使用 STDQ 参数
        do {
            return try await purchaseWithParams(trackId: trackId, dsid: dsid, passwordToken: passwordToken, pricingParameters: "STDQ", cookies: updatedAccount.cookies, storefrontID: updatedAccount.storefront.storefrontID)
        } catch let error as NSError {
            // 如果是 "item is temporarily unavailable" 错误，尝试 GAME 参数
            if error.localizedDescription.contains("temporarily unavailable") {
                secureLog("[AppStoreAPI] 尝试使用 GAME 参数重新购买...")
                return try await purchaseWithParams(trackId: trackId, dsid: dsid, passwordToken: passwordToken, pricingParameters: "GAME", cookies: updatedAccount.cookies, storefrontID: updatedAccount.storefront.storefrontID)
            }
            throw error
        }
    }
    
    /// 购买应用（使用指定参数）
    private func purchaseWithParams(trackId: Int, dsid: String, passwordToken: String, pricingParameters: String, cookies: [Cookie]? = nil, storefrontID: String? = nil) async throws -> Bool {
        // 购买 URL
        guard let url = URL(string: "https://buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/buyProduct") else {
            throw AccountError.unknownError("无法创建购买 URL")
        }
        
        // 购买参数
        let parameters: [String: Any] = [
            "appExtVrsId": "0",
            "hasAskedToFulfillPreorder": "true",
            "buyWithoutAuthorization": "true",
            "hasDoneAgeCheck": "true",
            "guid": AppStoreAPI.deviceGUID,
            "needDiv": "0",
            "origPage": "Software-\(trackId)",
            "origPageLocation": "Buy",
            "price": "0",
            "pricingParameters": pricingParameters,
            "productType": "C",
            "salableAdamId": trackId
        ]
        
        let bodyData = try PropertyListSerialization.data(
            fromPropertyList: parameters,
            format: .xml,
            options: 0
        )
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = bodyData
        
        // 设置请求头
        request.setValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(dsid, forHTTPHeaderField: "iCloud-DSID")
        request.setValue(dsid, forHTTPHeaderField: "X-Dsid")
        
        // 使用传入的 storefrontID 或默认值
        let effectiveStorefrontID = storefrontID ?? account.storefront.storefrontID
        request.setValue("\(effectiveStorefrontID)-1", forHTTPHeaderField: "X-Apple-Store-Front")
        request.setValue(passwordToken, forHTTPHeaderField: "X-Token")  // 关键：添加 X-Token 头
        
        // 添加 Cookie - 使用传入的 cookies 或默认值
        let effectiveCookies = cookies ?? account.cookies
        if let cookieString = effectiveCookies.buildCookieString(for: url) {
            request.setValue(cookieString, forHTTPHeaderField: "Cookie")
        }
        
        secureLog("[AppStoreAPI] 购买请求 URL: \(url)")
        secureLog("[AppStoreAPI] 购买参数: pricingParameters=\(pricingParameters), salableAdamId=\(trackId)")
        
        // 使用禁用重定向的 Session
        let session = createNoRedirectSession()
        defer { session.finishTasksAndInvalidate() }
        
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AccountError.unknownError("无效的响应")
        }
        
        secureLog("[AppStoreAPI] 购买响应状态码: \(httpResponse.statusCode)")
        
        #if DEBUG
        if let responseString = String(data: data, encoding: .utf8) {
            secureLog("[AppStoreAPI] 购买响应:\n\(SecureLogger.shared.maskResponse(responseString))")
        }
        #endif
        
        guard httpResponse.statusCode == 200 else {
            throw AccountError.unknownError("购买失败: HTTP \(httpResponse.statusCode)")
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw AccountError.unknownError("解析购买响应失败")
        }
        
        // 检查错误
        if let failureType = plist["failureType"] as? String {
            switch failureType {
            case "2059":
                throw AccountError.unknownError("item is temporarily unavailable")
            case "2034":
                // 密码令牌过期 - 抛出特定错误让调用方处理
                secureLog("[AppStoreAPI] 密码令牌已过期 (failureType: 2034)")
                throw PasswordTokenExpiredError(message: "密码令牌已过期，需要刷新")
            default:
                if let customerMessage = plist["customerMessage"] as? String {
                    if customerMessage == "Subscription Required" {
                        throw AccountError.unknownError("需要订阅")
                    }
                    throw AccountError.unknownError(customerMessage)
                }
                throw AccountError.unknownError("购买失败: \(failureType)")
            }
        }
        
        // 检查购买成功
        if let jingleDocType = plist["jingleDocType"] as? String,
           let status = plist["status"] as? Int {
            if jingleDocType == "purchaseSuccess" && status == 0 {
                secureLog("[AppStoreAPI] 购买成功!")
                return true
            } else {
                throw AccountError.unknownError("购买失败: jingleDocType=\(jingleDocType), status=\(status)")
            }
        }
        
        // 如果没有明确的成功标志，检查是否有下载信息（表示已经购买过）
        if let songList = plist["songList"] as? [[String: Any]], !songList.isEmpty {
            secureLog("[AppStoreAPI] 应用已购买过")
            return true
        }
        
        throw AccountError.unknownError("无效的购买响应")
    }
    
    // ========================================================================
    // MARK: - 下载链接获取 (Download)
    // ========================================================================
    
    /// 获取下载信息（最新版本）
    func getDownloadInfo(trackId: Int) async throws -> DownloadInfo {
        return try await getDownloadInfo(trackId: trackId, versionId: nil)
    }
    
    /// 获取下载信息（指定版本）
    /// - Parameters:
    ///   - trackId: 应用 Track ID
    ///   - versionId: 版本 ID（appExtVrsId），如果为 nil 则下载最新版本
    func getDownloadInfo(trackId: Int, versionId: String?) async throws -> DownloadInfo {
        guard account.isLoggedIn,
              let dsid = account.directoryServicesID else {
            throw AccountError.unknownError("请先登录")
        }
        
        secureLog("[AppStoreAPI] 获取下载信息: trackId=\(trackId), versionId=\(versionId ?? "最新")")
        
        // 构建下载请求
        guard var currentURL = URL(string: "https://p25-buy.itunes.apple.com/WebObjects/MZFinance.woa/wa/volumeStoreDownloadProduct") else {
            throw AccountError.unknownError("无法创建下载 URL")
        }
        
        // 下载参数
        let salableAdamId: Int64 = Int64(trackId)
        var parameters: [String: Any] = [
            "creditDisplay": "",
            "guid": AppStoreAPI.deviceGUID,
            "salableAdamId": salableAdamId
        ]
        
        // 如果指定了版本 ID，使用 externalVersionId 参数
        if let versionId = versionId, !versionId.isEmpty {
            // 尝试将版本 ID 转换为整数
            if let versionIdInt = Int64(versionId) {
                parameters["externalVersionId"] = versionIdInt
                secureLog("[AppStoreAPI] 添加 externalVersionId 参数(整数): \(versionIdInt)")
            } else {
                // 如果无法转换为整数，保留字符串格式
                parameters["externalVersionId"] = versionId
                secureLog("[AppStoreAPI] 添加 externalVersionId 参数(字符串): \(versionId)")
            }
        } else {
            secureLog("[AppStoreAPI] 不添加版本参数，下载最新版本")
        }
        
        let bodyData = try PropertyListSerialization.data(
            fromPropertyList: parameters,
            format: .xml,
            options: 0
        )
        
        // 调试：打印请求参数（仅 DEBUG 模式）
        #if DEBUG
        secureLog("[AppStoreAPI] ===== 下载请求详情 =====")
        secureLog("[AppStoreAPI] 请求 URL: volumeStoreDownloadProduct")
        secureLog("[AppStoreAPI] 请求参数:")
        for (key, value) in parameters {
            if key == "guid" {
                secureLog("[AppStoreAPI]   \(key): \(SecureLogger.shared.maskDeviceId("\(value)"))")
            } else {
                secureLog("[AppStoreAPI]   \(key): \(value)")
            }
        }
        secureLog("[AppStoreAPI] ============================")
        #endif
        
        // 使用禁用重定向的 Session
        let session = createNoRedirectSession()
        defer { session.finishTasksAndInvalidate() }
        
        var redirectAttempt = 0
        let maxRedirects = 3
        var finalData: Data?
        var finalResponse: HTTPURLResponse?
        
        while redirectAttempt <= maxRedirects {
            var request = URLRequest(url: currentURL)
            request.httpMethod = "POST"
            request.httpBody = bodyData
            request.addValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
            request.addValue(userAgent, forHTTPHeaderField: "User-Agent")
            request.addValue(dsid, forHTTPHeaderField: "iCloud-DSID")
            request.addValue(dsid, forHTTPHeaderField: "X-Dsid")
            
            // 添加 Cookie
            if let cookieString = account.cookies.buildCookieString(for: currentURL) {
                request.addValue(cookieString, forHTTPHeaderField: "Cookie")
            }
            
            let (data, response) = try await session.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw AccountError.unknownError("无效的响应")
            }
            
            // 处理重定向
            if httpResponse.statusCode == 302 {
                if let location = httpResponse.value(forHTTPHeaderField: "Location"),
                   let newURL = URL(string: location) {
                    currentURL = newURL
                    redirectAttempt += 1
                    secureLog("[AppStoreAPI] 下载请求重定向到: \(location)")
                    continue
                }
            }
            
            finalData = data
            finalResponse = httpResponse
            break
        }
        
        guard let data = finalData, let httpResponse = finalResponse else {
            throw AccountError.unknownError("未收到响应")
        }
        
        secureLog("[AppStoreAPI] 下载信息响应状态码: \(httpResponse.statusCode)")
        
        guard httpResponse.statusCode == 200 else {
            throw AccountError.unknownError("获取下载信息失败: HTTP \(httpResponse.statusCode)")
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw AccountError.unknownError("解析下载响应失败")
        }
        
        // 检查错误
        if let failureType = plist["failureType"] as? String {
            if let dialog = plist["dialog"] as? [String: Any],
               let message = dialog["explanation"] as? String {
                throw AccountError.unknownError(message)
            }
            throw AccountError.unknownError("下载失败: \(failureType)")
        }
        
        // 解析下载信息
        guard let songList = plist["songList"] as? [[String: Any]], !songList.isEmpty else {
            throw AccountError.unknownError("未找到下载信息")
        }
        
        let song = songList[0]
        
        guard let downloadURL = song["URL"] as? String else {
            throw AccountError.unknownError("未找到下载链接")
        }
        
        let downloadKey = song["downloadKey"] as? String
        let sinfs = song["sinfs"] as? [[String: Any]]
        let metadata = song["metadata"] as? [String: Any]
        
        // 打印实际获取的版本信息
        if let metadata = metadata {
            let bundleVersion = metadata["bundleShortVersionString"] as? String ?? "未知"
            let bundleVersionCode = metadata["bundleVersion"] as? String ?? "未知"
            secureLog("[AppStoreAPI] 获取到版本: \(bundleVersion) (Build \(bundleVersionCode))")
        }
        
        return DownloadInfo(
            url: downloadURL,
            downloadKey: downloadKey,
            sinfs: sinfs,
            metadata: metadata
        )
    }
    
    // ========================================================================
    // MARK: - 历史版本功能 (Version History)
    // ========================================================================
    
    /// 应用版本信息
    struct AppVersion: Identifiable, Hashable {
        let id: String           // appExtVrsId - 版本唯一标识
        let version: String      // 版本号，如 "37.3.0"
        let releaseDate: Date?   // 发布日期
        let releaseNotes: String? // 更新说明
        let fileSizeBytes: Int64? // 文件大小
        
        var formattedFileSize: String {
            guard let size = fileSizeBytes else { return "未知大小" }
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
        
        var formattedDate: String {
            guard let date = releaseDate else { return "未知日期" }
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            return formatter.localizedString(for: date, relativeTo: Date())
        }
        
        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
        
        static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
            lhs.id == rhs.id
        }
    }
    
    /// 获取应用的版本 ID 列表（快速，不获取详情）
    ///
    /// 使用 App Store 的 volumeStoreDownloadProduct API 获取版本列表
    ///
    /// - Parameters:
    ///   - trackId: 应用 Track ID
    ///   - bundleId: 应用 Bundle ID（可选，用于验证 trackId）
    /// - Returns: 版本 ID 列表（按版本 ID 降序，最新版本在前）
    func getVersionIds(trackId: Int, bundleId: String? = nil) async throws -> [String] {
        guard account.isLoggedIn,
              let dsid = account.directoryServicesID else {
            throw AccountError.unknownError("请先登录")
        }
        
        // 如果提供了 bundleId，先通过 bundleId 查询确认正确的 trackId
        var actualTrackId = trackId
        if let bundleId = bundleId, !bundleId.isEmpty {
            secureLog("[AppStoreAPI] 通过 bundleId 验证 trackId: \(bundleId)")
            if let app = try? await lookupApp(bundleId: bundleId) {
                actualTrackId = app.trackId
                secureLog("[AppStoreAPI] 验证后的 trackId: \(actualTrackId) (原始: \(trackId))")
            }
        }
        
        secureLog("[AppStoreAPI] 获取版本 ID 列表: trackId=\(actualTrackId)")
        
        // 使用 volumeStoreDownloadProduct API 获取版本 ID 列表
        let versionIds = try await fetchVersionIds(trackId: actualTrackId, dsid: dsid)
        
        secureLog("[AppStoreAPI] 找到 \(versionIds.count) 个版本 ID")
        return versionIds
    }
    
    /// 获取指定版本 ID 的详细信息（按需加载）
    ///
    /// - Parameters:
    ///   - trackId: 应用 Track ID
    ///   - versionIds: 要获取详情的版本 ID 列表
    /// - Returns: 版本详情列表
    func getVersionDetails(trackId: Int, versionIds: [String]) async throws -> [AppVersion] {
        guard account.isLoggedIn,
              let dsid = account.directoryServicesID else {
            throw AccountError.unknownError("请先登录")
        }
        
        guard !versionIds.isEmpty else {
            return []
        }
        
        secureLog("[AppStoreAPI] 获取 \(versionIds.count) 个版本详情: trackId=\(trackId)")
        
        var versions: [AppVersion] = []
        
        // 并发获取版本详情
        await withTaskGroup(of: AppVersion?.self) { group in
            for versionId in versionIds {
                group.addTask {
                    do {
                        return try await self.fetchVersionMetadata(trackId: trackId, versionId: versionId, dsid: dsid)
                    } catch {
                        secureLog("[AppStoreAPI] 获取版本 \(versionId) 详情失败: \(error.localizedDescription)")
                        // 返回只有 ID 的版本信息
                        return AppVersion(
                            id: versionId,
                            version: "版本 ID: \(versionId)",
                            releaseDate: nil,
                            releaseNotes: nil,
                            fileSizeBytes: nil
                        )
                    }
                }
            }
            
            for await version in group {
                if let version = version {
                    versions.append(version)
                }
            }
        }
        
        // 按版本 ID 降序排序（ID 越大越新）
        versions.sort { ($0.id as NSString).integerValue > ($1.id as NSString).integerValue }
        
        secureLog("[AppStoreAPI] 获取到 \(versions.count) 个版本详情")
        return versions
    }
    
    /// 获取应用的版本历史（兼容旧接口，获取全部版本详情）
    ///
    /// 注意：此方法会获取所有版本的详情，可能较慢
    /// 建议使用 getVersionIds + getVersionDetails 按需加载
    ///
    /// - Parameters:
    ///   - trackId: 应用 Track ID
    ///   - bundleId: 应用 Bundle ID（可选，用于验证 trackId）
    /// - Returns: 版本列表（按版本 ID 降序，最新版本在前）
    func getVersionHistory(trackId: Int, bundleId: String? = nil) async throws -> [AppVersion] {
        // 先获取版本 ID 列表
        let versionIds = try await getVersionIds(trackId: trackId, bundleId: bundleId)
        
        if versionIds.isEmpty {
            return []
        }
        
        // 获取所有版本详情
        return try await getVersionDetails(trackId: trackId, versionIds: versionIds)
    }
    
    /// 获取版本 ID 列表
    private func fetchVersionIds(trackId: Int, dsid: String) async throws -> [String] {
        secureLog("[AppStoreAPI] fetchVersionIds 开始: trackId=\(trackId), dsid=\(SecureLogger.shared.maskToken(dsid))")
        
        var components = URLComponents()
        components.scheme = "https"
        components.host = "p25-buy.itunes.apple.com"
        components.path = "/WebObjects/MZFinance.woa/wa/volumeStoreDownloadProduct"
        components.queryItems = [
            URLQueryItem(name: "guid", value: AppStoreAPI.deviceGUID)
        ]
        
        guard let url = components.url else {
            throw AccountError.unknownError("无法创建请求 URL")
        }
        
        // 请求参数
        let salableAdamId: Int64 = Int64(trackId)
        let parameters: [String: Any] = [
            "creditDisplay": "",
            "guid": AppStoreAPI.deviceGUID,
            "salableAdamId": salableAdamId
        ]
        
        let bodyData = try PropertyListSerialization.data(
            fromPropertyList: parameters,
            format: .xml,
            options: 0
        )
        
        // 调试：打印请求体（仅 DEBUG 模式）
        #if DEBUG
        if let bodyString = String(data: bodyData, encoding: .utf8) {
            secureLog("[AppStoreAPI] 请求体:\n\(SecureLogger.shared.maskResponse(bodyString))")
        }
        #endif
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = bodyData
        request.addValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
        request.addValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.addValue(dsid, forHTTPHeaderField: "iCloud-DSID")
        request.addValue(dsid, forHTTPHeaderField: "X-Dsid")
        
        // 添加 Cookie
        if let cookieString = account.cookies.buildCookieString(for: url) {
            request.addValue(cookieString, forHTTPHeaderField: "Cookie")
        }
        
        // 使用禁用重定向的 Session
        let session = createNoRedirectSession()
        defer { session.finishTasksAndInvalidate() }
        
        var currentURL = url
        var redirectCount = 0
        let maxRedirects = 3
        
        while redirectCount <= maxRedirects {
            // 每次重定向都创建新的请求（保留相同的 body）
            var currentRequest = URLRequest(url: currentURL)
            currentRequest.httpMethod = "POST"
            currentRequest.httpBody = bodyData
            currentRequest.addValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
            currentRequest.addValue(userAgent, forHTTPHeaderField: "User-Agent")
            currentRequest.addValue(dsid, forHTTPHeaderField: "iCloud-DSID")
            currentRequest.addValue(dsid, forHTTPHeaderField: "X-Dsid")
            if let cookieString = account.cookies.buildCookieString(for: currentURL) {
                currentRequest.addValue(cookieString, forHTTPHeaderField: "Cookie")
            }
            
            secureLog("[AppStoreAPI] 发送请求到: \(currentURL)")
            let (data, response) = try await session.data(for: currentRequest)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw AccountError.unknownError("无效的响应")
            }
            
            // 处理重定向
            if httpResponse.statusCode == 302 {
                guard let location = httpResponse.value(forHTTPHeaderField: "Location"),
                      let redirectURL = URL(string: location) else {
                    throw AccountError.unknownError("无法获取重定向位置")
                }
                secureLog("[AppStoreAPI] 重定向到: \(location)")
                currentURL = redirectURL
                redirectCount += 1
                continue
            }
            
            secureLog("[AppStoreAPI] 响应状态码: \(httpResponse.statusCode)")
            
            guard httpResponse.statusCode == 200 else {
                throw AccountError.unknownError("获取版本列表失败: HTTP \(httpResponse.statusCode)")
            }
            
            guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                throw AccountError.unknownError("解析响应失败")
            }
            
            // 检查错误
            if let failureType = plist["failureType"] as? String, !failureType.isEmpty {
                if failureType == "2034" {
                    throw AccountError.unknownError("密码令牌已过期，请重新登录")
                } else if failureType == "9610" {
                    throw AccountError.unknownError("需要购买此应用")
                } else if let customerMessage = plist["customerMessage"] as? String, !customerMessage.isEmpty {
                    throw AccountError.unknownError(customerMessage)
                } else {
                    // 未知错误类型，记录并抛出
                    secureLog("[AppStoreAPI] 未知错误类型: failureType=\(failureType)")
                    throw AccountError.unknownError("获取版本列表失败 (错误代码: \(failureType))")
                }
            }
            
            // 调试：打印响应内容（仅 DEBUG 模式）
            #if DEBUG
            if let responseString = String(data: data, encoding: .utf8) {
                secureLog("[AppStoreAPI] 响应内容前 500 字符:\n\(String(responseString.prefix(500)))")
            }
            #endif
            
            // 从 songList[0].metadata.softwareVersionExternalIdentifiers 获取版本列表
            guard let songList = plist["songList"] as? [[String: Any]], !songList.isEmpty else {
                // 如果没有 songList，可能是应用未购买
                secureLog("[AppStoreAPI] 响应中没有 songList，可能未购买此应用")
                #if DEBUG
                secureLog("[AppStoreAPI] 完整响应键: \(plist.keys)")
                #endif
                return []
            }
            
            let song = songList[0]
            
            // 打印 metadata 中的关键信息
            if let metadata = song["metadata"] as? [String: Any] {
                let bundleId = metadata["bundleId"] as? String ?? "未知"
                let softwareName = metadata["itemName"] as? String ?? "未知"
                let bundleVersion = metadata["bundleShortVersionString"] as? String ?? "未知"
                secureLog("[AppStoreAPI] 响应应用信息: bundleId=\(bundleId), name=\(softwareName), version=\(bundleVersion)")
            }
            
            guard let metadata = song["metadata"] as? [String: Any],
                  let identifiers = metadata["softwareVersionExternalIdentifiers"] as? [Any] else {
                secureLog("[AppStoreAPI] 响应中没有版本标识符")
                return []
            }
            
            // 转换为字符串数组
            // 注意：API 返回的版本 ID 是升序的（从小到大），需要反转为降序（最新在前）
            let versionIds = identifiers.map { "\($0)" }.reversed().map { $0 }
            secureLog("[AppStoreAPI] 找到 \(versionIds.count) 个版本 ID（已反转为降序）")
            return versionIds
        }
        
        throw AccountError.unknownError("重定向次数过多")
    }
    
    /// 获取指定版本的元数据
    private func fetchVersionMetadata(trackId: Int, versionId: String, dsid: String) async throws -> AppVersion {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "p25-buy.itunes.apple.com"
        components.path = "/WebObjects/MZFinance.woa/wa/volumeStoreDownloadProduct"
        components.queryItems = [
            URLQueryItem(name: "guid", value: AppStoreAPI.deviceGUID)
        ]
        
        guard let url = components.url else {
            throw AccountError.unknownError("无法创建请求 URL")
        }
        
        // 请求参数 - 包含 externalVersionId
        // 注意：salableAdamId 和 externalVersionId 都应该是 Int64 整数类型
        let salableAdamId: Int64 = Int64(trackId)
        var parameters: [String: Any] = [
            "creditDisplay": "",
            "guid": AppStoreAPI.deviceGUID,
            "salableAdamId": salableAdamId
        ]
        
        // externalVersionId 应该是整数类型
        if let versionIdInt = Int64(versionId) {
            parameters["externalVersionId"] = versionIdInt
        } else {
            parameters["externalVersionId"] = versionId
        }
        
        let bodyData = try PropertyListSerialization.data(
            fromPropertyList: parameters,
            format: .xml,
            options: 0
        )
        
        // 使用禁用重定向的 Session
        let session = createNoRedirectSession()
        defer { session.finishTasksAndInvalidate() }
        
        var currentURL = url
        var redirectCount = 0
        let maxRedirects = 3
        
        while redirectCount <= maxRedirects {
            var currentRequest = URLRequest(url: currentURL)
            currentRequest.httpMethod = "POST"
            currentRequest.httpBody = bodyData
            currentRequest.addValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
            currentRequest.addValue(userAgent, forHTTPHeaderField: "User-Agent")
            currentRequest.addValue(dsid, forHTTPHeaderField: "iCloud-DSID")
            currentRequest.addValue(dsid, forHTTPHeaderField: "X-Dsid")
            if let cookieString = account.cookies.buildCookieString(for: currentURL) {
                currentRequest.addValue(cookieString, forHTTPHeaderField: "Cookie")
            }
            
            let (data, response) = try await session.data(for: currentRequest)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw AccountError.unknownError("无效的响应")
            }
            
            // 处理重定向
            if httpResponse.statusCode == 302 {
                guard let location = httpResponse.value(forHTTPHeaderField: "Location"),
                      let redirectURL = URL(string: location) else {
                    throw AccountError.unknownError("无法获取重定向位置")
                }
                currentURL = redirectURL
                redirectCount += 1
                continue
            }
            
            guard httpResponse.statusCode == 200 else {
                throw AccountError.unknownError("获取版本详情失败: HTTP \(httpResponse.statusCode)")
            }
            
            guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                throw AccountError.unknownError("解析响应失败")
            }
            
            guard let songList = plist["songList"] as? [[String: Any]], !songList.isEmpty else {
                throw AccountError.unknownError("响应中没有版本信息")
            }
            
            let song = songList[0]
            guard let metadata = song["metadata"] as? [String: Any] else {
                throw AccountError.unknownError("缺少元数据")
            }
            
            guard let bundleShortVersionString = metadata["bundleShortVersionString"] as? String else {
                throw AccountError.unknownError("缺少版本号")
            }
            
            // 注意：App Store API 的 releaseDate 是应用首次发布日期，不是版本发布日期
            // API 不提供每个版本的单独发布时间，所以我们不设置日期
            // 避免显示错误的日期信息给用户
            let releaseDate: Date? = nil
            
            // 获取文件大小
            let fileSizeBytes: Int64? = (metadata["softwareVersionBundleSize"] as? Int).map { Int64($0) }
            
            return AppVersion(
                id: versionId,
                version: bundleShortVersionString,
                releaseDate: releaseDate,
                releaseNotes: metadata["releaseNotes"] as? String,
                fileSizeBytes: fileSizeBytes
            )
        }
        
        throw AccountError.unknownError("重定向次数过多")
    }
    
    /// 获取指定版本的下载信息
    func acquireApp(trackId: Int, versionId: String?) async throws -> DownloadInfo {
        guard account.isLoggedIn else {
            throw AccountError.unknownError("请先登录账号")
        }
        
        secureLog("[AppStoreAPI] 获取应用: trackId=\(trackId), versionId=\(versionId ?? "最新")")
        
        // 尝试直接获取下载信息
        do {
            let downloadInfo = try await getDownloadInfo(trackId: trackId, versionId: versionId)
            secureLog("[AppStoreAPI] 直接获取下载链接成功")
            return downloadInfo
        } catch {
            secureLog("[AppStoreAPI] 尝试获取下载信息失败: \(error.localizedDescription)")
        }
        
        // 尝试购买
        secureLog("[AppStoreAPI] 尝试购买应用...")
        do {
            _ = try await purchaseApp(trackId: trackId)
        } catch {
            secureLog("[AppStoreAPI] 购买请求返回: \(error.localizedDescription)")
        }
        
        // 再次尝试获取
        return try await getDownloadInfo(trackId: trackId, versionId: versionId)
    }
    
    // ========================================================================
    // MARK: - 获取应用功能 (Acquire) - 完整的购买+下载流程
    // ========================================================================
    
    /// 获取结果
    enum AcquireResult {
        case alreadyPurchased(DownloadInfo)
        case purchased(DownloadInfo)
        case needsPurchase
        case failed(String)
    }
    
    /// 获取应用（检查购买状态 -> 购买 -> 获取下载链接）
    ///
    /// 获取逻辑：
    /// 1. 首先尝试直接获取下载信息（如果已购买会成功）
    /// 2. 如果失败，说明未购买，则先购买
    /// 3. 购买后再次获取下载信息
    ///
    /// - Parameter trackId: 应用的 Track ID
    /// - Returns: 下载信息
    func acquireApp(trackId: Int) async throws -> DownloadInfo {
        guard account.isLoggedIn else {
            throw AccountError.unknownError("请先登录账号")
        }
        
        secureLog("[AppStoreAPI] 获取应用: trackId=\(trackId)")
        
        // 第一步：尝试直接获取下载信息（已购买的情况）
        do {
            let downloadInfo = try await getDownloadInfo(trackId: trackId)
            secureLog("[AppStoreAPI] 应用已购买，直接获取下载链接成功")
            return downloadInfo
        } catch {
            secureLog("[AppStoreAPI] 尝试获取下载信息失败: \(error.localizedDescription)")
            // 继续尝试购买
        }
        
        // 第二步：尝试购买应用
        secureLog("[AppStoreAPI] 尝试购买应用...")
        do {
            let purchased = try await purchaseApp(trackId: trackId)
            if purchased {
                secureLog("[AppStoreAPI] 购买成功（或已购买）")
            }
        } catch {
            // 购买失败可能是已经购买过，继续尝试获取下载信息
            secureLog("[AppStoreAPI] 购买请求返回: \(error.localizedDescription)")
        }
        
        // 第三步：再次尝试获取下载信息
        secureLog("[AppStoreAPI] 再次尝试获取下载信息...")
        let downloadInfo = try await getDownloadInfo(trackId: trackId)
        secureLog("[AppStoreAPI] 获取下载链接成功")
        return downloadInfo
    }
    
    // ========================================================================
    // MARK: - 辅助方法
    // ========================================================================
    
    /// 从 API 响应中解析日期
    /// 支持多种格式：
    /// - ISO8601 字符串 (如 "2024-01-15T10:00:00Z")
    /// - Unix 时间戳毫秒 (如 1705312800000)
    /// - Unix 时间戳秒 (如 1705312800)
    /// - 普通日期字符串 (如 "2024-01-15")
    private func parseDateFromAPI(_ value: Any) -> Date? {
        // 1. 如果是 Date 类型，直接返回
        if let date = value as? Date {
            return date
        }
        
        // 2. 如果是数字，当作 Unix 时间戳处理
        if let timestamp = value as? Double {
            // 判断是毫秒还是秒（毫秒的值会非常大）
            if timestamp > 1_000_000_000_000 {
                // 毫秒
                return Date(timeIntervalSince1970: timestamp / 1000)
            } else {
                // 秒
                return Date(timeIntervalSince1970: timestamp)
            }
        }
        
        if let timestamp = value as? Int {
            if timestamp > 1_000_000_000_000 {
                return Date(timeIntervalSince1970: Double(timestamp) / 1000)
            } else {
                return Date(timeIntervalSince1970: Double(timestamp))
            }
        }
        
        if let timestamp = value as? Int64 {
            if timestamp > 1_000_000_000_000 {
                return Date(timeIntervalSince1970: Double(timestamp) / 1000)
            } else {
                return Date(timeIntervalSince1970: Double(timestamp))
            }
        }
        
        // 3. 如果是字符串，尝试多种格式
        if let dateString = value as? String {
            // 尝试 ISO8601 格式
            let iso8601Formatter = ISO8601DateFormatter()
            iso8601Formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = iso8601Formatter.date(from: dateString) {
                return date
            }
            
            // 尝试不带小数秒的 ISO8601
            iso8601Formatter.formatOptions = [.withInternetDateTime]
            if let date = iso8601Formatter.date(from: dateString) {
                return date
            }
            
            // 尝试简单日期格式 "yyyy-MM-dd"
            let simpleDateFormatter = DateFormatter()
            simpleDateFormatter.dateFormat = "yyyy-MM-dd"
            simpleDateFormatter.locale = Locale(identifier: "en_US_POSIX")
            if let date = simpleDateFormatter.date(from: dateString) {
                return date
            }
            
            // 尝试其他常见格式
            simpleDateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
            if let date = simpleDateFormatter.date(from: dateString) {
                return date
            }
            
            // 尝试将字符串解析为数字时间戳
            if let timestampDouble = Double(dateString) {
                if timestampDouble > 1_000_000_000_000 {
                    return Date(timeIntervalSince1970: timestampDouble / 1000)
                } else {
                    return Date(timeIntervalSince1970: timestampDouble)
                }
            }
        }
        
        return nil
    }
    
    /// 构建 Storefront 请求头
    private func buildStorefrontHeader() -> String {
        return "\(account.storefront.storefrontID),29"
    }
    
    /// 购买应用（接受 AppInfo 参数）
    func purchaseApp(_ app: AppInfo) async throws {
        _ = try await purchaseApp(trackId: app.trackId)
    }
    
    /// 获取应用（接受 AppInfo 参数）
    func acquireApp(_ app: AppInfo) async throws -> DownloadInfo {
        return try await acquireApp(trackId: app.trackId)
    }
    
    // ========================================================================
    // MARK: - 静态方法
    // ========================================================================
    
    /// 重置指定账号的 GUID 缓存
    /// 当删除账号时调用，确保下次登录使用新的 GUID
    static func resetGUID(for email: String) {
        // 目前 GUID 是全局共享的（使用 MAC 地址），不需要按账号重置
        // 保留此方法是为了 API 兼容性
        secureLog("[AppStoreAPI] resetGUID called for \(SecureLogger.shared.maskEmail(email))")
    }
    
    // ========================================================================
    // MARK: - 短信验证码功能 (SMS Code)
    // ========================================================================
    
    /// 获取受信任的电话号码列表
    /// - Parameters:
    ///   - email: Apple ID 邮箱
    ///   - password: 密码
    /// - Returns: 可用于接收验证码的电话号码列表
    func getTrustedPhoneNumbers(email: String, password: String) async throws -> [TrustedPhoneNumber] {
        secureLog("[AppStoreAPI] 获取受信任的电话号码列表")
        
        // 首先进行初始认证以获取会话
        let requestEndpoint = try createAuthEndpoint()
        var cookies = account.cookies
        
        let request = try makeAuthRequest(
            endpoint: requestEndpoint,
            email: email,
            password: password,
            code: "",
            cookies: cookies
        )
        
        let session = createNoRedirectSession()
        defer { session.finishTasksAndInvalidate() }
        
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AccountError.networkError(URLError(.badServerResponse))
        }
        
        // 合并 Cookie
        if let url = response.url {
            cookies.mergeCookies(from: httpResponse, url: url)
        }
        
        // 处理重定向 - 获取会话 Cookie
        if httpResponse.statusCode == 302,
           let location = httpResponse.value(forHTTPHeaderField: "Location"),
           let redirectURL = URL(string: location) {
            
            var redirectRequest = URLRequest(url: redirectURL)
            redirectRequest.httpMethod = "POST"
            redirectRequest.httpBody = request.httpBody
            redirectRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            redirectRequest.setValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
            if let cookieString = cookies.buildCookieString(for: redirectURL) {
                redirectRequest.setValue(cookieString, forHTTPHeaderField: "Cookie")
            }
            
            let (redirectData, redirectResponse) = try await session.data(for: redirectRequest)
            
            if let redirectHttpResponse = redirectResponse as? HTTPURLResponse,
               let url = redirectResponse.url {
                cookies.mergeCookies(from: redirectHttpResponse, url: url)
            }
            
            // 解析响应获取电话号码
            return try await parsePhoneNumbers(from: redirectData, cookies: cookies)
        }
        
        // 直接解析响应
        return try await parsePhoneNumbers(from: data, cookies: cookies)
    }
    
    /// 解析电话号码列表
    private func parsePhoneNumbers(from data: Data, cookies: [Cookie]) async throws -> [TrustedPhoneNumber] {
        // 尝试调用 Apple ID 认证服务获取电话号码
        // 这需要通过 Apple 的 auth 端点
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            secureLog("[AppStoreAPI] 无法解析认证响应")
            return []
        }
        
        // 检查是否需要双重认证
        let failureType = (plist["failureType"] as? String) ?? ""
        let customerMessage = plist["customerMessage"] as? String
        
        if failureType.isEmpty && customerMessage == "MZFinance.BadLogin.Configurator_message" {
            // 需要双重认证，尝试获取电话号码
            return try await fetchPhoneNumbersFromAppleAuth(cookies: cookies)
        }
        
        // 如果认证成功，返回空列表（不需要短信验证）
        if let _ = plist["accountInfo"] as? [String: Any] {
            secureLog("[AppStoreAPI] 账号已登录，不需要短信验证")
            return []
        }
        
        return []
    }
    
    /// 从 Apple 认证服务获取电话号码
    private func fetchPhoneNumbersFromAppleAuth(cookies: [Cookie]) async throws -> [TrustedPhoneNumber] {
        // Apple 的认证流程使用 idmsa.apple.com
        // 这里我们模拟获取电话号码列表
        // 注意：实际的 Apple API 可能需要特定的会话状态
        
        guard let url = URL(string: "https://idmsa.apple.com/appleauth/auth") else {
            return []
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue("true", forHTTPHeaderField: "X-Apple-Widget-Key")
        
        if let cookieString = cookies.buildCookieString(for: url) {
            request.setValue(cookieString, forHTTPHeaderField: "Cookie")
        }
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            
            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200 else {
                secureLog("[AppStoreAPI] 获取电话号码失败: HTTP 状态码异常")
                // 返回默认的电话号码（让用户可以尝试发送短信）
                return [TrustedPhoneNumber(
                    id: 1,
                    numberWithDialCode: "",
                    pushMode: "sms",
                    obfuscatedNumber: "•••• •••• ••••"
                )]
            }
            
            // 尝试解析 JSON 响应
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let trustedPhoneNumbers = json["trustedPhoneNumbers"] as? [[String: Any]] {
                
                return trustedPhoneNumbers.compactMap { phoneDict -> TrustedPhoneNumber? in
                    guard let id = phoneDict["id"] as? Int else { return nil }
                    
                    let numberWithDialCode = phoneDict["numberWithDialCode"] as? String ?? ""
                    let pushMode = phoneDict["pushMode"] as? String ?? "sms"
                    let obfuscatedNumber = phoneDict["obfuscatedNumber"] as? String ?? phoneDict["lastTwoDigits"] as? String ?? ""
                    
                    return TrustedPhoneNumber(
                        id: id,
                        numberWithDialCode: numberWithDialCode,
                        pushMode: pushMode,
                        obfuscatedNumber: obfuscatedNumber
                    )
                }
            }
            
            // 如果无法解析，返回默认选项
            return [TrustedPhoneNumber(
                id: 1,
                numberWithDialCode: "",
                pushMode: "sms",
                obfuscatedNumber: "受信任的电话号码"
            )]
            
        } catch {
            secureLog("[AppStoreAPI] 获取电话号码异常: \(error.localizedDescription)")
            // 返回默认选项，让用户可以尝试
            return [TrustedPhoneNumber(
                id: 1,
                numberWithDialCode: "",
                pushMode: "sms",
                obfuscatedNumber: "受信任的电话号码"
            )]
        }
    }
    
    /// 发送短信验证码
    ///
    /// 注意：Apple 的双重认证系统会自动向受信任设备发送验证码。
    /// 短信验证码是作为备用选项，当用户无法访问受信任设备时使用。
    ///
    /// 由于 Apple 的 idmsa.apple.com API 有严格的访问限制，
    /// 此方法通过重新触发 App Store 认证来请求发送验证码。
    ///
    /// - Parameters:
    ///   - email: Apple ID 邮箱
    ///   - password: 密码
    ///   - phoneId: 电话号码 ID（目前未使用，保留参数）
    func sendSMSCode(email: String, password: String, phoneId: Int) async throws {
        secureLog("[AppStoreAPI] 请求发送验证码到电话 ID: \(phoneId)")
        
        // Apple 的双重认证验证码会自动发送到受信任设备
        // 当我们重新发起认证请求时，Apple 会再次发送验证码
        // 这是最可靠的方式，因为它使用与登录相同的 API
        
        let requestEndpoint = try createAuthEndpoint()
        
        // 创建认证请求（不带验证码）
        let request = try makeAuthRequest(
            endpoint: requestEndpoint,
            email: email,
            password: password,
            code: "",
            cookies: []
        )
        
        let session = createNoRedirectSession()
        defer { session.finishTasksAndInvalidate() }
        
        secureLog("[AppStoreAPI] 重新发起认证请求以触发验证码...")
        
        var currentURL = requestEndpoint
        var redirectCount = 0
        let maxRedirects = 3
        
        // 处理可能的重定向
        while redirectCount <= maxRedirects {
            var currentRequest = URLRequest(url: currentURL)
            currentRequest.httpMethod = "POST"
            currentRequest.httpBody = request.httpBody
            currentRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            currentRequest.setValue("application/x-apple-plist", forHTTPHeaderField: "Content-Type")
            
            let (data, response) = try await session.data(for: currentRequest)
            
            guard let httpResponse = response as? HTTPURLResponse else {
                throw AccountError.networkError(URLError(.badServerResponse))
            }
            
            secureLog("[AppStoreAPI] 认证响应状态码: \(httpResponse.statusCode)")
            
            // 处理重定向
            if httpResponse.statusCode == 302 {
                if let location = httpResponse.value(forHTTPHeaderField: "Location"),
                   let newURL = URL(string: location) {
                    currentURL = newURL
                    redirectCount += 1
                    secureLog("[AppStoreAPI] 重定向到: \(location)")
                    continue
                }
            }
            
            // 检查响应
            if !data.isEmpty {
                if let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                    let failureType = plist["failureType"] as? String
                    let customerMessage = plist["customerMessage"] as? String
                    
                    // 如果返回需要验证码的响应，说明验证码已发送
                    if let ft = failureType, ft.isEmpty,
                       customerMessage == "MZFinance.BadLogin.Configurator_message" {
                        secureLog("[AppStoreAPI] 验证码已发送到您的受信任设备")
                        return
                    }
                    
                    // 如果有其他错误
                    if let ft = failureType, !ft.isEmpty {
                        let errorMsg = (plist["dialog"] as? [String: Any])?["explanation"] as? String ?? customerMessage ?? "认证失败"
                        throw AccountError.unknownError(errorMsg)
                    }
                }
            }
            
            // 如果没有明确的错误，假设验证码已发送
            secureLog("[AppStoreAPI] 认证请求已发送，请检查您的受信任设备获取验证码")
            return
        }
        
        throw AccountError.unknownError("请求超时，请稍后重试")
    }
    
    /// 在多个地区搜索应用
    /// - Parameters:
    ///   - query: 搜索关键词
    ///   - regions: 要搜索的地区列表
    ///   - dummyAccount: 用于创建 API 实例的临时账号
    /// - Returns: 每个地区的搜索结果
    static func searchInMultipleRegions(
        query: String,
        regions: [Storefront],
        dummyAccount: AppleAccount
    ) async throws -> [Storefront: [AppInfo]] {
        var results: [Storefront: [AppInfo]] = [:]
        
        // 并行搜索所有地区
        await withTaskGroup(of: (Storefront, [AppInfo]).self) { group in
            for region in regions {
                group.addTask {
                    var account = dummyAccount
                    account.storefront = region
                    let api = AppStoreAPI(account: account)
                    let apps = (try? await api.searchApps(query: query)) ?? []
                    return (region, apps)
                }
            }
            
            for await (region, apps) in group {
                results[region] = apps
            }
        }
        
        return results
    }
}

// ============================================================================
// MARK: - AppStoreAPI 嵌套类型
// ============================================================================

extension AppStoreAPI {
    
    /// 下载信息结构
    struct DownloadInfo {
        let downloadURL: URL
        let sinfs: [SinfData]
        let metadata: [String: Any]?
        
        /// 从 metadata 中提取的实际版本号
        var actualVersion: String? {
            metadata?["bundleShortVersionString"] as? String
        }
        
        /// 从 metadata 中提取的 Bundle Version
        var bundleVersion: String? {
            metadata?["bundleVersion"] as? String
        }
        
        init(url: String, downloadKey: String?, sinfs: [[String: Any]]?, metadata: [String: Any]?) {
            self.downloadURL = URL(string: url)!
            self.metadata = metadata
            
            // 解析 sinf 数据
            var parsedSinfs: [SinfData] = []
            if let sinfArray = sinfs {
                for sinf in sinfArray {
                    // ID 可能是 Int 或 Int64
                    let id: Int
                    if let idInt = sinf["id"] as? Int {
                        id = idInt
                    } else if let idInt64 = sinf["id"] as? Int64 {
                        id = Int(idInt64)
                    } else {
                        continue
                    }
                    
                    // sinf 数据是 Data 类型（plist 中的 <data> 标签）
                    if let sinfData = sinf["sinf"] as? Data {
                        parsedSinfs.append(SinfData(id: id, sinf: sinfData))
                        secureLog("[DownloadInfo] 解析到 Sinf 数据: id=\(id), size=\(sinfData.count) bytes")
                    } else if let sinfDataBase64 = sinf["sinf"] as? String,
                              let sinfData = Data(base64Encoded: sinfDataBase64) {
                        // 兼容 Base64 编码的情况
                        parsedSinfs.append(SinfData(id: id, sinf: sinfData))
                        secureLog("[DownloadInfo] 解析到 Sinf 数据 (Base64): id=\(id), size=\(sinfData.count) bytes")
                    } else {
                        secureLog("[DownloadInfo] 无法解析 Sinf 数据: id=\(id)")
                    }
                }
            }
            
            #if DEBUG
            if parsedSinfs.isEmpty {
                secureLog("[DownloadInfo] 警告：没有解析到 Sinf 数据！")
            } else {
                secureLog("[DownloadInfo] 共解析到 \(parsedSinfs.count) 个 Sinf 数据")
            }
            #endif
            
            self.sinfs = parsedSinfs
        }
    }
    
    /// Sinf 数据结构（DRM 信息）
    struct SinfData {
        let id: Int
        let sinf: Data
    }
}

// ============================================================================
// MARK: - 受信任的电话号码模型
// ============================================================================

/// 受信任的电话号码（用于短信验证码）
struct TrustedPhoneNumber: Identifiable, Hashable {
    let id: Int
    let numberWithDialCode: String
    let pushMode: String
    let obfuscatedNumber: String
    
    var displayNumber: String {
        // 显示格式化的号码，如 "+86 ••• •••• 1234"
        return obfuscatedNumber.isEmpty ? numberWithDialCode : obfuscatedNumber
    }
}

// ============================================================================
// MARK: - 登录结果枚举
// ============================================================================

enum LoginResult {
    case success(AppleAccount)
    case requiresTwoFactor
    case failure(Error)
}

// ============================================================================
// MARK: - 禁用重定向的 URLSession Delegate
// ============================================================================

class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // 返回 nil 阻止自动重定向
        completionHandler(nil)
    }
}

// ============================================================================
// MARK: - 搜索结果解析（内部使用）
// ============================================================================

private struct ITunesSearchResult: Codable {
    let resultCount: Int
    let results: [ITunesAppItem]
}

private struct ITunesAppItem: Codable {
    let trackId: Int
    let bundleId: String
    let trackName: String
    let version: String?
    let sellerName: String?
    let artistName: String?
    let artworkUrl512: String?
    let artworkUrl100: String?
    let description: String?
    let releaseNotes: String?
    let releaseDate: String?  // 应用首次发布日期
    let currentVersionReleaseDate: String?  // 当前版本发布日期 - 这是正确的版本日期
    let price: Double?
    let formattedPrice: String?
    let currency: String?
    let fileSizeBytes: String?
    let minimumOsVersion: String?
    let supportedDevices: [String]?
    let screenshotUrls: [String]?
    let genres: [String]?
    let averageUserRating: Double?
    let userRatingCount: Int?
    let contentAdvisoryRating: String?
    
    func toAppInfo() -> AppInfo {
        var iconURL: URL? = nil
        if let urlString = artworkUrl512 ?? artworkUrl100 {
            iconURL = URL(string: urlString)
        }
        
        // 将截图 URL 字符串转换为 URL 对象
        let screenshotURLs: [URL] = (screenshotUrls ?? []).compactMap { URL(string: $0) }
        
        // 解析日期字符串 - 优先使用 currentVersionReleaseDate（当前版本发布日期）
        // 而不是 releaseDate（应用首发日期）
        var releaseDateParsed: Date? = nil
        if let dateStr = currentVersionReleaseDate ?? releaseDate {
            let formatter = ISO8601DateFormatter()
            releaseDateParsed = formatter.date(from: dateStr)
        }
        
        return AppInfo(
            trackId: trackId,
            bundleId: bundleId,
            name: trackName,
            version: version ?? "",
            seller: sellerName ?? artistName ?? "未知开发商",
            iconURL: iconURL,
            description: description,
            releaseNotes: releaseNotes,
            releaseDate: releaseDateParsed,
            price: price ?? 0,
            formattedPrice: formattedPrice ?? (price == 0 ? "免费" : ""),
            currency: currency ?? "CNY",
            fileSizeBytes: fileSizeBytes.flatMap { Int64($0) },
            minimumOsVersion: minimumOsVersion,
            supportedDevices: supportedDevices ?? [],
            screenshots: screenshotURLs,
            genres: genres ?? [],
            rating: averageUserRating,
            ratingCount: userRatingCount,
            contentRating: contentAdvisoryRating
        )
    }
}

// ============================================================================
// MARK: - 账户错误类型
// ============================================================================

enum AccountError: Error, LocalizedError {
    case invalidCredentials
    case twoFactorRequired
    case twoFactorFailed
    case accountLocked(String)
    case networkError(Error)
    case unknownError(String)
    
    var errorDescription: String? {
        switch self {
        case .invalidCredentials:
            return "账号或密码错误"
        case .twoFactorRequired:
            return "需要双重认证"
        case .twoFactorFailed:
            return "验证码错误或已过期"
        case .accountLocked(let message):
            return message
        case .networkError(let error):
            return "网络错误: \(error.localizedDescription)"
        case .unknownError(let message):
            return message
        }
    }
}