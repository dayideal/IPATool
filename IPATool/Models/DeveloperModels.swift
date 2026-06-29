//
//  DeveloperModels.swift
//  IPATool
//
//  ================================================
//  Apple Developer API 数据模型
//  ================================================
//
//  这个文件定义了与 Apple Developer API 相关的所有数据模型：
//  1. DeveloperCredentials - API 密钥凭证
//  2. Certificate - 开发者证书
//  3. ProvisioningProfile - 描述文件
//  4. Device - 注册的设备
//  5. BundleId - 应用标识符
//
//  Apple Developer API 文档：
//  https://developer.apple.com/documentation/appstoreconnectapi
//
//  ================================================

import Foundation

// ============================================================
// MARK: - API 凭证模型
// ============================================================

/// Apple Developer API 凭证
///
/// 用于访问 App Store Connect API 的凭证信息
/// 需要在 App Store Connect 中创建 API 密钥获取
///
/// 获取方式：
/// 1. 登录 App Store Connect
/// 2. 进入 "用户和访问" -> "密钥"
/// 3. 创建新的 API 密钥，选择适当的角色
/// 4. 下载 .p8 私钥文件（只能下载一次）
/// 5. 记录 Issuer ID 和 Key ID
struct DeveloperCredentials: Identifiable, Codable, Hashable {
    
    // ========================================
    // MARK: 基本信息
    // ========================================
    
    /// 唯一标识符
    let id: UUID
    
    /// 凭证名称（用户自定义，便于识别）
    var name: String
    
    /// Issuer ID
    /// 在 App Store Connect 的 "密钥" 页面顶部可以找到
    /// 格式：xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
    var issuerId: String
    
    /// Key ID
    /// 创建 API 密钥时生成的 10 位字符串
    /// 格式：XXXXXXXXXX
    var keyId: String
    
    /// 私钥内容（.p8 文件内容）
    /// 包含 BEGIN/END PRIVATE KEY 标记的完整内容
    /// 存储在 Keychain 中，此处可能为空
    var privateKey: String?
    
    /// 团队 ID（可选）
    /// 如果有多个团队，可以指定默认团队
    var teamId: String?
    
    // ========================================
    // MARK: 状态信息
    // ========================================
    
    /// 是否有效
    var isValid: Bool
    
    /// 创建时间
    let createdAt: Date
    
    /// 最后使用时间
    var lastUsedAt: Date?
    
    // ========================================
    // MARK: 初始化方法
    // ========================================
    
    init(
        id: UUID = UUID(),
        name: String,
        issuerId: String,
        keyId: String,
        privateKey: String? = nil,
        teamId: String? = nil,
        isValid: Bool = true,
        createdAt: Date = Date(),
        lastUsedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.issuerId = issuerId
        self.keyId = keyId
        self.privateKey = privateKey
        self.teamId = teamId
        self.isValid = isValid
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
    }
    
    // ========================================
    // MARK: 计算属性
    // ========================================
    
    /// 用于显示的简短 Key ID
    var shortKeyId: String {
        String(keyId.prefix(4)) + "..." + String(keyId.suffix(2))
    }
    
    /// 检查是否有完整的凭证信息
    var hasCompleteCredentials: Bool {
        !issuerId.isEmpty && !keyId.isEmpty && privateKey != nil && !privateKey!.isEmpty
    }
}

// ============================================================
// MARK: - 证书模型
// ============================================================

/// 开发者证书类型
enum CertificateType: String, Codable, CaseIterable, Identifiable {
    case development = "DEVELOPMENT"
    case distribution = "DISTRIBUTION"
    case iosDevelopment = "IOS_DEVELOPMENT"
    case iosDistribution = "IOS_DISTRIBUTION"
    case macDistribution = "MAC_APP_DISTRIBUTION"
    case macInstaller = "MAC_INSTALLER_DISTRIBUTION"
    case developerIdApplication = "DEVELOPER_ID_APPLICATION"
    case developerIdInstaller = "DEVELOPER_ID_INSTALLER"
    
    var id: String { rawValue }
    
