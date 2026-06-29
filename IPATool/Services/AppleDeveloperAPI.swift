//
//  AppleDeveloperAPI.swift
//  IPATool
//
//  Apple Developer Portal API 服务 - 第一部分
//  ==========================================
//  处理与 Apple Developer Portal 的通信
//  用于获取免费开发者证书、注册设备、创建 App ID 等
//

import Foundation

// ============================================================================
// MARK: - Apple Developer Portal API
// ============================================================================

/// Apple Developer Portal API 服务
///
/// 提供与 Apple Developer Portal 交互的功能：
/// - 认证（使用 Apple ID）
/// - 获取团队信息
/// - 注册设备
/// - 创建 App ID
/// - 请求证书
/// - 生成描述文件
class AppleDeveloperAPI {
    
    // ========================================================================
    // MARK: - 常量定义
    // ========================================================================
    
    /// Developer Portal 服务端点
    private struct Endpoints {
        static let base = "https://developerservices2.apple.com/services"
        static let qh65b = "/QH65B2"  // 主要服务路径
        
        // 团队相关
        static let listTeams = "\(base)\(qh65b)/listTeams.action"
        
        // 设备相关
        static let listDevices = "\(base)\(qh65b)/ios/listDevices.action"
        static let addDevice = "\(base)\(qh65b)/ios/addDevice.action"
        
        // App ID 相关
        static let listAppIds = "\(base)\(qh65b)/ios/listAppIds.action"
        static let addAppId = "\(base)\(qh65b)/ios/addAppId.action"
        
        // 证书相关
        static let listCertificates = "\(base)\(qh65b)/ios/listAllDevelopmentCerts.action"
        static let submitCertificateRequest = "\(base)\(qh65b)/ios/submitDevelopmentCSR.action"
        static let revokeCertificate = "\(base)\(qh65b)/ios/revokeDevelopmentCert.action"
        
        // 描述文件相关
        static let listProvisioningProfiles = "\(base)\(qh65b)/ios/listProvisioningProfiles.action"
        static let downloadProvisioningProfile = "\(base)\(qh65b)/ios/downloadTeamProvisioningProfile.action"
    }
    
    // ========================================================================
    // MARK: - 属性
    // ========================================================================
    
    /// 关联的 Apple 账号
    private let account: AppleAccount
    
    /// User-Agent 字符串
    private let userAgent = "Xcode/16.2 (16C5032a)"
    
    /// 设备 GUID
    private let deviceGUID: String
    
    /// 当前选择的团队 ID
    private var currentTeamId: String?
    
    /// 会话 cookies
    private var sessionCookies: [Cookie] = []
    
    // ========================================================================
    // MARK: - 初始化
    // ========================================================================
    
    init(account: AppleAccount) {
        self.account = account
        self.deviceGUID = DeviceIdentifier.getOrCreate()
        self.sessionCookies = account.cookies
    }
    
    // ========================================================================
    // MARK: - 团队相关 API
    // ========================================================================
    
