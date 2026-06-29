//
//  KeychainHelper.swift
//  IPATool
//
//  Keychain 安全存储助手
//  ====================
//  这个文件提供了与 macOS Keychain（钥匙串）交互的便捷方法
//  
//  什么是 Keychain？
//  Keychain 是 macOS/iOS 提供的安全存储系统，用于保存敏感信息
//  比如密码、密钥、证书等。它由操作系统加密保护，即使应用被删除
//  数据也会保留（除非用户手动清除）
//
//  主要功能：
//  1. 密码管理 - 保存、读取、更新、删除密码
//  2. Token 管理 - 管理各种认证令牌
//  3. 安全数据存储 - 存储任意二进制数据
//  4. Codable 对象存储 - 存储可序列化的 Swift 对象
//
//  为什么使用 Keychain 而不是 UserDefaults？
//  - UserDefaults 存储的数据是明文的，不安全
//  - Keychain 数据被系统加密，只有授权的应用可以访问
//  - 即使设备越狱，Keychain 数据也有一定保护
//
//  技术要点：
//  - 使用 Security 框架的 SecItem* 系列函数
//  - 使用 kSecClass* 常量指定存储项的类型
//  - 使用 kSecAttr* 常量设置项目属性
//

import Foundation      // 基础框架
import Security        // 安全框架，提供 Keychain API

// ============================================================================
// MARK: - KeychainHelper 主类
// ============================================================================

/// Keychain 安全存储助手类
/// 
/// 提供简单易用的 API 来操作 macOS Keychain
/// 使用单例模式确保全局只有一个实例
///
/// 使用示例：
/// ```swift
/// // 保存密码
/// try KeychainHelper.shared.savePassword("myPassword123", for: "user@example.com")
/// 
/// // 读取密码
/// let password = try KeychainHelper.shared.getPassword(for: "user@example.com")
/// ```
class KeychainHelper {
    
    // ========================================================================
    // MARK: - 单例模式
    // ========================================================================
    
    /// 共享实例
    /// 使用 static let 确保线程安全的懒加载单例
    static let shared = KeychainHelper()
    
    /// 服务名称
    /// 用于在 Keychain 中标识本应用的数据
    /// 通常使用应用的 Bundle ID 或类似的唯一标识
    private let serviceName = "com.ipatool.app"
    
    /// 私有初始化方法
    /// 防止外部创建新的实例
    private init() {}
    
    // ========================================================================
    // MARK: - 密码管理 (Password Management)
    // ========================================================================
    
    /// 保存密码
    /// 
    /// 将密码安全地保存到 Keychain 中
    /// 如果已存在相同账号的密码，会先删除再保存
    ///
    /// - Parameters:
    ///   - password: 要保存的密码
    ///   - account: 账号标识（如邮箱地址）
    /// - Throws: 保存失败时抛出 KeychainError
    func savePassword(_ password: String, for account: String) throws {
        
        // 将密码字符串转换为 Data
        // UTF-8 编码可以正确处理各种字符
        guard let passwordData = password.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        
        // 先尝试删除已有的密码（避免重复）
        // 使用 try? 忽略删除失败的情况（可能本来就不存在）
        try? deletePassword(for: account)
        
        // 构建 Keychain 查询字典
        // 这个字典定义了要存储的项目及其属性
        let query: [String: Any] = [
            // kSecClass: 指定存储项的类型
            // kSecClassGenericPassword: 通用密码类型
            kSecClass as String: kSecClassGenericPassword,
            
            // kSecAttrService: 服务名称，用于分组
            kSecAttrService as String: serviceName,
            
            // kSecAttrAccount: 账号标识，用于查找特定密码
            kSecAttrAccount as String: account,
            
            // kSecValueData: 实际的密码数据
            kSecValueData as String: passwordData,
            
            // kSecAttrAccessible: 访问控制
            // kSecAttrAccessibleWhenUnlockedThisDeviceOnly:
            // - 只有在设备解锁时可以访问
            // - 不会同步到其他设备或 iCloud
            // - 提供最高级别的安全性
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        
        // 执行添加操作
        let status = SecItemAdd(query as CFDictionary, nil)
        
        // 检查结果
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
    }
    
    /// 获取密码
    /// 
    /// 从 Keychain 中读取指定账号的密码
    ///
    /// - Parameter account: 账号标识
    /// - Returns: 密码字符串
    /// - Throws: 密码不存在或读取失败时抛出错误
    func getPassword(for account: String) throws -> String {
        
        // 构建查询字典
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            
            // kSecReturnData: 要求返回存储的数据
            kSecReturnData as String: true,
            
            // kSecMatchLimit: 匹配数量限制
            // kSecMatchLimitOne: 只返回一个结果
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        // 执行查询
        var result: AnyObject?  // 用于接收返回的数据
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        // 验证结果并转换类型
        guard status == errSecSuccess,
              let passwordData = result as? Data,
              let password = String(data: passwordData, encoding: .utf8) else {
            throw KeychainError.itemNotFound
        }
        
        return password
    }
    
    /// 删除密码
    /// 
    /// 从 Keychain 中删除指定账号的密码
    ///
    /// - Parameter account: 账号标识
    /// - Throws: 删除失败时抛出错误（不存在的情况不算失败）
    func deletePassword(for account: String) throws {
        
        // 构建查询字典（只需要指定要删除的项目的属性）
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]
        
        // 执行删除
        let status = SecItemDelete(query as CFDictionary)
        
        // errSecItemNotFound 表示项目本来就不存在，不算失败
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }
    
