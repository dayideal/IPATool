//
//  AccountManager.swift
//  IPATool
//
//  ================================================
//  Apple ID 账号管理服务
//  ================================================
//  
//  这个类负责管理所有的 Apple ID 账号，包括：
//  1. 账号的添加、删除、切换
//  2. 账号登录和双重认证
//  3. 账号信息的持久化存储
//  4. 已购应用的管理
//
//  使用单例模式，全局只有一个实例
//  使用 @MainActor 确保所有 UI 相关操作在主线程执行
//
//  ================================================

import Foundation
import SwiftUI

// ============================================================
// MARK: - 账号管理器
// ============================================================

/// @MainActor 修饰符确保这个类的所有方法都在主线程上执行
/// 这很重要，因为我们要更新 @Published 属性，而这些属性会触发 UI 更新
@MainActor
class AccountManager: ObservableObject {
    
    // ========================================
    // MARK: 单例实例
    // ========================================
    
    /// 全局共享的账号管理器实例
    /// 使用 shared 单例模式，确保整个应用只有一个账号管理器
    static let shared = AccountManager()
    
    // ========================================
    // MARK: 发布的属性（Published Properties）
    // ========================================
    // 当这些属性变化时，所有订阅的视图都会自动更新
    
    /// 所有已添加的账号列表
    @Published var accounts: [AppleAccount] = []
    
    /// 当前选中的账号
    /// 用于下载应用时使用的默认账号
    @Published var currentAccount: AppleAccount?
    
    /// 账户刷新标记
    /// 当账户切换时会更新此值，用于通知各视图刷新数据
    /// 视图可以在 onAppear 时检查此值是否与上次刷新时的值不同，如果不同则刷新
    /// 每个视图应保存自己的 lastAccountRefreshToken 来判断是否需要刷新
    @Published var accountRefreshToken: UUID = UUID()
    
    /// 检查是否需要刷新
    /// - Parameter lastToken: 视图上次刷新时保存的 token
    /// - Returns: 如果 token 不同则需要刷新
    func needsRefresh(lastToken: UUID?) -> Bool {
        return lastToken != accountRefreshToken
    }
    
    /// 是否正在加载中
    /// 用于显示加载指示器
    @Published var isLoading: Bool = false
    
    /// 当前错误（如果有）
    @Published var error: AccountError?
    
    // ========================================
    // MARK: 私有属性
    // ========================================
    
    /// 钥匙串助手 - 用于安全存储密码
    private let keychainHelper = KeychainHelper.shared
    
    /// UserDefaults - 用于存储非敏感数据
    private let userDefaults = UserDefaults.standard
    
    /// 账号存储的 key
    private let accountsKey = "savedAccounts"
    
    // ========================================
    // MARK: 初始化
    // ========================================
    
    /// 私有构造函数，防止外部创建实例
    /// 初始化时会自动加载已保存的账号
    private init() {
        loadAccounts()
    }
    
    // ============================================================
    // MARK: - 账号管理方法
    // ============================================================
    
