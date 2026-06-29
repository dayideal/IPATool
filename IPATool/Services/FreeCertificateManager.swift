//
//  FreeCertificateManager.swift
//  IPATool
//
//  免费开发者证书管理服务
//  负责协调整个免费证书获取流程：
//  1. 登录认证
//  2. 获取团队信息
//  3. 注册设备
//  4. 创建 App ID
//  5. 生成 CSR 和私钥
//  6. 请求证书
//  7. 下载描述文件
//  8. 保存到钥匙串
//

import Foundation
import Security

/// 免费证书获取进度状态
enum FreeCertificateProgress: Equatable {
    case idle
    case authenticating
    case fetchingTeams
    case registeringDevice
    case creatingAppId
    case generatingCSR
    case requestingCertificate
    case downloadingProfile
    case savingToKeychain
    case completed
    case failed(String)
    case sessionExpired  // 会话过期，需要重新登录
    
    var description: String {
        switch self {
        case .idle: return "等待开始"
        case .authenticating: return "正在验证账号..."
        case .fetchingTeams: return "获取开发者团队..."
        case .registeringDevice: return "注册设备..."
        case .creatingAppId: return "创建 App ID..."
        case .generatingCSR: return "生成证书请求..."
        case .requestingCertificate: return "请求开发证书..."
        case .downloadingProfile: return "下载描述文件..."
        case .savingToKeychain: return "保存到钥匙串..."
        case .completed: return "完成"
        case .failed(let error): return "失败: \(error)"
        case .sessionExpired: return "会话已过期，请重新登录"
        }
    }
    
    var progressValue: Double {
        switch self {
        case .idle: return 0.0
        case .authenticating: return 0.1
        case .fetchingTeams: return 0.2
        case .registeringDevice: return 0.3
        case .creatingAppId: return 0.4
        case .generatingCSR: return 0.5
        case .requestingCertificate: return 0.65
        case .downloadingProfile: return 0.8
        case .savingToKeychain: return 0.9
        case .completed: return 1.0
        case .failed: return 0.0
        case .sessionExpired: return 0.0
        }
    }
}

/// 免费证书获取结果
struct FreeCertificateResult {
    /// 获取到的证书
    let certificate: Certificate
    /// 获取到的描述文件
    let provisioningProfile: ProvisioningProfile
    /// App ID
    let appId: BundleId
    /// 私钥数据 (用于后续签名)
    let privateKeyData: Data
    /// 证书在钥匙串中的标识
    let keychainIdentity: String?
}

/// 免费证书管理器错误
enum FreeCertificateError: LocalizedError {
    case notAuthenticated
    case noTeamAvailable
    case csrGenerationFailed(String)
    case certificateDecodeFailed
    case keychainSaveFailed(String)
    case profileSaveFailed(String)
    case noPrivateKey
    case cancelled
    
    var errorDescription: String? {
        switch self {
        case .notAuthenticated:
            return "账号未认证，请先登录 Apple ID"
        case .noTeamAvailable:
            return "未找到可用的开发者团队"
        case .csrGenerationFailed(let reason):
            return "CSR 生成失败: \(reason)"
        case .certificateDecodeFailed:
            return "证书解码失败"
        case .keychainSaveFailed(let reason):
            return "保存到钥匙串失败: \(reason)"
        case .profileSaveFailed(let reason):
            return "保存描述文件失败: \(reason)"
        case .noPrivateKey:
            return "未找到私钥"
        case .cancelled:
            return "操作已取消"
        }
    }
}

/// 免费证书管理服务
@MainActor
class FreeCertificateManager: ObservableObject {
    
    // MARK: - 发布属性
    
    @Published var progress: FreeCertificateProgress = .idle
    @Published var currentCertificate: Certificate?
    @Published var currentProfile: ProvisioningProfile?
    @Published var isProcessing: Bool = false
    
    // MARK: - 私有属性
    
    private var developerAPI: AppleDeveloperAPI?
    private var currentTeam: DeveloperTeam?
    private var generatedPrivateKey: SecKey?
    private var generatedPrivateKeyData: Data?
    private var isCancelled: Bool = false
    
