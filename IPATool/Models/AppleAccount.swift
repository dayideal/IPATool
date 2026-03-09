//
//  AppleAccount.swift
//  IPATool
//
//  ================================================
//  Apple ID 账号模型
//  ================================================
//  
//  这个文件定义了与 Apple ID 账号相关的所有数据模型：
//  1. AppleAccount - 账号基本信息
//  2. Storefront - App Store 地区/国家
//  3. LoginResult - 登录结果
//  4. AccountError - 账号相关错误
//
//  ================================================

import Foundation
import SwiftUI

// ============================================================
// MARK: - Apple ID 账号模型
// ============================================================
// 存储一个 Apple ID 账号的所有相关信息
// 遵循多个协议：
// - Identifiable: 可以用 id 唯一标识，在 ForEach 中使用
// - Codable: 可以序列化/反序列化，用于持久化存储
// - Hashable: 可以作为字典的 key 或放入 Set 中

struct AppleAccount: Identifiable, Hashable {
    
    // ========================================
    // MARK: 基本信息
    // ========================================
    
    /// 账号唯一标识符
    /// 使用 UUID 保证每个账号都有唯一的 ID
    let id: UUID
    
    /// Apple ID 邮箱地址
    /// 例如: "example@icloud.com"
    var email: String
    
    /// App Store 地区
    /// 决定了可以下载哪个区的应用
    var storefront: Storefront
    
    /// 显示名称（可选）
    /// 用户的昵称，从 Apple 服务器获取
    var displayName: String?
    
    /// 是否已登录
    /// true 表示当前凭证有效，可以下载应用
    var isLoggedIn: Bool
    
    /// 上次登录时间
    /// 用于显示账号最后活跃时间
    var lastLoginDate: Date?
    
    // ========================================
    // MARK: Apple 账户信息
    // ========================================
    // 这些字段从认证响应中提取
    
    /// Apple ID（从 accountInfo/appleId 获取）
    /// 这是 Apple 内部使用的 ID，可能与邮箱不同
    var appleId: String?
    
    /// 用户名字（从 accountInfo/address/firstName 获取）
    var firstName: String?
    
    /// 用户姓氏（从 accountInfo/address/lastName 获取）
    var lastName: String?
    
    // ========================================
    // MARK: 认证令牌（敏感信息）
    // ========================================
    // 这些令牌用于与 Apple 服务器通信
    // 注意：实际密码存储在系统钥匙串中，不在这里保存
    
    /// 认证令牌
    /// 登录成功后从 Apple 服务器获取
    var authToken: String?
    
    /// 密码令牌
    /// 用于某些 API 请求的认证
    var passwordToken: String?
    
    /// 目录服务 ID
    /// Apple 内部用于标识用户的 ID
    var directoryServicesID: String?
    
    // ========================================
    // MARK: Cookie 管理
    // ========================================
    
    /// 账户关联的 Cookie
    /// 用于保持登录状态
    var cookies: [Cookie]
    
    // ========================================
    // MARK: Apple Pod 服务器
    // ========================================
    
    /// Apple 返回的 pod 值（影响后续请求使用的主机名）
    /// 用于购买和下载请求使用正确的 Apple 服务器
    var pod: String?
    
    // ========================================
    // MARK: 设备标识
    // ========================================
    
    /// 账户绑定的设备 GUID
    /// 每个账户使用固定的 GUID，确保所有请求一致
    /// 在账户创建时生成，之后保持不变
    var deviceGUID: String
    
    // ========================================
    // MARK: 应用数据
    // ========================================
    
    /// 已购买应用的 Bundle ID 列表
    /// 例如: ["com.apple.Safari", "com.tencent.xin"]
    /// 用于检查某个应用是否已购买
    var purchasedApps: [String]
    
    // ========================================
    // MARK: 初始化方法
    // ========================================
    