    /// 中文名称
    var displayName: String {
        switch self {
        case .development:
            return "开发证书"
        case .distribution:
            return "发布证书"
        case .iosDevelopment:
            return "iOS 开发证书"
        case .iosDistribution:
            return "iOS 发布证书"
        case .macDistribution:
            return "Mac App 发布证书"
        case .macInstaller:
            return "Mac 安装器发布证书"
        case .developerIdApplication:
            return "Developer ID 应用证书"
        case .developerIdInstaller:
            return "Developer ID 安装器证书"
        }
    }
    
    /// 是否为开发证书
    var isDevelopment: Bool {
        switch self {
        case .development, .iosDevelopment:
            return true
        default:
            return false
        }
    }
}

/// 开发者证书
///
/// 表示从 Apple Developer Portal 获取的证书信息
struct Certificate: Identifiable, Codable, Hashable {
    
    // ========================================
    // MARK: API 返回的字段
    // ========================================
    
    /// 证书 ID（API 返回的唯一标识）
    let id: String
    
    /// 证书名称
    var name: String
    
    /// 证书类型
    var certificateType: CertificateType
    
    /// 证书内容（Base64 编码的 .cer 文件）
    var certificateContent: String?
    
    /// 证书序列号
    var serialNumber: String?
    
    /// 显示名称
    var displayName: String?
    
    /// 创建时间
    var createdDate: Date?
    
    /// 过期时间
    var expirationDate: Date?
    
    /// 证书平台
    var platform: String?
    
    // ========================================
    // MARK: 本地扩展字段
    // ========================================
    
    /// 关联的私钥（本地存储）
    var privateKeyData: Data?
    
    /// P12 文件密码（如果已导出）
    var p12Password: String?
    
    // ========================================
    // MARK: 计算属性
    // ========================================
    
    /// 是否已过期
    var isExpired: Bool {
        guard let expDate = expirationDate else { return false }
        return expDate < Date()
    }
    
    /// 剩余有效天数
    var daysUntilExpiration: Int? {
        guard let expDate = expirationDate else { return nil }
        let calendar = Calendar.current
        let components = calendar.dateComponents([.day], from: Date(), to: expDate)
        return components.day
    }
    
    /// 状态描述
    var statusDescription: String {
        if isExpired {
            return "已过期"
        }
        if let days = daysUntilExpiration {
            if days <= 30 {
                return "即将过期（\(days)天）"
            }
            return "有效"
        }
        return "未知"
    }
    
