//
//  IPASigner.swift
//  IPATool
//
//  IPA 签名服务
//  ==========
//  提供 IPA 文件重签名功能，支持使用本地开发者证书对砸壳后的 IPA 进行签名
//
//  功能说明：
//  1. 获取系统中可用的 iOS 开发者签名证书
//  2. 解压 IPA 文件
//  3. 移除原有签名
//  4. 使用指定证书重新签名
//  5. 重新打包为 IPA
//
//  注意事项：
//  - 需要有效的 Apple 开发者证书（免费或付费）
//  - 免费证书签名的应用有效期为 7 天
//  - 付费开发者证书签名的应用有效期为 1 年
//

import Foundation
import AppKit

// ============================================================================
// MARK: - IPASigner 签名服务
// ============================================================================

/// IPA 签名服务
///
/// 提供 IPA 文件重签名功能
class IPASigner: ObservableObject {
    
    // ========================================================================
    // MARK: - 单例
    // ========================================================================
    
    /// 共享实例
    static let shared = IPASigner()
    
    private init() {}
    
    // ========================================================================
    // MARK: - 发布属性
    // ========================================================================
    
    /// 签名进度 (0.0 - 1.0)
    @Published var progress: Double = 0.0
    
    /// 当前状态描述
    @Published var statusMessage: String = ""
    
    /// 是否正在签名
    @Published var isSigning: Bool = false
    
    /// 可用的签名证书列表
    @Published var availableCertificates: [SigningCertificate] = []
    
    // ========================================================================
    // MARK: - 签名证书模型
    // ========================================================================
    
    /// 签名证书
    struct SigningCertificate: Identifiable, Hashable {
        let id: String          // 证书 SHA-1 指纹
        let name: String        // 证书名称（如 "iPhone Developer: xxx"）
        let teamId: String      // 团队 ID
        let teamName: String    // 团队名称
        let expirationDate: Date // 过期日期
        let type: CertificateType // 证书类型
        
        /// 证书类型
        enum CertificateType: String {
            case development = "开发证书"
            case distribution = "发布证书"
            case unknown = "未知"
        }
        
        /// 是否已过期
        var isExpired: Bool {
            expirationDate < Date()
        }
        
        /// 格式化的过期日期
        var formattedExpirationDate: String {
            let formatter = DateFormatter()
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            formatter.locale = Locale(identifier: "zh_CN")
            return formatter.string(from: expirationDate)
        }
        
        /// 剩余有效天数
        var daysUntilExpiration: Int {
            let calendar = Calendar.current
            let components = calendar.dateComponents([.day], from: Date(), to: expirationDate)
            return components.day ?? 0
        }
        
        func hash(into hasher: inout Hasher) {
            hasher.combine(id)
        }
        
        static func == (lhs: SigningCertificate, rhs: SigningCertificate) -> Bool {
            lhs.id == rhs.id
        }
    }
    
    // ========================================================================
    // MARK: - 签名选项
    // ========================================================================
    
    /// 签名选项
    struct SigningOptions {
        /// 是否修改 Bundle ID（用于安装多个版本）
        var changeBundleId: Bool = false
        
        /// 新的 Bundle ID（如果 changeBundleId 为 true）
        var newBundleId: String = ""
        
        /// 是否移除插件（PlugIns 目录）
        var removePlugins: Bool = true
        
        /// 是否移除 Watch 应用
        var removeWatchApp: Bool = true
        
        /// 自定义 Entitlements（如果为 nil，则使用证书默认的）
        var customEntitlements: [String: Any]?
        
        /// 是否启用 get-task-allow（用于调试）
        var enableGetTaskAllow: Bool = true
    }
    
    // ========================================================================
    // MARK: - 错误类型
    // ========================================================================
    
    /// 签名错误
    enum SigningError: LocalizedError {
        case ipaNotFound
        case extractionFailed(String)
        case appBundleNotFound
        case certificateNotFound
        case codesignFailed(String)
        case repackageFailed(String)
        case invalidProvisioningProfile
        case entitlementsExtractionFailed(String)
        case infoPlistModificationFailed(String)
        case securityCommandFailed(String)
        