    /// 创建新的 Apple 账号
    /// - Parameters:
    ///   - id: 唯一标识符，默认自动生成
    ///   - email: Apple ID 邮箱地址
    ///   - storefront: App Store 地区，默认中国
    ///   - displayName: 显示名称（可选）
    ///   - isLoggedIn: 是否已登录，默认 false
    ///   - cookies: Cookie 列表，默认空
    ///   - purchasedApps: 已购应用列表，默认空
    ///   - deviceGUID: 设备 GUID，默认自动生成
    init(
        id: UUID = UUID(),
        email: String,
        storefront: Storefront = .china,
        displayName: String? = nil,
        isLoggedIn: Bool = false,
        cookies: [Cookie] = [],
        purchasedApps: [String] = [],
        deviceGUID: String? = nil
    ) {
        self.id = id
        self.email = email
        self.storefront = storefront
        self.displayName = displayName
        self.isLoggedIn = isLoggedIn
        self.cookies = cookies
        self.purchasedApps = purchasedApps
        // 如果没有提供 GUID，则使用系统 MAC 地址（或缓存的值）
        self.deviceGUID = deviceGUID ?? DeviceIdentifier.getOrCreate()
    }
    
    // ========================================
    // MARK: 计算属性
    // ========================================
    
    /// 用于显示的邮箱地址
    /// 如果有姓名，显示"姓名 (邮箱)"
    /// 否则如果有昵称，显示"昵称 (邮箱)"
    /// 否则只显示邮箱
    var displayEmail: String {
        // 优先使用 firstName + lastName
        if let first = firstName, !first.isEmpty {
            let last = lastName ?? ""
            let fullName = last.isEmpty ? first : "\(first) \(last)"
            return "\(fullName) (\(email))"
        }
        
        // 其次使用 displayName
        if let name = displayName, !name.isEmpty {
            return "\(name) (\(email))"
        }
        
        return email
    }
    
    /// 完整姓名
    var fullName: String? {
        guard let first = firstName, !first.isEmpty else { return displayName }
        let last = lastName ?? ""
        return last.isEmpty ? first : "\(first) \(last)"
    }
    
    /// 地区对应的国旗 emoji
    /// 例如：中国显示 🇨🇳，美国显示 🇺🇸
    var regionFlag: String {
        storefront.flag
    }
}

// ============================================================
// MARK: - AppleAccount Codable 实现
// ============================================================

extension AppleAccount: Codable {
    
    enum CodingKeys: String, CodingKey {
        case id
        case email
        case storefront
        case displayName
        case isLoggedIn
        case lastLoginDate
        case appleId
        case firstName
        case lastName
        case authToken
        case passwordToken
        case directoryServicesID
        case cookies
        case purchasedApps
        case deviceGUID
        case pod
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        
        id = try container.decode(UUID.self, forKey: .id)
        email = try container.decode(String.self, forKey: .email)
        storefront = try container.decode(Storefront.self, forKey: .storefront)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName)
        isLoggedIn = try container.decode(Bool.self, forKey: .isLoggedIn)
        lastLoginDate = try container.decodeIfPresent(Date.self, forKey: .lastLoginDate)
        appleId = try container.decodeIfPresent(String.self, forKey: .appleId)
        firstName = try container.decodeIfPresent(String.self, forKey: .firstName)
        lastName = try container.decodeIfPresent(String.self, forKey: .lastName)
        authToken = try container.decodeIfPresent(String.self, forKey: .authToken)
        passwordToken = try container.decodeIfPresent(String.self, forKey: .passwordToken)
        directoryServicesID = try container.decodeIfPresent(String.self, forKey: .directoryServicesID)
        