    /// 更新密码
    /// 
    /// 更新已存在的密码，如果不存在则创建新的
    ///
    /// - Parameters:
    ///   - password: 新密码
    ///   - account: 账号标识
    /// - Throws: 更新失败时抛出错误
    func updatePassword(_ password: String, for account: String) throws {
        
        guard let passwordData = password.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }
        
        // 查询条件（指定要更新哪个项目）
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account
        ]
        
        // 要更新的属性
        let attributes: [String: Any] = [
            kSecValueData as String: passwordData
        ]
        
        // 执行更新
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        
        if status == errSecItemNotFound {
            // 项目不存在，创建新的
            try savePassword(password, for: account)
        } else if status != errSecSuccess {
            throw KeychainError.updateFailed(status)
        }
    }
    
    // ========================================================================
    // MARK: - Token 管理 (Token Management)
    // ========================================================================
    
    /// 保存认证 Token
    /// 
    /// Token 是一种临时的身份验证凭证，比密码更短暂
    /// 使用类型标识来区分不同用途的 Token
    ///
    /// - Parameters:
    ///   - token: Token 字符串
    ///   - type: Token 类型（auth/password/session/dsid）
    ///   - account: 关联的账号
    /// - Throws: 保存失败时抛出错误
    func saveToken(_ token: String, type: TokenType, for account: String) throws {
        // 使用 "账号_类型" 格式作为唯一键
        let key = "\(account)_\(type.rawValue)"
        try savePassword(token, for: key)
    }
    
    /// 获取认证 Token
    /// 
    /// - Parameters:
    ///   - type: Token 类型
    ///   - account: 关联的账号
    /// - Returns: Token 字符串
    /// - Throws: Token 不存在时抛出错误
    func getToken(type: TokenType, for account: String) throws -> String {
        let key = "\(account)_\(type.rawValue)"
        return try getPassword(for: key)
    }
    
    /// 删除认证 Token
    /// 
    /// - Parameters:
    ///   - type: Token 类型
    ///   - account: 关联的账号
    /// - Throws: 删除失败时抛出错误
    func deleteToken(type: TokenType, for account: String) throws {
        let key = "\(account)_\(type.rawValue)"
        try deletePassword(for: key)
    }
    
    /// 删除账号的所有凭证
    ///
    /// 用于用户登出时清理所有保存的密码和 Token
    ///
    /// - Parameter account: 账号标识
    /// - Throws: 删除失败时抛出错误
    func deleteAllCredentials(for account: String) throws {
        // 删除密码
        try? deletePassword(for: account)
        
        // 删除所有类型的 Token
        for tokenType in TokenType.allCases {
            try? deleteToken(type: tokenType, for: account)
        }
    }
    
    /// 删除本应用在 Keychain 中存储的所有数据
    ///
    /// 用于彻底清除所有账号信息，包括密码、Token 和安全数据
    /// 注意：此操作不可逆
    func deleteAllData() {
        // 删除所有通用密码（包括密码和 Token）
        let passwordQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName
        ]
        SecItemDelete(passwordQuery as CFDictionary)
        
        // 删除所有安全数据
        let dataQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(serviceName).data"
        ]
        SecItemDelete(dataQuery as CFDictionary)
        
        print("[KeychainHelper] 已删除所有 Keychain 数据")
    }
    
    // ========================================================================
    // MARK: - 安全数据存储 (Secure Data Storage)
    // ========================================================================
    
    /// 保存安全数据
    /// 
    /// 保存任意二进制数据到 Keychain
    /// 用于存储需要加密保护的非密码数据
    ///
    /// - Parameters:
    ///   - data: 要保存的数据
    ///   - key: 数据的唯一标识
    /// - Throws: 保存失败时抛出错误
    func saveSecureData(_ data: Data, for key: String) throws {
        
        // 先尝试删除已有的
        try? deleteSecureData(for: key)
        
        // 使用不同的 service 名来区分普通数据和密码
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(serviceName).data",  // 添加 .data 后缀区分
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        
        let status = SecItemAdd(query as CFDictionary, nil)
        
        guard status == errSecSuccess else {
            throw KeychainError.saveFailed(status)
        }
    }
    
    /// 获取安全数据
    /// 
    /// - Parameter key: 数据的唯一标识
    /// - Returns: 保存的数据
    /// - Throws: 数据不存在时抛出错误
    func getSecureData(for key: String) throws -> Data {
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(serviceName).data",
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError.itemNotFound
        }
        
        return data
    }
    
    /// 删除安全数据
    /// 
    /// - Parameter key: 数据的唯一标识
    /// - Throws: 删除失败时抛出错误
    func deleteSecureData(for key: String) throws {
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(serviceName).data",
            kSecAttrAccount as String: key
        ]
        
        let status = SecItemDelete(query as CFDictionary)
        
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.deleteFailed(status)
        }
    }
}