    /// 添加新账号
    /// - Parameters:
    ///   - email: Apple ID 邮箱地址
    ///   - password: 账号密码
    ///   - storefront: App Store 地区
    /// - Returns: 添加成功后的账号对象
    /// - Throws: 如果登录失败或需要双重认证
    func addAccount(email: String, password: String, storefront: Storefront) async throws -> AppleAccount {
        secureLog("[AccountManager] addAccount 开始: email=\(SecureLogger.shared.maskEmail(email)), storefront=\(storefront)")
        
        // 设置加载状态
        isLoading = true
        // defer 确保无论成功还是失败，都会重置加载状态
        defer { isLoading = false }
        
        // 检查账号是否已存在（忽略大小写比较）
        if accounts.contains(where: { $0.email.lowercased() == email.lowercased() }) {
            secureLog("[AccountManager] 错误: 账号已存在")
            throw AccountError.unknownError("该账号已添加")
        }
        
        // 创建新账号对象
        let account = AppleAccount(
            email: email,
            storefront: storefront,
            isLoggedIn: false
        )
        secureLog("[AccountManager] 创建账号对象成功")
        
        // 将密码安全地保存到系统钥匙串中
        // 钥匙串是 macOS 提供的安全存储机制，密码会被加密保存
        do {
            try keychainHelper.savePassword(password, for: email)
            secureLog("[AccountManager] 密码保存到钥匙串成功")
        } catch {
            secureLog("[AccountManager] 密码保存到钥匙串失败: \(error)")
            throw error
        }
        
        // 用于标记是否已添加账号，避免重复添加
        var accountAdded = false
        
        // 尝试登录账号
        secureLog("[AccountManager] 开始登录...")
        do {
            let result = try await login(account: account, password: password)
            secureLog("[AccountManager] 登录完成")
            
            // 根据登录结果处理
            switch result {
            case .success(let loggedInAccount):
                // 登录成功：添加到账号列表并保存
                secureLog("[AccountManager] 登录成功")
                accounts.append(loggedInAccount)
                accountAdded = true
                saveAccounts()
                return loggedInAccount
                
            case .requiresTwoFactor:
                // 需要双重认证：先添加账号，等待用户输入验证码
                secureLog("[AccountManager] 需要双重认证")
                accounts.append(account)
                accountAdded = true
                saveAccounts()
                throw AccountError.twoFactorRequired
                
            case .failure(let error):
                // 登录失败：抛出错误（不添加账号）
                secureLog("[AccountManager] 登录失败: \(error)")
                throw error
            }
        } catch AccountError.twoFactorRequired {
            // 需要双重认证 - 只有在还没添加时才添加
            secureLog("[AccountManager] 捕获到 twoFactorRequired 错误, accountAdded=\(accountAdded)")
            if !accountAdded {
                accounts.append(account)
                saveAccounts()
            }
            throw AccountError.twoFactorRequired
        } catch {
            secureLog("[AccountManager] 登录异常: \(error)")
            throw error
        }
    }
    
    /// 移除账号
    /// - Parameter account: 要移除的账号
    func removeAccount(_ account: AppleAccount) {
        // 从列表中移除
        accounts.removeAll { $0.id == account.id }
        
        // 从钥匙串中删除密码
        try? keychainHelper.deletePassword(for: account.email)
        
        // 重置该账号对应的 GUID，避免残留
        AppStoreAPI.resetGUID(for: account.email)
        
        // 保存更新后的账号列表
        saveAccounts()
        
        // 如果删除的是当前账号，切换到第一个账号
        if currentAccount?.id == account.id {
            currentAccount = accounts.first
        }
    }
    
    /// 切换当前账号
    /// - Parameter account: 要切换到的账号
    func switchAccount(to account: AppleAccount) {
        currentAccount = account
        // 保存当前账号 ID，以便下次启动时恢复
        userDefaults.set(account.id.uuidString, forKey: "currentAccountId")
        // 更新刷新标记，通知所有视图刷新数据
        accountRefreshToken = UUID()
        secureLog("[AccountManager] 账户切换到: \(SecureLogger.shared.maskEmail(account.email)), 触发刷新")
    }
    
    /// 刷新所有账号状态
    /// 重新验证每个账号的登录状态
    func refreshAllAccounts() async {
        var updatedAccounts: [AppleAccount] = []
        
        // 遍历所有账号
        for account in accounts {
            var updatedAccount = account
            
            // 从钥匙串获取保存的密码
            if let password = try? keychainHelper.getPassword(for: account.email) {
                do {
                    // 尝试重新登录
                    let result = try await login(account: account, password: password)
                    if case .success(let loggedIn) = result {
                        updatedAccount = loggedIn
                    }
                } catch {
                    // 登录失败，标记为未登录
                    updatedAccount.isLoggedIn = false
                }
            }
            updatedAccounts.append(updatedAccount)
        }
        
        // 更新账号列表
        accounts = updatedAccounts
        saveAccounts()
    }
    