    // 存储路径
    private let profilesDirectory: URL
    private let certificatesDirectory: URL
    
    // MARK: - 初始化
    
    init() {
        // 设置存储目录
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent("IPATool", isDirectory: true)
        
        self.profilesDirectory = appDir.appendingPathComponent("Profiles", isDirectory: true)
        self.certificatesDirectory = appDir.appendingPathComponent("Certificates", isDirectory: true)
        
        // 确保目录存在
        try? FileManager.default.createDirectory(at: profilesDirectory, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: certificatesDirectory, withIntermediateDirectories: true)
    }
    
    // MARK: - 公开方法
    
    /// 获取免费开发者证书的完整流程
    ///
    /// - Parameters:
    ///   - account: Apple 账号
    ///   - deviceUDID: 设备 UDID (用于签名安装到特定设备)
    ///   - deviceName: 设备名称
    ///   - bundleId: 要签名的应用 Bundle ID
    ///   - appName: 应用名称
    /// - Returns: 证书获取结果
    func obtainFreeCertificate(
        account: AppleAccount,
        deviceUDID: String,
        deviceName: String,
        bundleId: String,
        appName: String
    ) async throws -> FreeCertificateResult {
        
        guard !isProcessing else {
            throw FreeCertificateError.cancelled
        }
        
        isProcessing = true
        isCancelled = false
        
        defer {
            isProcessing = false
        }
        
        do {
            // 步骤 1: 认证
            try checkCancelled()
            progress = .authenticating
            try await authenticate(account: account)
            
            // 步骤 2: 获取团队
            try checkCancelled()
            progress = .fetchingTeams
            let team = try await fetchTeam()
            
            // 步骤 3: 注册设备
            try checkCancelled()
            progress = .registeringDevice
            let _ = try await registerDevice(udid: deviceUDID, name: deviceName)
            
            // 步骤 4: 创建 App ID
            try checkCancelled()
            progress = .creatingAppId
            let appId = try await createOrGetAppId(bundleId: bundleId, name: appName)
            
            // 步骤 5: 生成 CSR
            try checkCancelled()
            progress = .generatingCSR
            let csrContent = try generateCSR(commonName: "iPhone Developer: \(account.email)")
            
            // 步骤 6: 请求证书
            try checkCancelled()
            progress = .requestingCertificate
            let certificate = try await requestCertificate(csrContent: csrContent)
            
            // 步骤 7: 下载描述文件
            try checkCancelled()
            progress = .downloadingProfile
            let profile = try await downloadProfile(appIdId: appId.id)
            
            // 步骤 8: 保存到钥匙串和文件系统
            try checkCancelled()
            progress = .savingToKeychain
            let keychainIdentity = try await saveToKeychain(certificate: certificate, team: team)
            try saveProfileToFile(profile: profile, bundleId: bundleId)
            
            // 获取私钥数据
            guard let privateKeyData = generatedPrivateKeyData else {
                throw FreeCertificateError.noPrivateKey
            }
            
            // 完成
            currentCertificate = certificate
            currentProfile = profile
            progress = .completed
            
            secureLog("[FreeCertificateManager] 免费证书获取成功")
            
            return FreeCertificateResult(
                certificate: certificate,
                provisioningProfile: profile,
                appId: appId,
                privateKeyData: privateKeyData,
                keychainIdentity: keychainIdentity
            )
            
        } catch {
            let errorMessage = error.localizedDescription
            
            // 检测会话过期错误
            if let apiError = error as? DeveloperAPIError {
                switch apiError {
                case .apiError(let code, _):
                    // 错误代码 1100 表示会话已过期
                    if code == "1100" {
                        progress = .sessionExpired
                        secureLog("[FreeCertificateManager] 会话已过期，需要重新登录")
                        throw error
                    }
                default:
                    break
                }
            }
            
            progress = .failed(errorMessage)
            secureLog("[FreeCertificateManager] 证书获取失败: \(errorMessage)")
            throw error
        }
    }
    
    /// 取消当前操作
    func cancel() {
        isCancelled = true
    }
    