        // 使用默认值处理缺失的字段（向后兼容旧版本数据）
        cookies = try container.decodeIfPresent([Cookie].self, forKey: .cookies) ?? []
        purchasedApps = try container.decodeIfPresent([String].self, forKey: .purchasedApps) ?? []
        // 如果没有保存的 GUID，使用系统 MAC 地址（向后兼容旧版本数据）
        deviceGUID = try container.decodeIfPresent(String.self, forKey: .deviceGUID) ?? DeviceIdentifier.getOrCreate()
        pod = try container.decodeIfPresent(String.self, forKey: .pod)
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        
        try container.encode(id, forKey: .id)
        try container.encode(email, forKey: .email)
        try container.encode(storefront, forKey: .storefront)
        try container.encodeIfPresent(displayName, forKey: .displayName)
        try container.encode(isLoggedIn, forKey: .isLoggedIn)
        try container.encodeIfPresent(lastLoginDate, forKey: .lastLoginDate)
        try container.encodeIfPresent(appleId, forKey: .appleId)
        try container.encodeIfPresent(firstName, forKey: .firstName)
        try container.encodeIfPresent(lastName, forKey: .lastName)
        try container.encodeIfPresent(authToken, forKey: .authToken)
        try container.encodeIfPresent(passwordToken, forKey: .passwordToken)
        try container.encodeIfPresent(directoryServicesID, forKey: .directoryServicesID)
        try container.encode(cookies, forKey: .cookies)
        try container.encode(purchasedApps, forKey: .purchasedApps)
        try container.encode(deviceGUID, forKey: .deviceGUID)
        try container.encodeIfPresent(pod, forKey: .pod)
    }
}

// ============================================================
// MARK: - App Store 地区枚举
// ============================================================
// 定义所有支持的 App Store 地区
// 每个地区有不同的应用库和价格

enum Storefront: String, Codable, CaseIterable, Identifiable {
    
    // ========================================
    // 支持的地区列表
    // ========================================
    // rawValue 是地区的 ISO 3166-1 alpha-3 代码
    
    case china = "CHN"       // 中国大陆
    case usa = "USA"         // 美国
    case japan = "JPN"       // 日本
    case hongkong = "HKG"    // 中国香港
    case taiwan = "TWN"      // 中国台湾
    case uk = "GBR"          // 英国
    case germany = "DEU"     // 德国
    case france = "FRA"      // 法国
    case australia = "AUS"   // 澳大利亚
    case canada = "CAN"      // 加拿大
    case korea = "KOR"       // 韩国
    case russia = "RUS"      // 俄罗斯
    case singapore = "SGP"   // 新加坡
    case newZealand = "NZL"  // 新西兰
    case india = "IND"       // 印度
    case brazil = "BRA"      // 巴西
    case mexico = "MEX"      // 墨西哥
    case turkey = "TUR"      // 土耳其
    
    /// 用于 Identifiable 协议
    var id: String { rawValue }
    
    // ========================================
    // MARK: 地区中文名称
    // ========================================
    
    /// 地区的中文名称，用于 UI 显示
    var name: String {
        switch self {
        case .china: return "中国大陆"
        case .usa: return "美国"
        case .japan: return "日本"
        case .hongkong: return "中国香港"
        case .taiwan: return "中国台湾"
        case .uk: return "英国"
        case .germany: return "德国"
        case .france: return "法国"
        case .australia: return "澳大利亚"
        case .canada: return "加拿大"
        case .korea: return "韩国"
        case .russia: return "俄罗斯"
        case .singapore: return "新加坡"
        case .newZealand: return "新西兰"
        case .india: return "印度"
        case .brazil: return "巴西"
        case .mexico: return "墨西哥"
        case .turkey: return "土耳其"
        }
    }
    
    // ========================================
    // MARK: 国旗 emoji
    // ========================================
    
    /// 地区对应的国旗 emoji
    var flag: String {
        switch self {
        case .china: return "🇨🇳"
        case .usa: return "🇺🇸"
        case .japan: return "🇯🇵"
        case .hongkong: return "🇭🇰"
        case .taiwan: return "🇹🇼"
        case .uk: return "🇬🇧"
        case .germany: return "🇩🇪"
        case .france: return "🇫🇷"
        case .australia: return "🇦🇺"
        case .canada: return "🇨🇦"
        case .korea: return "🇰🇷"
        case .russia: return "🇷🇺"
        case .singapore: return "🇸🇬"
        case .newZealand: return "🇳🇿"
        case .india: return "🇮🇳"
        case .brazil: return "🇧🇷"
        case .mexico: return "🇲🇽"
        case .turkey: return "🇹🇷"
        }
    }
    
    // ========================================
    // MARK: App Store Storefront ID
    // ========================================
    