    /// 重新登录账号
    /// 当账号登录失效时调用
    /// - Parameters:
    ///   - account: 要重新登录的账号
    ///   - password: 新密码（可选，如果不提供则使用已保存的密码）
    func relogin(account: AppleAccount, password: String? = nil) async throws {
        // 找到账号在列表中的位置
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else {
            throw AccountError.unknownError("账号不存在")
        }
        
        isLoading = true
        defer { isLoading = false }
        
        // 获取密码：优先使用传入的新密码，否则使用保存的密码
        let pwd = password ?? (try? keychainHelper.getPassword(for: account.email))
        guard let validPassword = pwd else {
            throw AccountError.unknownError("未找到密码，请重新输入")
        }
        
        // 如果提供了新密码，保存到钥匙串
        if password != nil {
            try keychainHelper.savePassword(validPassword, for: account.email)
        }
        
        // 尝试登录
        let result = try await login(account: accounts[index], password: validPassword)
        
        switch result {
        case .success(let updatedAccount):
            // 登录成功：更新账号信息
            accounts[index] = updatedAccount
            saveAccounts()
        case .requiresTwoFactor:
            // 需要双重认证：抛出错误让 UI 处理
            throw AccountError.twoFactorRequired
        case .failure(let error):
            throw error
        }
    }
    
    /// 验证双重认证码
    /// 传入验证码，Cookie 为空
    ///
    /// 逻辑：
    /// 1. 用户输入验证码后，再次调用 authenticate 方法
    /// 2. 此时 code 不为空，cookies 为空
    /// 3. authenticate 方法会将 password + code 拼接后发送
    ///
    /// - Parameters:
    ///   - account: 需要验证的账号
    ///   - code: 用户输入的6位验证码
    ///   - password: 用户密码（可选，如果不传则从钥匙串获取）
    func verifyTwoFactor(for account: AppleAccount, code: String, password: String? = nil) async throws {
        secureLog("[AccountManager] verifyTwoFactor 开始: email=\(SecureLogger.shared.maskEmail(account.email))")
        
        isLoading = true
        defer { isLoading = false }
        
        // 获取密码
        let pwd = password ?? (try? keychainHelper.getPassword(for: account.email))
        guard let validPassword = pwd else {
            secureLog("[AccountManager] 错误: 无法获取密码")
            throw AccountError.unknownError("无法获取密码，请重新登录")
        }
        secureLog("[AccountManager] 密码获取成功")
        
        // 创建 API 实例
        let api = AppStoreAPI(account: account)
        
        // 调用 authenticate，传入验证码
        secureLog("[AccountManager] 调用 api.authenticate (code: \(code.prefix(2))...)...")
        let result = try await api.authenticate(email: account.email, password: validPassword, authCode: code)
        
        switch result {
        case .success(let verifiedAccount):
            // 验证成功：查找并更新账号信息
            secureLog("[AccountManager] 验证成功")
            
            // 查找账号在列表中的位置（使用邮箱匹配，忽略大小写）
            if let index = accounts.firstIndex(where: { $0.email.lowercased() == account.email.lowercased() }) {
                // 账号已存在，更新信息
                secureLog("[AccountManager] 更新现有账号，索引: \(index)")
                accounts[index] = verifiedAccount
            } else {
                // 账号不存在（理论上不应该发生），添加新账号
                secureLog("[AccountManager] 账号不存在，添加新账号")
                accounts.append(verifiedAccount)
            }
            saveAccounts()
            currentAccount = verifiedAccount
            
        case .requiresTwoFactor:
            secureLog("[AccountManager] 验证失败：仍需要2FA")
            throw AccountError.twoFactorFailed
            
        case .failure(let error):
            secureLog("[AccountManager] 验证失败: \(error.localizedDescription)")
            throw error
        }
    }
    
    // ============================================================
    // MARK: - 私有方法
    // ============================================================
    