    /// 格式化的过期日期
    var formattedExpirationDate: String {
        guard let date = expirationDate else { return "未知" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

// ============================================================
// MARK: - 描述文件模型
// ============================================================

/// 描述文件类型
enum ProfileType: String, Codable, CaseIterable, Identifiable {
    case iosDevelopment = "IOS_APP_DEVELOPMENT"
    case iosAdHoc = "IOS_APP_ADHOC"
    case iosAppStore = "IOS_APP_STORE"
    case iosInHouse = "IOS_APP_INHOUSE"
    case macDevelopment = "MAC_APP_DEVELOPMENT"
    case macAppStore = "MAC_APP_STORE"
    case macDirect = "MAC_APP_DIRECT"
    case tvOSDevelopment = "TVOS_APP_DEVELOPMENT"
    case tvOSAdHoc = "TVOS_APP_ADHOC"
    case tvOSAppStore = "TVOS_APP_STORE"
    
    var id: String { rawValue }
    
    /// 中文名称
    var displayName: String {
        switch self {
        case .iosDevelopment:
            return "iOS 开发"
        case .iosAdHoc:
            return "iOS Ad Hoc"
        case .iosAppStore:
            return "iOS App Store"
        case .iosInHouse:
            return "iOS 企业内部"
        case .macDevelopment:
            return "Mac 开发"
        case .macAppStore:
            return "Mac App Store"
        case .macDirect:
            return "Mac Developer ID"
        case .tvOSDevelopment:
            return "tvOS 开发"
        case .tvOSAdHoc:
            return "tvOS Ad Hoc"
        case .tvOSAppStore:
            return "tvOS App Store"
        }
    }
    
    /// 是否为开发类型
    var isDevelopment: Bool {
        switch self {
        case .iosDevelopment, .macDevelopment, .tvOSDevelopment:
            return true
        default:
            return false
        }
    }
    
    /// 是否支持 Ad Hoc 分发
    var isAdHoc: Bool {
        switch self {
        case .iosAdHoc, .tvOSAdHoc:
            return true
        default:
            return false
        }
    }
}

/// 描述文件状态
enum ProfileState: String, Codable {
    case active = "ACTIVE"
    case invalid = "INVALID"
    case expired = "EXPIRED"
    
    /// 中文名称
    var displayName: String {
        switch self {
        case .active:
            return "有效"
        case .invalid:
            return "无效"
        case .expired:
            return "已过期"
        }
    }
}

/// 描述文件（Provisioning Profile）
///
/// 表示从 Apple Developer Portal 获取的描述文件信息
struct ProvisioningProfile: Identifiable, Codable, Hashable {
    
    // ========================================
    // MARK: API 返回的字段
    // ========================================
    
    /// 描述文件 ID
    let id: String
    
    /// 描述文件名称
    var name: String
    
    /// 描述文件类型
    var profileType: ProfileType
    
    /// 描述文件状态
    var profileState: ProfileState
    
    /// 描述文件内容（Base64 编码的 .mobileprovision 文件）
    var profileContent: String?
    
    /// 创建时间
    var createdDate: Date?
    
    /// 过期时间
    var expirationDate: Date?
    
    /// UUID（用于签名匹配）
    var uuid: String?
    
    /// 平台
    var platform: String?
    
    // ========================================
    // MARK: 关联信息
    // ========================================
    
    /// 关联的 Bundle ID
    var bundleIdId: String?
    
    /// 关联的证书 ID 列表
    var certificateIds: [String]?
    
    /// 关联的设备 ID 列表
    var deviceIds: [String]?
    
    // ========================================
    // MARK: 计算属性
    // ========================================
    
    /// 是否已过期
    var isExpired: Bool {
        profileState == .expired || (expirationDate.map { $0 < Date() } ?? false)
    }
    
    /// 是否有效
    var isValid: Bool {
        profileState == .active && !isExpired
    }
    
    /// 剩余有效天数
    var daysUntilExpiration: Int? {
        guard let expDate = expirationDate else { return nil }
        let calendar = Calendar.current
        let components = calendar.dateComponents([.day], from: Date(), to: expDate)
        return components.day
    }
    
    /// 格式化的过期日期
    var formattedExpirationDate: String {
        guard let date = expirationDate else { return "未知" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}

// ============================================================
// MARK: - 设备模型
// ============================================================

/// 设备类别
enum DeviceClass: String, Codable, CaseIterable, Identifiable {
    case iPhone = "IPHONE"
    case iPad = "IPAD"
    case iPod = "IPOD"
    case appleTV = "APPLE_TV"
    case appleWatch = "APPLE_WATCH"
    case mac = "MAC"
    
    var id: String { rawValue }
    
    /// 中文名称
    var displayName: String {
        switch self {
        case .iPhone: return "iPhone"
        case .iPad: return "iPad"
        case .iPod: return "iPod"
        case .appleTV: return "Apple TV"
        case .appleWatch: return "Apple Watch"
        case .mac: return "Mac"
        }
    }
    
    /// 图标名称
    var iconName: String {
        switch self {
        case .iPhone: return "iphone"
        case .iPad: return "ipad"
        case .iPod: return "ipod"
        case .appleTV: return "appletv"
        case .appleWatch: return "applewatch"
        case .mac: return "laptopcomputer"
        }
    }
}

/// 设备状态
enum DeviceStatus: String, Codable {
    case enabled = "ENABLED"
    case disabled = "DISABLED"
    case processing = "PROCESSING"
    
    /// 中文名称
    var displayName: String {
        switch self {
        case .enabled: return "已启用"
        case .disabled: return "已禁用"
        case .processing: return "处理中"
        }
    }
}

/// 注册的设备
///
/// 表示在 Apple Developer Portal 注册的设备信息
struct Device: Identifiable, Codable, Hashable {
    
    // ========================================
    // MARK: API 返回的字段
    // ========================================
    
    /// 设备 ID
    let id: String
    
    /// 设备名称
    var name: String
    
    /// 设备 UDID
    var udid: String
    
    /// 设备类别
    var deviceClass: DeviceClass
    
    /// 设备状态
    var status: DeviceStatus
    
    /// 设备型号
    var model: String?
    
    /// 平台
    var platform: String?
    
    /// 添加时间
    var addedDate: Date?
    
    // ========================================
    // MARK: 计算属性
    // ========================================
    
    /// 是否启用
    var isEnabled: Bool {
        status == .enabled
    }
    
    /// 格式化的 UDID（显示部分字符）
    var maskedUDID: String {
        guard udid.count > 8 else { return udid }
        let prefix = String(udid.prefix(4))
        let suffix = String(udid.suffix(4))
        return "\(prefix)...\(suffix)"
    }
    
    /// 完整显示信息
    var displayInfo: String {
        var info = name
        if let model = model, !model.isEmpty {
            info += " (\(model))"
        }
        return info
    }
}

// ============================================================
// MARK: - Bundle ID 模型
// ============================================================

/// Bundle ID 能力类型
enum BundleIdCapabilityType: String, Codable, CaseIterable {
    case accessWifiInformation = "ACCESS_WIFI_INFORMATION"
    case appGroups = "APP_GROUPS"
    case applePay = "APPLE_PAY"
    case associatedDomains = "ASSOCIATED_DOMAINS"
    case autofillCredentialProvider = "AUTOFILL_CREDENTIAL_PROVIDER"
    case classKit = "CLASSKIT"
    case dataProtection = "DATA_PROTECTION"
    case gameCenter = "GAME_CENTER"
    case healthKit = "HEALTHKIT"
    case homeKit = "HOMEKIT"
    case hotspot = "HOT_SPOT"
    case iCloud = "ICLOUD"
    case inAppPurchase = "IN_APP_PURCHASE"
    case interAppAudio = "INTER_APP_AUDIO"
    case maps = "MAPS"
    case multipath = "MULTIPATH"
    case networkExtensions = "NETWORK_EXTENSIONS"
    case nfcTagReading = "NFC_TAG_READING"
    case personalVPN = "PERSONAL_VPN"
    case pushNotifications = "PUSH_NOTIFICATIONS"
    case siriKit = "SIRIKIT"
    case systemExtensionInstall = "SYSTEM_EXTENSION_INSTALL"
    case userManagement = "USER_MANAGEMENT"
    case wallet = "WALLET"
    case wirelessAccessoryConfiguration = "WIRELESS_ACCESSORY_CONFIGURATION"
    
    /// 中文名称
    var displayName: String {
        switch self {
        case .accessWifiInformation: return "访问 WiFi 信息"
        case .appGroups: return "App Groups"
        case .applePay: return "Apple Pay"
        case .associatedDomains: return "关联域名"
        case .autofillCredentialProvider: return "自动填充凭证"
        case .classKit: return "ClassKit"
        case .dataProtection: return "数据保护"
        case .gameCenter: return "Game Center"
        case .healthKit: return "HealthKit"
        case .homeKit: return "HomeKit"
        case .hotspot: return "热点"
        case .iCloud: return "iCloud"
        case .inAppPurchase: return "应用内购买"
        case .interAppAudio: return "应用间音频"
        case .maps: return "地图"
        case .multipath: return "多路径"
        case .networkExtensions: return "网络扩展"
        case .nfcTagReading: return "NFC 标签读取"
        case .personalVPN: return "个人 VPN"
        case .pushNotifications: return "推送通知"
        case .siriKit: return "SiriKit"
        case .systemExtensionInstall: return "系统扩展安装"
        case .userManagement: return "用户管理"
        case .wallet: return "Wallet"
        case .wirelessAccessoryConfiguration: return "无线配件配置"
        }
    }
}

/// Bundle ID 平台
enum BundleIdPlatform: String, Codable, CaseIterable {
    case iOS = "IOS"
    case macOS = "MAC_OS"
    case universal = "UNIVERSAL"
    
    var displayName: String {
        switch self {
        case .iOS: return "iOS"
        case .macOS: return "macOS"
        case .universal: return "通用"
        }
    }
}

/// Bundle ID
///
/// 表示在 Apple Developer Portal 注册的应用标识符
struct BundleId: Identifiable, Codable, Hashable {
    
    // ========================================
    // MARK: API 返回的字段
    // ========================================
    
    /// Bundle ID 资源 ID
    let id: String
    
    /// Bundle ID 标识符（如 com.example.app）
    var identifier: String
    
    /// 名称
    var name: String
    
    /// 平台
    var platform: BundleIdPlatform
    
    /// 种子 ID（Team ID 前缀）
    var seedId: String?
    
    // ========================================
    // MARK: 能力列表
    // ========================================
    
    /// 已启用的能力列表
    var capabilities: [BundleIdCapabilityType]?
    
    // ========================================
    // MARK: 计算属性
    // ========================================
    
    /// 完整的 App ID（包含 Team ID 前缀）
    var fullAppId: String {
        if let seed = seedId {
            return "\(seed).\(identifier)"
        }
        return identifier
    }
    
    /// 是否为通配符 Bundle ID
    var isWildcard: Bool {
        identifier.hasSuffix("*") || identifier.contains("*")
    }
}

// ============================================================
// MARK: - API 响应包装
// ============================================================

/// API 响应中的链接信息
struct APILinks: Codable {
    let `self`: String?
    let first: String?
    let next: String?
    let related: String?
}

/// API 响应中的分页信息
struct APIPaging: Codable {
    let total: Int
    let limit: Int
}

/// API 响应中的资源数据
struct APIResourceData<T: Codable>: Codable {
    let id: String
    let type: String
    let attributes: T?
    let relationships: [String: APIRelationship]?
}

/// API 响应中的关系
struct APIRelationship: Codable {
    let data: APIRelationshipData?
    let links: APILinks?
    
    struct APIRelationshipData: Codable {
        let id: String
        let type: String
    }
}

/// 通用 API 响应
struct APIResponse<T: Codable>: Codable {
    let data: [APIResourceData<T>]?
    let links: APILinks?
    let meta: APIPaging?
}

/// 单个资源的 API 响应
struct APISingleResponse<T: Codable>: Codable {
    let data: APIResourceData<T>
    let links: APILinks?
}

// ============================================================
// MARK: - API 错误响应
// ============================================================

/// API 错误信息
struct APIError: Codable {
    let id: String?
    let status: String
    let code: String
    let title: String
    let detail: String?
    let source: APIErrorSource?
    
    struct APIErrorSource: Codable {
        let pointer: String?
        let parameter: String?
    }
}

/// API 错误响应
struct APIErrorResponse: Codable {
    let errors: [APIError]
}

// ============================================================
// MARK: - 开发者 API 错误枚举
// ============================================================

/// Apple Developer API 错误类型
enum DeveloperAPIError: Error, LocalizedError {
    case invalidCredentials
    case tokenExpired
    case tokenGenerationFailed(String)
    case networkError(Error)
    case invalidResponse
    case apiError(String, String) // code, message
    case notFound(String)
    case forbidden(String)
    case rateLimited
    case serverError(Int)
    case unknownError(String)
    
    var errorDescription: String? {
        switch self {
        case .invalidCredentials:
            return "API 凭证无效"
        case .tokenExpired:
            return "JWT 令牌已过期"
        case .tokenGenerationFailed(let reason):
            return "生成 JWT 令牌失败: \(reason)"
        case .networkError(let error):
            return "网络错误: \(error.localizedDescription)"
        case .invalidResponse:
            return "无效的 API 响应"
        case .apiError(let code, let message):
            return "API 错误 [\(code)]: \(message)"
        case .notFound(let resource):
            return "未找到资源: \(resource)"
        case .forbidden(let reason):
            return "访问被拒绝: \(reason)"
        case .rateLimited:
            return "请求频率超限，请稍后重试"
        case .serverError(let status):
            return "服务器错误 (HTTP \(status))"
        case .unknownError(let message):
            return message
        }
    }
}