        var errorDescription: String? {
            switch self {
            case .ipaNotFound:
                return "IPA 文件不存在"
            case .extractionFailed(let msg):
                return "解压 IPA 失败: \(msg)"
            case .appBundleNotFound:
                return "未找到 .app 包"
            case .certificateNotFound:
                return "未找到签名证书"
            case .codesignFailed(let msg):
                return "代码签名失败: \(msg)"
            case .repackageFailed(let msg):
                return "重新打包失败: \(msg)"
            case .invalidProvisioningProfile:
                return "无效的 Provisioning Profile"
            case .entitlementsExtractionFailed(let msg):
                return "提取 Entitlements 失败: \(msg)"
            case .infoPlistModificationFailed(let msg):
                return "修改 Info.plist 失败: \(msg)"
            case .securityCommandFailed(let msg):
                return "security 命令执行失败: \(msg)"
            }
        }
    }
    
    // ========================================================================
    // MARK: - 公开方法
    // ========================================================================
    
    /// 刷新可用证书列表
    func refreshCertificates() async {
        await MainActor.run {
            statusMessage = "正在获取证书列表..."
        }
        
        do {
            let certificates = try await fetchAvailableCertificates()
            await MainActor.run {
                self.availableCertificates = certificates
                self.statusMessage = "找到 \(certificates.count) 个签名证书"
            }
        } catch {
            await MainActor.run {
                self.statusMessage = "获取证书失败: \(error.localizedDescription)"
            }
        }
    }
    
    /// 对 IPA 进行签名
    /// - Parameters:
    ///   - ipaURL: IPA 文件路径
    ///   - certificate: 签名证书
    ///   - options: 签名选项
    /// - Returns: 签名后的 IPA 文件路径
    func signIPA(
        at ipaURL: URL,
        with certificate: SigningCertificate,
        options: SigningOptions = SigningOptions()
    ) async throws -> URL {
        
        await MainActor.run {
            isSigning = true
            progress = 0.0
            statusMessage = "准备签名..."
        }
        
        defer {
            Task { @MainActor in
                isSigning = false
            }
        }
        
        // 1. 检查 IPA 文件是否存在
        guard FileManager.default.fileExists(atPath: ipaURL.path) else {
            throw SigningError.ipaNotFound
        }
        
        await updateProgress(0.05, message: "正在解压 IPA...")
        
        // 2. 创建临时工作目录
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("IPASigner_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        
        // 清理临时目录
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }
        
        // 3. 解压 IPA
        let payloadDir = try await extractIPA(ipaURL, to: tempDir)
        
        await updateProgress(0.2, message: "正在查找应用包...")
        
        // 4. 查找 .app 目录
        let appBundle = try findAppBundle(in: payloadDir)
        
        await updateProgress(0.25, message: "正在处理应用...")
        
        // 5. 根据选项处理应用
        try await processAppBundle(appBundle, options: options)
        
        await updateProgress(0.4, message: "正在移除原有签名...")
        
        // 6. 移除原有签名
        try await removeExistingSignature(from: appBundle)
        
        await updateProgress(0.5, message: "正在生成 Entitlements...")
        
        // 7. 生成 Entitlements
        let entitlementsURL = try await generateEntitlements(
            for: appBundle,
            options: options
        )
        
        await updateProgress(0.6, message: "正在签名 Frameworks...")
        
        // 8. 签名内嵌的 Frameworks
        try await signEmbeddedFrameworks(in: appBundle, with: certificate, entitlements: entitlementsURL)
        
        await updateProgress(0.75, message: "正在签名应用...")
        
        // 9. 签名主应用
        try await codesign(appBundle, with: certificate, entitlements: entitlementsURL)
        
        await updateProgress(0.9, message: "正在重新打包...")
        
        // 10. 重新打包为 IPA
        let originalName = ipaURL.deletingPathExtension().lastPathComponent
        let signedIPAName = "\(originalName)_signed.ipa"
        let outputURL = ipaURL.deletingLastPathComponent().appendingPathComponent(signedIPAName)
        
        try await repackageIPA(from: tempDir, to: outputURL)
        
        await updateProgress(1.0, message: "签名完成！")
        
        return outputURL
    }
    
    // ========================================================================
    // MARK: - 私有方法 - 证书获取
    // ========================================================================
    