    /// 获取开发者团队列表
    ///
    /// 免费开发者账号通常只有一个个人团队
    /// - Returns: 团队列表
    func listTeams() async throws -> [DeveloperTeam] {
        secureLog("[AppleDeveloperAPI] 获取团队列表...")
        
        let request = try createRequest(
            url: Endpoints.listTeams,
            method: "POST",
            body: [:]
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        // 更新 cookies
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        // 解析响应
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        // 检查错误
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        // 解析团队列表
        guard let teamsData = plist["teams"] as? [[String: Any]] else {
            return []
        }
        
        var teams: [DeveloperTeam] = []
        for teamData in teamsData {
            if let team = parseTeam(from: teamData) {
                teams.append(team)
            }
        }
        
        secureLog("[AppleDeveloperAPI] 找到 \(teams.count) 个团队")
        return teams
    }
    
    /// 解析团队数据
    private func parseTeam(from data: [String: Any]) -> DeveloperTeam? {
        guard let teamId = data["teamId"] as? String,
              let name = data["name"] as? String else {
            return nil
        }
        
        let status = data["status"] as? String ?? "active"
        let typeString = data["type"] as? String ?? "Individual"
        
        // 判断团队类型
        let teamType: DeveloperTeam.TeamType
        if typeString.lowercased().contains("individual") || typeString.lowercased().contains("free") {
            teamType = .individual
        } else if typeString.lowercased().contains("company") || typeString.lowercased().contains("organization") {
            teamType = .company
        } else if typeString.lowercased().contains("enterprise") {
            teamType = .enterprise
        } else {
            teamType = .individual
        }
        
        // 判断是否为免费账号
        var isFree = false
        if let freeAccount = data["freeAccount"] as? Bool {
            isFree = freeAccount
        } else if let typeStr = data["type"] as? String, typeStr.lowercased().contains("free") {
            isFree = true
        } else if teamType == .individual {
            isFree = true
        }
        
        return DeveloperTeam(
            teamId: teamId,
            name: name,
            type: teamType,
            status: status,
            isFree: isFree
        )
    }
    
    /// 设置当前使用的团队
    func setCurrentTeam(_ teamId: String) {
        self.currentTeamId = teamId
        secureLog("[AppleDeveloperAPI] 设置当前团队: \(teamId)")
    }
    
    // ========================================================================
    // MARK: - 网络请求辅助方法
    // ========================================================================
    
    /// 创建 API 请求
    private func createRequest(
        url: String,
        method: String,
        body: [String: Any]
    ) throws -> URLRequest {
        guard let requestURL = URL(string: url) else {
            throw DeveloperAPIError.unknownError("无效的 URL: \(url)")
        }
        
        var request = URLRequest(url: requestURL)
        request.httpMethod = method
        request.timeoutInterval = 30
        
        // 添加必要的请求头
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/x-apple-plist", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        
        // 添加认证信息
        if let dsid = account.directoryServicesID {
            request.setValue(dsid, forHTTPHeaderField: "X-Dsid")
        }
        
        // 添加 Xcode 模拟头（帮助 Apple 服务器识别为合法请求）
        request.setValue("16.2 (16C5032a)", forHTTPHeaderField: "X-Xcode-Version")
        request.setValue("com.apple.gs.xcode.auth", forHTTPHeaderField: "X-Apple-App-Info")
        
        // 构建请求体
        var bodyParams = body
        
        // 添加团队 ID（如果已设置）
        if let teamId = currentTeamId {
            bodyParams["teamId"] = teamId
        }
        
        // 添加客户端信息
        bodyParams["clientId"] = "XABBG36SBA"
        bodyParams["protocolVersion"] = "QH65B2"
        bodyParams["requestId"] = UUID().uuidString.uppercased()
        
        // 将参数编码为 URL 编码格式
        let bodyString = bodyParams.map { key, value in
            let escapedKey = key.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? key
            let escapedValue = "\(value)".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "\(value)"
            return "\(escapedKey)=\(escapedValue)"
        }.joined(separator: "&")
        
        request.httpBody = bodyString.data(using: .utf8)
        
        // 添加 cookies - 使用所有 Apple cookies，不进行 domain 过滤
        let cookieString = buildAllAppleCookies()
        if !cookieString.isEmpty {
            request.setValue(cookieString, forHTTPHeaderField: "Cookie")
        }
        
        return request
    }
    
    /// 构建所有 Apple cookies 字符串（不进行 domain 过滤）
    /// Developer Services 需要与 App Store 共享的 session cookies
    private func buildAllAppleCookies() -> String {
        // 收集所有有效的 cookies（只检查过期时间，不检查 domain）
        var cookiePairs: [String] = []
        
        for cookie in sessionCookies {
            // 跳过空的 cookie
            guard !cookie.name.isEmpty, !cookie.value.isEmpty else { continue }
            
            // 检查是否过期
            if let expiresAt = cookie.expiresAt, expiresAt <= Date().timeIntervalSince1970 {
                continue
            }
            
            cookiePairs.append("\(cookie.name)=\(cookie.value)")
        }
        
        return cookiePairs.joined(separator: "; ")
    }
    
    /// 执行网络请求
    private func performRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await URLSession.shared.data(for: request)
        } catch {
            throw DeveloperAPIError.networkError(error)
        }
    }
    
    // ========================================================================
    // MARK: - 设备相关 API
    // ========================================================================
    
    /// 获取已注册的设备列表
    func listDevices() async throws -> [Device] {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 获取设备列表...")
        
        let request = try createRequest(
            url: Endpoints.listDevices,
            method: "POST",
            body: [:]
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        guard let devicesData = plist["devices"] as? [[String: Any]] else {
            return []
        }
        
        var devices: [Device] = []
        for deviceData in devicesData {
            if let device = parseDevice(from: deviceData) {
                devices.append(device)
            }
        }
        
        secureLog("[AppleDeveloperAPI] 找到 \(devices.count) 个已注册设备")
        return devices
    }
    
    /// 注册新设备
    ///
    /// - Parameters:
    ///   - udid: 设备 UDID
    ///   - name: 设备名称
    /// - Returns: 注册的设备信息
    func registerDevice(udid: String, name: String) async throws -> Device {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 注册设备: \(name)")
        
        let body: [String: Any] = [
            "deviceNumber": udid,
            "name": name
        ]
        
        let request = try createRequest(
            url: Endpoints.addDevice,
            method: "POST",
            body: body
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            
            // 检查是否是设备已存在
            if resultCode == 35 || message.contains("already") || message.contains("exists") {
                secureLog("[AppleDeveloperAPI] 设备已存在，尝试从列表中获取")
                let existingDevices = try await listDevices()
                if let existingDevice = existingDevices.first(where: { $0.udid.lowercased() == udid.lowercased() }) {
                    return existingDevice
                }
            }
            
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        guard let deviceData = plist["device"] as? [String: Any],
              let device = parseDevice(from: deviceData) else {
            throw DeveloperAPIError.invalidResponse
        }
        
        secureLog("[AppleDeveloperAPI] 设备注册成功: \(device.id)")
        return device
    }
    
    /// 解析设备数据
    private func parseDevice(from data: [String: Any]) -> Device? {
        guard let deviceId = data["deviceId"] as? String ?? data["deviceNumber"] as? String,
              let udid = data["deviceNumber"] as? String,
              let name = data["name"] as? String else {
            return nil
        }
        
        // 解析设备类别
        let deviceClassStr = data["deviceClass"] as? String ?? "iphone"
        let deviceClass: DeviceClass
        switch deviceClassStr.lowercased() {
        case "iphone": deviceClass = .iPhone
        case "ipad": deviceClass = .iPad
        case "ipod": deviceClass = .iPod
        case "appletv", "apple_tv": deviceClass = .appleTV
        case "watch", "applewatch", "apple_watch": deviceClass = .appleWatch
        case "mac": deviceClass = .mac
        default: deviceClass = .iPhone
        }
        
        // 解析设备状态
        let statusStr = data["status"] as? String ?? "c"
        let status: DeviceStatus
        switch statusStr.lowercased() {
        case "c", "enabled": status = .enabled
        case "r", "disabled": status = .disabled
        default: status = .enabled
        }
        
        let model = data["model"] as? String
        let platform = data["devicePlatform"] as? String ?? "ios"
        
        return Device(
            id: deviceId,
            name: name,
            udid: udid,
            deviceClass: deviceClass,
            status: status,
            model: model,
            platform: platform,
            addedDate: nil
        )
    }
    
    // ========================================================================
    // MARK: - App ID 相关 API
    // ========================================================================
    
    /// 获取已注册的 App ID 列表
    func listAppIds() async throws -> [BundleId] {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 获取 App ID 列表...")
        
        let request = try createRequest(
            url: Endpoints.listAppIds,
            method: "POST",
            body: [:]
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        guard let appIdsData = plist["appIds"] as? [[String: Any]] else {
            return []
        }
        
        var appIds: [BundleId] = []
        for appIdData in appIdsData {
            if let appId = parseAppId(from: appIdData) {
                appIds.append(appId)
            }
        }
        
        secureLog("[AppleDeveloperAPI] 找到 \(appIds.count) 个 App ID")
        return appIds
    }
    
    /// 创建新的 App ID
    ///
    /// - Parameters:
    ///   - identifier: Bundle ID（如 com.example.app）
    ///   - name: App ID 名称
    /// - Returns: 创建的 App ID 信息
    func createAppId(identifier: String, name: String) async throws -> BundleId {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 创建 App ID: \(identifier)")
        
        let body: [String: Any] = [
            "identifier": identifier,
            "name": name,
            "type": "explicit"  // 精确匹配，不是通配符
        ]
        
        let request = try createRequest(
            url: Endpoints.addAppId,
            method: "POST",
            body: body
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            
            // 检查是否是 App ID 已存在
            if resultCode == 35 || message.contains("already") || message.contains("exists") {
                secureLog("[AppleDeveloperAPI] App ID 已存在，尝试从列表中获取")
                let existingAppIds = try await listAppIds()
                if let existingAppId = existingAppIds.first(where: { $0.identifier == identifier }) {
                    return existingAppId
                }
            }
            
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        guard let appIdData = plist["appId"] as? [String: Any],
              let appId = parseAppId(from: appIdData) else {
            throw DeveloperAPIError.invalidResponse
        }
        
        secureLog("[AppleDeveloperAPI] App ID 创建成功: \(appId.id)")
        return appId
    }
    
    /// 解析 App ID 数据
    private func parseAppId(from data: [String: Any]) -> BundleId? {
        guard let appIdId = data["appIdId"] as? String,
              let identifier = data["identifier"] as? String,
              let name = data["name"] as? String else {
            return nil
        }
        
        // 解析平台
        let platformStr = data["appIdPlatform"] as? String ?? "ios"
        let platform: BundleIdPlatform
        switch platformStr.lowercased() {
        case "ios": platform = .iOS
        case "macos", "mac_os": platform = .macOS
        default: platform = .universal
        }
        
        let seedId = data["prefix"] as? String
        
        return BundleId(
            id: appIdId,
            identifier: identifier,
            name: name,
            platform: platform,
            seedId: seedId,
            capabilities: nil
        )
    }
    
    // ========================================================================
    // MARK: - 证书相关 API
    // ========================================================================
    
    /// 获取开发证书列表
    func listCertificates() async throws -> [Certificate] {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 获取证书列表...")
        
        let request = try createRequest(
            url: Endpoints.listCertificates,
            method: "POST",
            body: [:]
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        guard let certsData = plist["certificates"] as? [[String: Any]] else {
            return []
        }
        
        var certificates: [Certificate] = []
        for certData in certsData {
            if let cert = parseCertificate(from: certData) {
                certificates.append(cert)
            }
        }
        
        secureLog("[AppleDeveloperAPI] 找到 \(certificates.count) 个证书")
        return certificates
    }
    
    /// 提交证书签名请求 (CSR) 获取新证书
    ///
    /// - Parameter csrContent: PEM 格式的 CSR 内容
    /// - Returns: 生成的证书信息
    func submitCertificateRequest(csrContent: String) async throws -> Certificate {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 提交证书请求...")
        
        // 移除 CSR 的头尾标记，只保留 Base64 内容
        let cleanCSR = csrContent
            .replacingOccurrences(of: "-----BEGIN CERTIFICATE REQUEST-----", with: "")
            .replacingOccurrences(of: "-----END CERTIFICATE REQUEST-----", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        
        let body: [String: Any] = [
            "csrContent": cleanCSR,
            "machineId": deviceGUID,
            "machineName": Host.current().localizedName ?? "Mac"
        ]
        
        let request = try createRequest(
            url: Endpoints.submitCertificateRequest,
            method: "POST",
            body: body
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        guard let certData = plist["certRequest"] as? [String: Any] ?? plist["certificate"] as? [String: Any],
              let cert = parseCertificate(from: certData) else {
            throw DeveloperAPIError.invalidResponse
        }
        
        secureLog("[AppleDeveloperAPI] 证书请求成功: \(cert.id)")
        return cert
    }
    
    /// 吊销证书
    func revokeCertificate(serialNumber: String) async throws {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 吊销证书: \(serialNumber)")
        
        let body: [String: Any] = [
            "serialNumber": serialNumber
        ]
        
        let request = try createRequest(
            url: Endpoints.revokeCertificate,
            method: "POST",
            body: body
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        secureLog("[AppleDeveloperAPI] 证书已吊销")
    }
    
    /// 解析证书数据
    private func parseCertificate(from data: [String: Any]) -> Certificate? {
        guard let certId = data["certificateId"] as? String ?? data["serialNumber"] as? String else {
            return nil
        }
        
        let name = data["name"] as? String ?? data["commonName"] as? String ?? "开发证书"
        let serialNumber = data["serialNumber"] as? String
        let certificateContent = data["certificateContent"] as? String ?? data["certContent"] as? String
        
        // 解析证书类型
        let typeStr = data["certificateType"] as? String ?? "development"
        let certType: CertificateType
        if typeStr.lowercased().contains("distribution") {
            certType = .iosDistribution
        } else {
            certType = .iosDevelopment
        }
        
        // 解析日期
        var createdDate: Date?
        var expirationDate: Date?
        
        if let createdTimestamp = data["dateCreated"] as? TimeInterval {
            createdDate = Date(timeIntervalSince1970: createdTimestamp / 1000)
        }
        if let expiresTimestamp = data["expirationDate"] as? TimeInterval {
            expirationDate = Date(timeIntervalSince1970: expiresTimestamp / 1000)
        }
        
        return Certificate(
            id: certId,
            name: name,
            certificateType: certType,
            certificateContent: certificateContent,
            serialNumber: serialNumber,
            displayName: name,
            createdDate: createdDate,
            expirationDate: expirationDate,
            platform: "ios",
            privateKeyData: nil,
            p12Password: nil
        )
    }
    
    // ========================================================================
    // MARK: - 描述文件相关 API
    // ========================================================================
    
    /// 获取描述文件列表
    func listProvisioningProfiles() async throws -> [ProvisioningProfile] {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 获取描述文件列表...")
        
        let request = try createRequest(
            url: Endpoints.listProvisioningProfiles,
            method: "POST",
            body: [:]
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        guard let profilesData = plist["provisioningProfiles"] as? [[String: Any]] else {
            return []
        }
        
        var profiles: [ProvisioningProfile] = []
        for profileData in profilesData {
            if let profile = parseProvisioningProfile(from: profileData) {
                profiles.append(profile)
            }
        }
        
        secureLog("[AppleDeveloperAPI] 找到 \(profiles.count) 个描述文件")
        return profiles
    }
    
    /// 下载/生成开发描述文件
    ///
    /// - Parameter appIdId: App ID 的资源 ID
    /// - Returns: 描述文件信息（包含内容）
    func downloadProvisioningProfile(appIdId: String) async throws -> ProvisioningProfile {
        guard currentTeamId != nil else {
            throw DeveloperAPIError.unknownError("请先选择团队")
        }
        
        secureLog("[AppleDeveloperAPI] 下载描述文件: appIdId=\(appIdId)")
        
        let body: [String: Any] = [
            "appIdId": appIdId
        ]
        
        let request = try createRequest(
            url: Endpoints.downloadProvisioningProfile,
            method: "POST",
            body: body
        )
        
        let (data, response) = try await performRequest(request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let url = response.url {
            sessionCookies.mergeCookies(from: httpResponse, url: url)
        }
        
        guard httpResponse.statusCode == 200 else {
            throw DeveloperAPIError.serverError(httpResponse.statusCode)
        }
        
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw DeveloperAPIError.invalidResponse
        }
        
        if let resultCode = plist["resultCode"] as? Int, resultCode != 0 {
            let message = plist["resultString"] as? String ?? "未知错误"
            throw DeveloperAPIError.apiError("\(resultCode)", message)
        }
        
        guard let profileData = plist["provisioningProfile"] as? [String: Any],
              let profile = parseProvisioningProfile(from: profileData) else {
            throw DeveloperAPIError.invalidResponse
        }
        
        secureLog("[AppleDeveloperAPI] 描述文件下载成功: \(profile.id)")
        return profile
    }
    
    /// 解析描述文件数据
    private func parseProvisioningProfile(from data: [String: Any]) -> ProvisioningProfile? {
        guard let profileId = data["provisioningProfileId"] as? String else {
            return nil
        }
        
        let name = data["name"] as? String ?? "描述文件"
        let uuid = data["UUID"] as? String
        let profileContent = data["encodedProfile"] as? String
        
        // 解析类型
        let typeStr = data["type"] as? String ?? data["profileType"] as? String ?? "Development"
        let profileType: ProfileType
        if typeStr.lowercased().contains("adhoc") {
            profileType = .iosAdHoc
        } else if typeStr.lowercased().contains("appstore") || typeStr.lowercased().contains("distribution") {
            profileType = .iosAppStore
        } else {
            profileType = .iosDevelopment
        }
        
        // 解析状态
        let statusStr = data["status"] as? String ?? "Active"
        let profileState: ProfileState
        if statusStr.lowercased() == "active" {
            profileState = .active
        } else if statusStr.lowercased() == "expired" {
            profileState = .expired
        } else {
            profileState = .invalid
        }
        
        // 解析日期
        var createdDate: Date?
        var expirationDate: Date?
        
        if let createdTimestamp = data["dateCreated"] as? TimeInterval {
            createdDate = Date(timeIntervalSince1970: createdTimestamp / 1000)
        }
        if let expiresTimestamp = data["expirationDate"] as? TimeInterval {
            expirationDate = Date(timeIntervalSince1970: expiresTimestamp / 1000)
        }
        
        let bundleIdId = data["appIdId"] as? String
        
        return ProvisioningProfile(
            id: profileId,
            name: name,
            profileType: profileType,
            profileState: profileState,
            profileContent: profileContent,
            createdDate: createdDate,
            expirationDate: expirationDate,
            uuid: uuid,
            platform: "ios",
            bundleIdId: bundleIdId,
            certificateIds: nil,
            deviceIds: nil
        )
    }
}

// ============================================================================
// MARK: - 开发者团队模型
// ============================================================================

/// 开发者团队
struct DeveloperTeam: Identifiable, Codable, Hashable {
    let id: String
    let teamId: String
    let name: String
    let type: TeamType
    let status: String
    let isFree: Bool
    
    /// 团队类型
    enum TeamType: String, Codable {
        case individual = "Individual"
        case company = "Company"
        case enterprise = "Enterprise"
        
        var displayName: String {
            switch self {
            case .individual: return "个人开发者"
            case .company: return "公司/组织"
            case .enterprise: return "企业"
            }
        }
    }
    
    init(teamId: String, name: String, type: TeamType, status: String, isFree: Bool) {
        self.id = teamId
        self.teamId = teamId
        self.name = name
        self.type = type
        self.status = status
        self.isFree = isFree
    }
    
    var displayInfo: String {
        var info = name
        if isFree {
            info += " (免费)"
        }
        return info
    }
}