// ============================================================================
// MARK: - 支持类型定义 (Supporting Types)
// ============================================================================

/// Token 类型枚举
/// 
/// 定义不同用途的认证令牌类型
/// 使用 CaseIterable 协议可以遍历所有类型
enum TokenType: String, CaseIterable {
    
    /// 认证 Token
    /// 登录成功后获得的主要凭证
    case auth = "auth_token"
    
    /// 密码 Token
    /// 用于某些需要密码验证的操作
    case password = "password_token"
    
    /// 会话 Token
    /// 维持登录状态的会话凭证
    case session = "session_token"
    
    /// 目录服务 ID
    /// Apple 内部用于标识用户的 ID
    case dsid = "dsid"
}

/// Keychain 错误枚举
/// 
/// 定义 Keychain 操作可能出现的错误
/// 遵循 LocalizedError 协议提供用户友好的错误消息
enum KeychainError: LocalizedError {
    
    /// 数据编码失败
    /// 通常是字符串转 Data 失败
    case encodingFailed
    
    /// 保存失败
    /// 包含 OSStatus 错误码用于调试
    case saveFailed(OSStatus)
    
    /// 项目不存在
    /// 尝试读取不存在的密码/数据时抛出
    case itemNotFound
    
    /// 删除失败
    case deleteFailed(OSStatus)
    
    /// 更新失败
    case updateFailed(OSStatus)
    
    /// 用户友好的错误描述
    var errorDescription: String? {
        switch self {
        case .encodingFailed:
            return "数据编码失败"
        case .saveFailed(let status):
            return "保存失败 (错误码: \(status))"
        case .itemNotFound:
            return "未找到项目"
        case .deleteFailed(let status):
            return "删除失败 (错误码: \(status))"
        case .updateFailed(let status):
            return "更新失败 (错误码: \(status))"
        }
    }
}

// ============================================================================
// MARK: - Codable 扩展
// ============================================================================

/// Codable 对象存储扩展
/// 
/// 提供泛型方法来存储和读取遵循 Codable 协议的 Swift 对象
/// 这样可以直接存储自定义的结构体或类
extension KeychainHelper {
    
    /// 保存可编码对象
    /// 
    /// 将任何遵循 Encodable 的对象序列化为 JSON 并保存
    ///
    /// - Parameters:
    ///   - object: 要保存的对象
    ///   - key: 唯一标识
    /// - Throws: 编码或保存失败时抛出错误
    ///
    /// 使用示例：
    /// ```swift
    /// struct User: Codable {
    ///     let name: String
    ///     let age: Int
    /// }
    /// let user = User(name: "张三", age: 25)
    /// try KeychainHelper.shared.save(user, for: "currentUser")
    /// ```
    func save<T: Encodable>(_ object: T, for key: String) throws {
        let data = try JSONEncoder().encode(object)
        try saveSecureData(data, for: key)
    }
    
    /// 获取可解码对象
    /// 
    /// 从 Keychain 读取数据并反序列化为指定类型
    ///
    /// - Parameter key: 唯一标识
    /// - Returns: 反序列化后的对象
    /// - Throws: 数据不存在或解码失败时抛出错误
    ///
    /// 使用示例：
    /// ```swift
    /// let user: User = try KeychainHelper.shared.get(for: "currentUser")
    /// print(user.name)  // 张三
    /// ```
    func get<T: Decodable>(for key: String) throws -> T {
        let data = try getSecureData(for: key)
        return try JSONDecoder().decode(T.self, from: data)
    }
}