    /// 获取可用的签名证书
    private func fetchAvailableCertificates() async throws -> [SigningCertificate] {
        // 使用 security 命令获取有效的 iPhone 开发者/发布证书
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = [
            "find-identity",
            "-v",
            "-p", "codesigning"
        ]
        
        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()
        
        try process.run()
        process.waitUntilExit()
        
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: outputData, encoding: .utf8) else {
            throw SigningError.securityCommandFailed("无法解析输出")
        }
        
        // 解析输出
        // 格式示例: 1) ABC123... "iPhone Developer: Name (TEAM_ID)"
        var certificates: [SigningCertificate] = []
        
        let lines = output.components(separatedBy: "\n")
        for line in lines {
            // 匹配格式: 数字) SHA1指纹 "证书名称"
            let pattern = #"^\s*\d+\)\s+([A-F0-9]{40})\s+"(.+?)""#
            if let regex = try? NSRegularExpression(pattern: pattern, options: []),
               let match = regex.firstMatch(in: line, options: [], range: NSRange(line.startIndex..., in: line)) {
                
                let sha1Range = Range(match.range(at: 1), in: line)!
                let nameRange = Range(match.range(at: 2), in: line)!
                
                let sha1 = String(line[sha1Range])
                let name = String(line[nameRange])
                
                // 只保留 iPhone/Apple 开发者证书
                if name.contains("iPhone") || name.contains("Apple Development") || 
                   name.contains("Apple Distribution") || name.contains("iOS") {
                    
                    // 提取团队信息
                    var teamId = ""
                    var teamName = ""
                    
                    // 尝试从证书名称中提取团队 ID（括号内的内容）
                    let teamPattern = #"\(([A-Z0-9]+)\)$"#
                    if let teamRegex = try? NSRegularExpression(pattern: teamPattern, options: []),
                       let teamMatch = teamRegex.firstMatch(in: name, options: [], range: NSRange(name.startIndex..., in: name)) {
                        let teamRange = Range(teamMatch.range(at: 1), in: name)!
                        teamId = String(name[teamRange])
                    }
                    
                    // 提取姓名作为团队名称
                    if name.contains(":") {
                        teamName = name.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces)
                            .components(separatedBy: "(").first?.trimmingCharacters(in: .whitespaces) ?? ""
                    }
                    
                    // 确定证书类型
                    let certType: SigningCertificate.CertificateType
                    if name.contains("Development") || name.contains("Developer") {
                        certType = .development
                    } else if name.contains("Distribution") {
                        certType = .distribution
                    } else {
                        certType = .unknown
                    }
                    
                    // 获取证书过期日期（通过 security 命令获取更详细的信息）
                    let expirationDate = try await getCertificateExpirationDate(sha1: sha1)
                    
                    let cert = SigningCertificate(
                        id: sha1,
                        name: name,
                        teamId: teamId,
                        teamName: teamName,
                        expirationDate: expirationDate,
                        type: certType
                    )
                    
                    certificates.append(cert)
                }
            }
        }
        
        // 按过期日期排序，未过期的在前
        certificates.sort { cert1, cert2 in
            if cert1.isExpired != cert2.isExpired {
                return !cert1.isExpired
            }
            return cert1.expirationDate > cert2.expirationDate
        }
        
        return certificates
    }
    
    /// 获取证书过期日期
    private func getCertificateExpirationDate(sha1: String) async throws -> Date {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = [
            "find-certificate",
            "-c", sha1,
            "-p"
        ]
        
        let outputPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = Pipe()
        
        try process.run()
        process.waitUntilExit()
        
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        
        // 使用 openssl 解析证书获取过期日期
        let opensslProcess = Process()
        opensslProcess.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        opensslProcess.arguments = ["x509", "-noout", "-enddate"]
        
        let inputPipe = Pipe()
        inputPipe.fileHandleForWriting.write(outputData)
        inputPipe.fileHandleForWriting.closeFile()
        
        opensslProcess.standardInput = inputPipe
        
        let opensslOutputPipe = Pipe()
        opensslProcess.standardOutput = opensslOutputPipe
        opensslProcess.standardError = Pipe()
        
        try opensslProcess.run()
        opensslProcess.waitUntilExit()
        
        let dateData = opensslOutputPipe.fileHandleForReading.readDataToEndOfFile()
        guard let dateString = String(data: dateData, encoding: .utf8) else {
            // 默认返回一年后
            return Date().addingTimeInterval(365 * 24 * 60 * 60)
        }
        
        // 解析日期字符串 "notAfter=Mar 15 12:00:00 2025 GMT"
        let pattern = #"notAfter=(.+)"#
        if let regex = try? NSRegularExpression(pattern: pattern, options: []),
           let match = regex.firstMatch(in: dateString, options: [], range: NSRange(dateString.startIndex..., in: dateString)) {
            let dateRange = Range(match.range(at: 1), in: dateString)!
            let dateStr = String(dateString[dateRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            
            let formatter = DateFormatter()
            formatter.dateFormat = "MMM dd HH:mm:ss yyyy zzz"
            formatter.locale = Locale(identifier: "en_US_POSIX")
            
            if let date = formatter.date(from: dateStr) {
                return date
            }
        }
        
        // 默认返回一年后
        return Date().addingTimeInterval(365 * 24 * 60 * 60)
    }
    
    // ========================================================================
    // MARK: - 私有方法 - IPA 处理
    // ========================================================================
    
    /// 解压 IPA 文件
    private func extractIPA(_ ipaURL: URL, to tempDir: URL) async throws -> URL {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-q", "-o", ipaURL.path, "-d", tempDir.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        
        try process.run()
        process.waitUntilExit()
        
        guard process.terminationStatus == 0 else {
            throw SigningError.extractionFailed("unzip 返回状态码: \(process.terminationStatus)")
        }
        
        let payloadDir = tempDir.appendingPathComponent("Payload")
        guard FileManager.default.fileExists(atPath: payloadDir.path) else {
            throw SigningError.extractionFailed("未找到 Payload 目录")
        }
        
        return payloadDir
    }
    
    /// 查找 .app 目录
    private func findAppBundle(in payloadDir: URL) throws -> URL {
        let contents = try FileManager.default.contentsOfDirectory(
            at: payloadDir,
            includingPropertiesForKeys: nil
        )
        
        guard let appBundle = contents.first(where: { $0.pathExtension == "app" }) else {
            throw SigningError.appBundleNotFound
        }
        
        return appBundle
    }
    
    /// 处理应用包（根据选项移除插件、Watch 应用等）
    private func processAppBundle(_ appBundle: URL, options: SigningOptions) async throws {
        let fm = FileManager.default
        
        // 移除 PlugIns
        if options.removePlugins {
            let pluginsDir = appBundle.appendingPathComponent("PlugIns")
            if fm.fileExists(atPath: pluginsDir.path) {
                try fm.removeItem(at: pluginsDir)
            }
        }
        
        // 移除 Watch 应用
        if options.removeWatchApp {
            let watchDir = appBundle.appendingPathComponent("Watch")
            if fm.fileExists(atPath: watchDir.path) {
                try fm.removeItem(at: watchDir)
            }
        }
        
        // 修改 Bundle ID
        if options.changeBundleId && !options.newBundleId.isEmpty {
            let infoPlistURL = appBundle.appendingPathComponent("Info.plist")
            
            guard var plist = NSDictionary(contentsOf: infoPlistURL) as? [String: Any] else {
                throw SigningError.infoPlistModificationFailed("无法读取 Info.plist")
            }
            
            plist["CFBundleIdentifier"] = options.newBundleId
            
            let plistData = try PropertyListSerialization.data(
                fromPropertyList: plist,
                format: .xml,
                options: 0
            )
            try plistData.write(to: infoPlistURL)
        }
    }
    
    /// 移除原有签名
    private func removeExistingSignature(from appBundle: URL) async throws {
        let codeSignatureDir = appBundle.appendingPathComponent("_CodeSignature")
        let fm = FileManager.default
        
        if fm.fileExists(atPath: codeSignatureDir.path) {
            try fm.removeItem(at: codeSignatureDir)
        }
        
        // 移除 embedded.mobileprovision（如果存在）
        let provisionFile = appBundle.appendingPathComponent("embedded.mobileprovision")
        if fm.fileExists(atPath: provisionFile.path) {
            try fm.removeItem(at: provisionFile)
        }
    }
    
    /// 生成 Entitlements
    private func generateEntitlements(
        for appBundle: URL,
        options: SigningOptions
    ) async throws -> URL {
        var entitlements: [String: Any] = [:]
        
        // 如果提供了自定义 entitlements，使用它
        if let customEntitlements = options.customEntitlements {
            entitlements = customEntitlements
        } else {
            // 获取 Bundle ID
            let infoPlistURL = appBundle.appendingPathComponent("Info.plist")
            guard let plist = NSDictionary(contentsOf: infoPlistURL) as? [String: Any],
                  let bundleId = plist["CFBundleIdentifier"] as? String else {
                throw SigningError.entitlementsExtractionFailed("无法读取 Bundle ID")
            }
            
            // 基本的 entitlements
            entitlements["application-identifier"] = bundleId
            
            // 开发模式需要 get-task-allow
            if options.enableGetTaskAllow {
                entitlements["get-task-allow"] = true
            }
        }
        
        // 写入临时文件
        let tempDir = FileManager.default.temporaryDirectory
        let entitlementsURL = tempDir.appendingPathComponent("entitlements_\(UUID().uuidString).plist")
        
        let plistData = try PropertyListSerialization.data(
            fromPropertyList: entitlements,
            format: .xml,
            options: 0
        )
        try plistData.write(to: entitlementsURL)
        
        return entitlementsURL
    }
    
    /// 签名内嵌的 Frameworks
    private func signEmbeddedFrameworks(
        in appBundle: URL,
        with certificate: SigningCertificate,
        entitlements: URL
    ) async throws {
        let frameworksDir = appBundle.appendingPathComponent("Frameworks")
        let fm = FileManager.default
        
        guard fm.fileExists(atPath: frameworksDir.path) else {
            return // 没有 Frameworks 目录
        }
        
        let contents = try fm.contentsOfDirectory(at: frameworksDir, includingPropertiesForKeys: nil)
        
        for item in contents {
            if item.pathExtension == "framework" || item.pathExtension == "dylib" {
                // 先移除签名
                let codeSignDir = item.appendingPathComponent("_CodeSignature")
                if fm.fileExists(atPath: codeSignDir.path) {
                    try fm.removeItem(at: codeSignDir)
                }
                
                // 重新签名
                try await codesign(item, with: certificate, entitlements: nil)
            }
        }
    }
    
    /// 使用 codesign 签名
    private func codesign(
        _ target: URL,
        with certificate: SigningCertificate,
        entitlements: URL?
    ) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        
        var arguments = [
            "-f",                   // 强制签名
            "-s", certificate.id,   // 使用证书 SHA-1 指纹
            "--no-strict",          // 不严格检查
            "--deep"                // 递归签名
        ]
        
        // 如果提供了 entitlements，添加参数
        if let entitlements = entitlements {
            arguments.append(contentsOf: ["--entitlements", entitlements.path])
        }
        
        arguments.append(target.path)
        
        process.arguments = arguments
        
        let errorPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = errorPipe
        
        try process.run()
        process.waitUntilExit()
        
        if process.terminationStatus != 0 {
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let errorMessage = String(data: errorData, encoding: .utf8) ?? "未知错误"
            throw SigningError.codesignFailed(errorMessage)
        }
    }
    
    /// 重新打包为 IPA
    private func repackageIPA(from tempDir: URL, to outputURL: URL) async throws {
        // 删除已存在的输出文件
        let fm = FileManager.default
        if fm.fileExists(atPath: outputURL.path) {
            try fm.removeItem(at: outputURL)
        }
        
        // 使用 zip 命令打包
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-r", "-q", outputURL.path, "Payload"]
        process.currentDirectoryURL = tempDir
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        
        try process.run()
        process.waitUntilExit()
        
        guard process.terminationStatus == 0 else {
            throw SigningError.repackageFailed("zip 返回状态码: \(process.terminationStatus)")
        }
    }
    
    // ========================================================================
    // MARK: - 辅助方法
    // ========================================================================
    
    /// 更新进度
    private func updateProgress(_ value: Double, message: String) async {
        await MainActor.run {
            self.progress = value
            self.statusMessage = message
        }
    }
}