    /// 检查是否有有效的现存证书
    func hasValidCertificate(for bundleId: String) -> Bool {
        // 检查描述文件是否存在且未过期
        let profilePath = profilesDirectory.appendingPathComponent("\(bundleId).mobileprovision")
        guard FileManager.default.fileExists(atPath: profilePath.path) else {
            return false
        }
        
        // 检查证书是否在钥匙串中
        // TODO: 实现钥匙串检查
        return true
    }
    
    /// 获取已保存的描述文件路径
    func getSavedProfilePath(for bundleId: String) -> URL? {
        let profilePath = profilesDirectory.appendingPathComponent("\(bundleId).mobileprovision")
        if FileManager.default.fileExists(atPath: profilePath.path) {
            return profilePath
        }
        return nil
    }
    
    // MARK: - 私有方法
    
    private func checkCancelled() throws {
        if isCancelled {
            throw FreeCertificateError.cancelled
        }
    }
    
    /// 认证 Apple 账号
    private func authenticate(account: AppleAccount) async throws {
        secureLog("[FreeCertificateManager] 开始认证...")
        
        // 使用账号的 cookies 初始化 API
        developerAPI = AppleDeveloperAPI(account: account)
        
        // 如果 cookies 过期或无效，需要重新登录
        // 这里假设账号已经通过 App Store API 登录过
    }
    
    /// 获取开发者团队
    private func fetchTeam() async throws -> DeveloperTeam {
        guard let api = developerAPI else {
            throw FreeCertificateError.notAuthenticated
        }
        
        secureLog("[FreeCertificateManager] 获取开发者团队...")
        
        let teams = try await api.listTeams()
        
        // 优先选择免费团队 (个人开发者)
        if let freeTeam = teams.first(where: { $0.type == .individual }) {
            api.setCurrentTeam(freeTeam.teamId)
            currentTeam = freeTeam
            return freeTeam
        }
        
        // 如果没有免费团队，选择第一个
        guard let team = teams.first else {
            throw FreeCertificateError.noTeamAvailable
        }
        
        api.setCurrentTeam(team.teamId)
        currentTeam = team
        return team
    }
    
    /// 注册设备
    private func registerDevice(udid: String, name: String) async throws -> Device {
        guard let api = developerAPI else {
            throw FreeCertificateError.notAuthenticated
        }
        
        secureLog("[FreeCertificateManager] 注册设备: \(name)")
        
        // 先检查设备是否已注册
        let devices = try await api.listDevices()
        if let existingDevice = devices.first(where: { $0.udid.lowercased() == udid.lowercased() }) {
            secureLog("[FreeCertificateManager] 设备已注册: \(existingDevice.name)")
            return existingDevice
        }
        
        // 注册新设备
        let device = try await api.registerDevice(udid: udid, name: name)
        return device
    }
    
    /// 创建或获取已存在的 App ID
    private func createOrGetAppId(bundleId: String, name: String) async throws -> BundleId {
        guard let api = developerAPI else {
            throw FreeCertificateError.notAuthenticated
        }
        
        secureLog("[FreeCertificateManager] 创建 App ID: \(bundleId)")
        
        // 先检查是否已存在
        let appIds = try await api.listAppIds()
        if let existing = appIds.first(where: { $0.identifier == bundleId }) {
            secureLog("[FreeCertificateManager] App ID 已存在")
            return existing
        }
        
        // 创建新的 App ID
        let appId = try await api.createAppId(identifier: bundleId, name: name)
        return appId
    }
    