    /// 执行登录操作
    /// 首次登录传入空 Cookie
    /// - Parameters:
    ///   - account: 要登录的账号
    ///   - password: 密码
    /// - Returns: 登录结果
    private func login(account: AppleAccount, password: String) async throws -> LoginResult {
        secureLog("[AccountManager] login 开始: email=\(SecureLogger.shared.maskEmail(account.email))")
        
        // 创建 App Store API 实例
        let api = AppStoreAPI(account: account)
        
        do {
            // 调用认证 API - 首次登录不传验证码
            secureLog("[AccountManager] 调用 api.authenticate...")
            let result = try await api.authenticate(email: account.email, password: password)
            secureLog("[AccountManager] api.authenticate 返回结果")
            
            switch result {
            case .success(let authenticatedAccount):
                // 认证成功：账号已在 AppStoreAPI 中设置了 isLoggedIn = true
                secureLog("[AccountManager] 认证成功, isLoggedIn=\(authenticatedAccount.isLoggedIn), hasToken=\(authenticatedAccount.passwordToken != nil), hasDsId=\(authenticatedAccount.directoryServicesID != nil)")
                return .success(authenticatedAccount)
                
            case .requiresTwoFactor:
                // 需要双重认证
                secureLog("[AccountManager] 需要双重认证")
                return .requiresTwoFactor
                
            case .failure(let error):
                // 认证失败
                secureLog("[AccountManager] 认证失败: \(error)")
                var failedAccount = account
                failedAccount.isLoggedIn = false
                return .failure(error)
            }
        } catch {
            secureLog("[AccountManager] login 异常: \(error)")
            throw error
        }
    }
    
    /// 从 UserDefaults 加载已保存的账号
    private func loadAccounts() {
        // 尝试读取保存的账号数据，并在加载时去重
        if let data = userDefaults.data(forKey: accountsKey),
           let decoded = try? JSONDecoder().decode([AppleAccount].self, from: data) {
            var loadedAccounts = deduplicateAccounts(decoded)
            
            // 验证每个账号的登录状态（有 passwordToken 和 dsPersonId 才算登录）
            for i in 0..<loadedAccounts.count {
                let hasToken = loadedAccounts[i].passwordToken != nil && !loadedAccounts[i].passwordToken!.isEmpty
                let hasDsId = loadedAccounts[i].directoryServicesID != nil && !loadedAccounts[i].directoryServicesID!.isEmpty
                
                // 如果标记为已登录但没有完整凭证，需要修正状态
                if loadedAccounts[i].isLoggedIn && (!hasToken || !hasDsId) {
                    secureLog("[AccountManager] 账号 \(SecureLogger.shared.maskEmail(loadedAccounts[i].email)) 缺少凭证，标记为未登录")
                    loadedAccounts[i].isLoggedIn = false
                }
                
                // 如果有完整凭证但未标记登录，修正状态
                if !loadedAccounts[i].isLoggedIn && hasToken && hasDsId {
                    secureLog("[AccountManager] 账号 \(SecureLogger.shared.maskEmail(loadedAccounts[i].email)) 有完整凭证，标记为已登录")
                    loadedAccounts[i].isLoggedIn = true
                }
                
                #if DEBUG
                secureLog("[AccountManager] 加载账号: \(SecureLogger.shared.maskEmail(loadedAccounts[i].email)), isLoggedIn=\(loadedAccounts[i].isLoggedIn), hasToken=\(hasToken), hasDsId=\(hasDsId)")
                #endif
            }
            
            accounts = loadedAccounts
        }
        
        // 恢复上次选中的账号
        if let currentIdString = userDefaults.string(forKey: "currentAccountId"),
           let currentId = UUID(uuidString: currentIdString) {
            currentAccount = accounts.first { $0.id == currentId }
        }
        
        // 如果没有当前账号，默认选中第一个
        if currentAccount == nil {
            currentAccount = accounts.first
        }
    }
    
    /// 保存账号到 UserDefaults
    /// 注意：只保存账号信息，密码保存在钥匙串中
    private func saveAccounts() {
        // 保存前按邮箱去重，避免旧版本遗留的重复数据再次写入
        accounts = deduplicateAccounts(accounts)
        if let encoded = try? JSONEncoder().encode(accounts) {
            userDefaults.set(encoded, forKey: accountsKey)
        }
    }
    