    /// Apple 内部使用的 Storefront ID
    /// 用于 API 请求时指定地区
    /// 这些 ID 是 Apple 分配的固定值
    var storefrontID: String {
        switch self {
        case .china: return "143465"     // 中国区 ID
        case .usa: return "143441"       // 美国区 ID
        case .japan: return "143462"     // 日本区 ID
        case .hongkong: return "143463"  // 香港区 ID
        case .taiwan: return "143470"    // 台湾区 ID
        case .uk: return "143444"        // 英国区 ID
        case .germany: return "143443"   // 德国区 ID
        case .france: return "143442"    // 法国区 ID
        case .australia: return "143460" // 澳大利亚区 ID
        case .canada: return "143455"    // 加拿大区 ID
        case .korea: return "143466"     // 韩国区 ID
        case .russia: return "143469"    // 俄罗斯区 ID
        case .singapore: return "143464" // 新加坡区 ID
        case .newZealand: return "143461"// 新西兰区 ID
        case .india: return "143467"     // 印度区 ID
        case .brazil: return "143503"    // 巴西区 ID
        case .mexico: return "143468"    // 墨西哥区 ID
        case .turkey: return "143480"    // 土耳其区 ID
        }
    }
    
    // ========================================
    // MARK: 语言代码
    // ========================================
    
    /// 地区对应的语言代码
    /// 用于 API 请求时指定返回结果的语言
    var languageCode: String {
        switch self {
        case .china: return "zh-CN"      // 简体中文
        case .usa: return "en-US"        // 美式英语
        case .japan: return "ja-JP"      // 日语
        case .hongkong: return "zh-HK"   // 繁体中文（香港）
        case .taiwan: return "zh-TW"     // 繁体中文（台湾）
        case .uk: return "en-GB"         // 英式英语
        case .germany: return "de-DE"    // 德语
        case .france: return "fr-FR"     // 法语
        case .australia: return "en-AU"  // 澳大利亚英语
        case .canada: return "en-CA"     // 加拿大英语
        case .korea: return "ko-KR"      // 韩语
        case .russia: return "ru-RU"     // 俄语
        case .singapore: return "en-SG"  // 新加坡英语
        case .newZealand: return "en-NZ" // 新西兰英语
        case .india: return "en-IN"      // 印度英语
        case .brazil: return "pt-BR"     // 巴西葡萄牙语
        case .mexico: return "es-MX"     // 墨西哥西班牙语
        case .turkey: return "tr-TR"     // 土耳其语
        }
    }
    
    // ========================================
    // MARK: ISO Alpha-2 代码
    // ========================================
    
    /// 地区的 ISO 3166-1 alpha-2 代码（两字母小写）
    /// 用于 Apple RSS Feed API 请求
    var countryCode: String {
        switch self {
        case .china: return "cn"
        case .usa: return "us"
        case .japan: return "jp"
        case .hongkong: return "hk"
        case .taiwan: return "tw"
        case .uk: return "gb"
        case .germany: return "de"
        case .france: return "fr"
        case .australia: return "au"
        case .canada: return "ca"
        case .korea: return "kr"
        case .russia: return "ru"
        case .singapore: return "sg"
        case .newZealand: return "nz"
        case .india: return "in"
        case .brazil: return "br"
        case .mexico: return "mx"
        case .turkey: return "tr"
        }
    }
    
    // ========================================
    // MARK: 常用地区
    // ========================================
    
    /// 常用地区列表
    /// 在 UI 中优先显示这些地区，方便用户快速选择
    static var popularRegions: [Storefront] {
        [.china, .usa, .japan, .hongkong, .taiwan, .korea, .singapore]
    }
}

// ============================================================
// MARK: - 登录凭证
// ============================================================
// 用于登录时传递用户输入的凭证

struct LoginCredentials {
    /// Apple ID 邮箱
    let email: String
    
    /// 密码
    let password: String
    
    /// 双重认证验证码（可选）
    /// 如果账号开启了双重认证，需要输入6位验证码
    var twoFactorCode: String?
}

// ============================================================
// MARK: - 登录凭证结构
// ============================================================
// 注意：LoginResult 和 AccountError 定义在 AppStoreAPI.swift 中