    /// 生成 CSR (证书签名请求)
    private func generateCSR(commonName: String) throws -> String {
        secureLog("[FreeCertificateManager] 生成 CSR...")
        
        // 生成 RSA 密钥对
        let keyParameters: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 2048,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: false
            ]
        ]
        
        var error: Unmanaged<CFError>?
        guard let privateKey = SecKeyCreateRandomKey(keyParameters as CFDictionary, &error) else {
            let errorMsg = error?.takeRetainedValue().localizedDescription ?? "未知错误"
            throw FreeCertificateError.csrGenerationFailed(errorMsg)
        }
        
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
            throw FreeCertificateError.csrGenerationFailed("无法获取公钥")
        }
        
        // 保存私钥供后续使用
        self.generatedPrivateKey = privateKey
        
        // 导出私钥数据
        var exportError: Unmanaged<CFError>?
        guard let privateKeyData = SecKeyCopyExternalRepresentation(privateKey, &exportError) as Data? else {
            throw FreeCertificateError.csrGenerationFailed("无法导出私钥")
        }
        self.generatedPrivateKeyData = privateKeyData
        
        // 生成 CSR
        let csrContent = try generateCSRContent(privateKey: privateKey, publicKey: publicKey, commonName: commonName)
        
        return csrContent
    }
    
    /// 生成 CSR 内容 (PEM 格式)
    private func generateCSRContent(privateKey: SecKey, publicKey: SecKey, commonName: String) throws -> String {
        // 获取公钥数据
        var error: Unmanaged<CFError>?
        guard let publicKeyData = SecKeyCopyExternalRepresentation(publicKey, &error) as Data? else {
            throw FreeCertificateError.csrGenerationFailed("无法导出公钥")
        }
        
        // 构建 CSR 结构
        // CSR = SEQUENCE {
        //   CertificationRequestInfo,
        //   SignatureAlgorithm,
        //   Signature
        // }
        
        // CertificationRequestInfo = SEQUENCE {
        //   version INTEGER (0),
        //   subject Name,
        //   subjectPublicKeyInfo SubjectPublicKeyInfo,
        //   attributes [0] IMPLICIT Attributes OPTIONAL
        // }
        
        var csrInfo = Data()
        
        // Version: INTEGER 0
        csrInfo.append(contentsOf: [0x02, 0x01, 0x00])
        
        // Subject: 简化的 DN，只包含 CN
        let cnData = commonName.data(using: .utf8) ?? Data()
        var subject = Data()
        // CN OID: 2.5.4.3
        let cnOID: [UInt8] = [0x06, 0x03, 0x55, 0x04, 0x03]
        var cnValue = Data()
        cnValue.append(contentsOf: cnOID)
        cnValue.append(0x0C) // UTF8String tag
        cnValue.append(UInt8(cnData.count))
        cnValue.append(cnData)
        
        var rdnSequence = Data()
        rdnSequence.append(0x30) // SEQUENCE
        rdnSequence.append(UInt8(cnValue.count))
        rdnSequence.append(cnValue)
        
        var setData = Data()
        setData.append(0x31) // SET
        setData.append(UInt8(rdnSequence.count))
        setData.append(rdnSequence)
        
        subject.append(0x30) // SEQUENCE
        subject.append(UInt8(setData.count))
        subject.append(setData)
        
        csrInfo.append(subject)
        
        // SubjectPublicKeyInfo
        var spki = Data()
        // AlgorithmIdentifier for RSA
        let rsaOID: [UInt8] = [0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01, 0x05, 0x00]
        spki.append(contentsOf: rsaOID)
        
        // BIT STRING containing public key
        var bitString = Data()
        bitString.append(0x00) // unused bits
        
        // Wrap public key in SEQUENCE
        var pubKeySeq = Data()
        // RSA public key = SEQUENCE { modulus INTEGER, exponent INTEGER }
        // For Apple's SecKey, the external representation is already in this format
        pubKeySeq.append(0x30)
        pubKeySeq.append(contentsOf: lengthBytes(publicKeyData.count))
        pubKeySeq.append(publicKeyData)
        
        bitString.append(pubKeySeq)
        
        var bitStringHeader = Data()
        bitStringHeader.append(0x03) // BIT STRING
        bitStringHeader.append(contentsOf: lengthBytes(bitString.count))
        
        spki.append(bitStringHeader)
        spki.append(bitString)
        
        var spkiWrapper = Data()
        spkiWrapper.append(0x30) // SEQUENCE
        spkiWrapper.append(contentsOf: lengthBytes(spki.count))
        spkiWrapper.append(spki)
        
        csrInfo.append(spkiWrapper)
        
        // Attributes (empty context-specific tag)
        csrInfo.append(contentsOf: [0xA0, 0x00])
        
        // Wrap CertificationRequestInfo
        var csrInfoWrapper = Data()
        csrInfoWrapper.append(0x30)
        csrInfoWrapper.append(contentsOf: lengthBytes(csrInfo.count))
        csrInfoWrapper.append(csrInfo)
        
        // Sign the CSR Info with private key
        let algorithm = SecKeyAlgorithm.rsaSignatureMessagePKCS1v15SHA256
        guard SecKeyIsAlgorithmSupported(privateKey, .sign, algorithm) else {
            throw FreeCertificateError.csrGenerationFailed("不支持的签名算法")
        }
        
        var signError: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(privateKey, algorithm, csrInfoWrapper as CFData, &signError) as Data? else {
            throw FreeCertificateError.csrGenerationFailed("签名失败")
        }
        
        // Build complete CSR
        var csr = Data()
        csr.append(csrInfoWrapper)
        
        // SignatureAlgorithm: SHA256 with RSA
        let sha256RsaOID: [UInt8] = [0x30, 0x0D, 0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x0B, 0x05, 0x00]
        csr.append(contentsOf: sha256RsaOID)
        
        // Signature as BIT STRING
        var sigBitString = Data()
        sigBitString.append(0x03) // BIT STRING
        sigBitString.append(contentsOf: lengthBytes(signature.count + 1))
        sigBitString.append(0x00) // unused bits
        sigBitString.append(signature)
        csr.append(sigBitString)
        
        // Wrap in SEQUENCE
        var csrWrapper = Data()
        csrWrapper.append(0x30)
        csrWrapper.append(contentsOf: lengthBytes(csr.count))
        csrWrapper.append(csr)
        
        // Convert to PEM
        let base64CSR = csrWrapper.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        let pemCSR = "-----BEGIN CERTIFICATE REQUEST-----\n\(base64CSR)\n-----END CERTIFICATE REQUEST-----"
        
        return pemCSR
    }
    
    /// 计算 ASN.1 DER 长度字节
    private func lengthBytes(_ length: Int) -> [UInt8] {
        if length < 0x80 {
            return [UInt8(length)]
        } else if length < 0x100 {
            return [0x81, UInt8(length)]
        } else if length < 0x10000 {
            return [0x82, UInt8((length >> 8) & 0xFF), UInt8(length & 0xFF)]
        } else {
            return [0x83, UInt8((length >> 16) & 0xFF), UInt8((length >> 8) & 0xFF), UInt8(length & 0xFF)]
        }
    }
    
    /// 请求开发证书
    private func requestCertificate(csrContent: String) async throws -> Certificate {
        guard let api = developerAPI else {
            throw FreeCertificateError.notAuthenticated
        }
        
        secureLog("[FreeCertificateManager] 请求开发证书...")
        
        // 检查是否有现有证书，如果有则先吊销
        let existingCerts = try await api.listCertificates()
        let devCerts = existingCerts.filter { $0.certificateType == .iosDevelopment }
        
        // 免费账号只能有一个开发证书，如果已存在则需要吊销
        for cert in devCerts {
            if let serialNumber = cert.serialNumber {
                secureLog("[FreeCertificateManager] 吊销现有证书: \(serialNumber)")
                try await api.revokeCertificate(serialNumber: serialNumber)
            }
        }
        
        // 提交新的证书请求
        let certificate = try await api.submitCertificateRequest(csrContent: csrContent)
        
        return certificate
    }
    
    /// 下载描述文件
    private func downloadProfile(appIdId: String) async throws -> ProvisioningProfile {
        guard let api = developerAPI else {
            throw FreeCertificateError.notAuthenticated
        }
        
        secureLog("[FreeCertificateManager] 下载描述文件...")
        
        let profile = try await api.downloadProvisioningProfile(appIdId: appIdId)
        
        return profile
    }
    
    /// 保存证书到钥匙串
    private func saveToKeychain(certificate: Certificate, team: DeveloperTeam) async throws -> String? {
        guard let certContent = certificate.certificateContent,
              let certData = Data(base64Encoded: certContent) else {
            throw FreeCertificateError.certificateDecodeFailed
        }
        
        guard let privateKey = generatedPrivateKey else {
            throw FreeCertificateError.noPrivateKey
        }
        
        secureLog("[FreeCertificateManager] 保存证书到钥匙串...")
        
        // 创建证书对象
        guard let secCert = SecCertificateCreateWithData(nil, certData as CFData) else {
            throw FreeCertificateError.certificateDecodeFailed
        }
        
        // 添加证书到钥匙串
        let certLabel = "iPhone Developer: \(team.name)"
        let addCertQuery: [String: Any] = [
            kSecClass as String: kSecClassCertificate,
            kSecValueRef as String: secCert,
            kSecAttrLabel as String: certLabel
        ]
        
        var status = SecItemAdd(addCertQuery as CFDictionary, nil)
        if status == errSecDuplicateItem {
            // 已存在，更新
            let updateQuery: [String: Any] = [
                kSecClass as String: kSecClassCertificate,
                kSecAttrLabel as String: certLabel
            ]
            let updateAttrs: [String: Any] = [
                kSecValueRef as String: secCert
            ]
            status = SecItemUpdate(updateQuery as CFDictionary, updateAttrs as CFDictionary)
        }
        
        if status != errSecSuccess && status != errSecDuplicateItem {
            throw FreeCertificateError.keychainSaveFailed("证书保存失败: \(status)")
        }
        
        // 添加私钥到钥匙串
        let keyLabel = "iPhone Developer Key: \(team.name)"
        let addKeyQuery: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecValueRef as String: privateKey,
            kSecAttrLabel as String: keyLabel,
            kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
            kSecAttrIsPermanent as String: true
        ]
        
        status = SecItemAdd(addKeyQuery as CFDictionary, nil)
        if status != errSecSuccess && status != errSecDuplicateItem {
            secureLog("[FreeCertificateManager] 私钥保存失败，但可继续: \(status)")
        }
        
        // 保存证书文件到本地
        let certPath = certificatesDirectory.appendingPathComponent("\(certificate.id).cer")
        try certData.write(to: certPath)
        
        secureLog("[FreeCertificateManager] 证书已保存到钥匙串和本地")
        
        return certLabel
    }
    
    /// 保存描述文件到本地
    private func saveProfileToFile(profile: ProvisioningProfile, bundleId: String) throws {
        guard let profileContent = profile.profileContent,
              let profileData = Data(base64Encoded: profileContent) else {
            throw FreeCertificateError.profileSaveFailed("描述文件内容为空")
        }
        
        let profilePath = profilesDirectory.appendingPathComponent("\(bundleId).mobileprovision")
        try profileData.write(to: profilePath)
        
        // 也保存一份以 UUID 命名的
        if let uuid = profile.uuid {
            let uuidPath = profilesDirectory.appendingPathComponent("\(uuid).mobileprovision")
            try profileData.write(to: uuidPath)
        }
        
        secureLog("[FreeCertificateManager] 描述文件已保存: \(profilePath.lastPathComponent)")
    }
    
    // MARK: - 辅助方法
    
    /// 加载已保存的证书
    func loadSavedCertificates() -> [URL] {
        guard let contents = try? FileManager.default.contentsOfDirectory(at: certificatesDirectory, includingPropertiesForKeys: nil) else {
            return []
        }
        return contents.filter { $0.pathExtension == "cer" }
    }
    
    /// 加载已保存的描述文件
    func loadSavedProfiles() -> [URL] {
        guard let contents = try? FileManager.default.contentsOfDirectory(at: profilesDirectory, includingPropertiesForKeys: nil) else {
            return []
        }
        return contents.filter { $0.pathExtension == "mobileprovision" }
    }
    
    /// 清理所有保存的证书和描述文件
    func clearAll() throws {
        try FileManager.default.removeItem(at: certificatesDirectory)
        try FileManager.default.removeItem(at: profilesDirectory)
        
        // 重新创建目录
        try FileManager.default.createDirectory(at: certificatesDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: profilesDirectory, withIntermediateDirectories: true)
    }
}