    /// 对账号列表按邮箱进行去重（忽略大小写），并清理重复账号的密码
    private func deduplicateAccounts(_ list: [AppleAccount]) -> [AppleAccount] {
        var seen: Set<String> = []
        var unique: [AppleAccount] = []
        
        for account in list {
            let key = account.email.lowercased()
            if seen.contains(key) {
                // 删除重复账号的密码记录，保证安全
                try? keychainHelper.deletePassword(for: account.email)
                continue
            }
            seen.insert(key)
            unique.append(account)
        }
        
        return unique
    }
    
    // ============================================================
    // MARK: - 密码令牌管理
    // ============================================================
    
    /// 刷新密码令牌
    /// 使用账号中保存的 Cookie 进行认证，无需验证码
    ///
    /// - Parameter account: 需要刷新令牌的账号（包含已保存的 Cookie）
    /// - Returns: 更新后的账号（包含新的 passwordToken）
    /// - Throws: 如果刷新失败
    func rotatePasswordToken(for account: AppleAccount) async throws -> AppleAccount {
        secureLog("[AccountManager] rotatePasswordToken 开始: email=\(SecureLogger.shared.maskEmail(account.email)), cookies=\(account.cookies.count)")
        
        // 从钥匙串获取密码
        guard let password = try? keychainHelper.getPassword(for: account.email) else {
            throw AccountError.unknownError("无法获取保存的密码，请重新登录")
        }
        
        // 创建 API 实例
        let api = AppStoreAPI(account: account)
        
        // 使用账号的 Cookie 进行认证（不传验证码）
        secureLog("[AccountManager] 调用 api.authenticate...")
        let result = try await api.authenticate(email: account.email, password: password)
        
        switch result {
        case .success(let refreshedAccount):
            secureLog("[AccountManager] 密码令牌刷新成功")
            
            // 更新账号列表中的账号信息
            if let index = accounts.firstIndex(where: { $0.id == account.id }) {
                accounts[index] = refreshedAccount
                saveAccounts()
            }
            
            return refreshedAccount
            
        case .requiresTwoFactor:
            // 刷新令牌时需要双重认证通常表示 Cookie 已过期
            secureLog("[AccountManager] 刷新令牌时需要双重认证，Cookie 可能已过期")
            throw AccountError.unknownError("会话已过期，请重新登录")
            
        case .failure(let error):
            secureLog("[AccountManager] 刷新令牌失败: \(error.localizedDescription)")
            throw error
        }
    }
    
    /// 购买应用（带自动令牌刷新）
    /// 如果购买时遇到令牌过期错误，会自动刷新令牌并重试
    ///
    /// - Parameters:
    ///   - app: 要购买的应用
    ///   - account: 用于购买的账号
    /// - Returns: 购买成功后的账号（可能已刷新令牌）
    func purchaseAppWithTokenRefresh(_ app: AppInfo, with account: AppleAccount) async throws -> AppleAccount {
        guard account.isLoggedIn else {
            throw AccountError.unknownError("请先登录")
        }
        
        let api = AppStoreAPI(account: account)
        
        do {
            // 首先尝试购买
            _ = try await api.purchaseApp(trackId: app.trackId)
            
            // 更新已购列表
            if let index = accounts.firstIndex(where: { $0.id == account.id }) {
                if !accounts[index].purchasedApps.contains(app.bundleId) {
                    accounts[index].purchasedApps.append(app.bundleId)
                    saveAccounts()
                }
            }
            
            return account
            
        } catch _ as AppStoreAPI.PasswordTokenExpiredError {
            // 密码令牌过期，刷新后重试
            secureLog("[AccountManager] 购买时密码令牌过期，尝试刷新...")
            
            let refreshedAccount = try await rotatePasswordToken(for: account)
            
            // 使用刷新后的账户重新购买
            let refreshedApi = AppStoreAPI(account: refreshedAccount)
            _ = try await refreshedApi.purchaseApp(trackId: app.trackId, withAccount: refreshedAccount)
            
            // 更新已购列表
            if let index = accounts.firstIndex(where: { $0.id == refreshedAccount.id }) {
                if !accounts[index].purchasedApps.contains(app.bundleId) {
                    accounts[index].purchasedApps.append(app.bundleId)
                    saveAccounts()
                }
            }
            
            return refreshedAccount
        }
    }
    
    // ============================================================
    // MARK: - 已购应用管理
    // ============================================================
    
    /// 获取账号的已购应用列表
    /// - Parameter account: 要查询的账号
    /// - Returns: 已购应用列表
    func getPurchasedApps(for account: AppleAccount) async throws -> [AppInfo] {
        guard account.isLoggedIn else {
            throw AccountError.unknownError("请先登录")
        }
        
        let api = AppStoreAPI(account: account)
        return try await api.getPurchasedApps()
    }
    
    /// 检查应用是否已购买
    /// - Parameters:
    ///   - bundleId: 应用的 Bundle ID
    ///   - account: 要检查的账号
    /// - Returns: 是否已购买
    func haspurchased(bundleId: String, account: AppleAccount) -> Bool {
        return account.purchasedApps.contains(bundleId)
    }
    
    /// 购买/获取免费应用
    /// - Parameters:
    ///   - app: 要购买的应用
    ///   - account: 用于购买的账号
    func purchaseApp(_ app: AppInfo, with account: AppleAccount) async throws {
        guard account.isLoggedIn else {
            throw AccountError.unknownError("请先登录")
        }
        
        let api = AppStoreAPI(account: account)
        try await api.purchaseApp(app)
        
        // 更新已购列表
        if let index = accounts.firstIndex(where: { $0.id == account.id }) {
            if !accounts[index].purchasedApps.contains(app.bundleId) {
                accounts[index].purchasedApps.append(app.bundleId)
                saveAccounts()
            }
        }
    }
}

// ============================================================
// MARK: - 账号列表辅助方法
// ============================================================

extension AccountManager {
    
    /// 获取所有已登录的账号
    var loggedInAccounts: [AppleAccount] {
        accounts.filter { $0.isLoggedIn }
    }
    
    /// 按地区分组的账号字典
    /// 例如: [.china: [账号1, 账号2], .usa: [账号3]]
    var accountsByRegion: [Storefront: [AppleAccount]] {
        Dictionary(grouping: accounts, by: { $0.storefront })
    }
    
    /// 获取指定地区的账号列表
    /// - Parameter storefront: 地区
    /// - Returns: 该地区的所有账号
    func accounts(for storefront: Storefront) -> [AppleAccount] {
        accounts.filter { $0.storefront == storefront }
    }
    
    /// 删除所有账号数据
    ///
    /// 彻底清除所有账号信息，包括：
    /// - UserDefaults 中的账号列表
    /// - UserDefaults 中的当前账号 ID
    /// - Keychain 中的所有密码和 Token
    /// - 设备标识符缓存
    ///
    /// 注意：此操作不可逆！
    func deleteAllAccountData() {
        secureLog("[AccountManager] 开始删除所有账号数据...")
        
        // 1. 清空内存中的账号列表
        accounts.removeAll()
        currentAccount = nil
        
        // 2. 删除 UserDefaults 中的账号数据
        userDefaults.removeObject(forKey: accountsKey)
        userDefaults.removeObject(forKey: "currentAccountId")
        
        // 3. 删除设备标识符缓存（可选，重新生成）
        userDefaults.removeObject(forKey: "IPATool.DeviceIdentifier")
        
        // 4. 删除 Keychain 中的所有数据
        keychainHelper.deleteAllData()
        
        // 5. 同步 UserDefaults
        userDefaults.synchronize()
        
        // 6. 更新刷新标记
        accountRefreshToken = UUID()
        
        secureLog("[AccountManager] 所有账号数据已删除")
    }
}
