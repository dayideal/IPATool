//
//  AccountsView.swift
//  IPATool
//
//  账号管理视图 - 管理多个 Apple ID 账号
//
//  功能说明：
//  1. 显示所有已添加的 Apple ID 账号
//  2. 按地区分组显示账号
//  3. 支持添加新账号、删除账号、重新登录
//  4. 切换当前使用的账号
//  5. 显示账号登录状态
//  6. 支持双重认证（2FA）
//
//  视图结构：
//  ┌────────────────────────────────────────────────┐
//  │  工具栏                                         │
//  │  已添加 X 个账号           [刷新全部] [添加账号] │
//  ├────────────────────────────────────────────────┤
//  │  账号列表（按地区分组）                          │
//  │  ┌──────────────────────────────────────────┐  │
//  │  │ 🇨🇳 中国大陆                              │  │
//  │  │  ┌────────────────────────────────────┐  │  │
//  │  │  │ 🇨🇳 example@icloud.com    [当前]    │  │  │
//  │  │  │    ⚫ 已登录 | 中国大陆 | 2小时前   │  │  │
//  │  │  └────────────────────────────────────┘  │  │
//  │  │ 🇺🇸 美国                                  │  │
//  │  │  ┌────────────────────────────────────┐  │  │
//  │  │  │ 🇺🇸 usaccount@gmail.com            │  │  │
//  │  │  │    ⚫ 已登录 | 美国 | 1天前         │  │  │
//  │  │  └────────────────────────────────────┘  │  │
//  │  └──────────────────────────────────────────┘  │
//  └────────────────────────────────────────────────┘
//

import SwiftUI

// MARK: - 账号管理主视图
/// 账号管理视图，显示和管理所有 Apple ID 账号
struct AccountsView: View {
    // MARK: - 环境对象
    /// 账号管理器，管理所有账号数据
    @EnvironmentObject var accountManager: AccountManager
    
    // MARK: - 状态属性
    /// 是否显示添加账号弹窗
    @State private var showAddAccount = false
    /// 当前选中的账号（用于详情显示）
    @State private var selectedAccount: AppleAccount?
    /// 是否显示删除确认对话框
    @State private var showDeleteConfirm = false
    /// 要删除的账号
    @State private var accountToDelete: AppleAccount?
    /// 是否显示删除所有账号确认对话框
    @State private var showDeleteAllConfirm = false
    
    // MARK: - 视图主体
    var body: some View {
        VStack(spacing: 0) {
            // ==================== 工具栏 ====================
            HStack {
                // 账号统计
                Text("已添加 \(accountManager.accounts.count) 个账号")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                // 删除所有账号按钮
                if !accountManager.accounts.isEmpty {
                    Button {
                        showDeleteAllConfirm = true
                    } label: {
                        Label("删除所有", systemImage: "trash")
                    }
                    .foregroundColor(.red)
                }
                
                // 刷新全部按钮
                Button {
                    Task {
                        await accountManager.refreshAllAccounts()
                    }
                } label: {
                    Label("刷新全部", systemImage: "arrow.clockwise")
                }
                .disabled(accountManager.isLoading)  // 加载中时禁用
                
                // 添加账号按钮
                Button {
                    showAddAccount = true
                } label: {
                    Label("添加账号", systemImage: "plus")
                }
            }
            .padding()
            
            Divider()
            
            // ==================== 账号列表 ====================
            if accountManager.accounts.isEmpty {
                // 空状态 - 没有账号时显示引导
                VStack(spacing: 16) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 64))
                        .foregroundColor(.secondary)
                    
                    Text("暂无账号")
                        .font(.title2)
                        .fontWeight(.medium)
                    
                    Text("添加您的 Apple ID 以开始下载应用")
                        .foregroundColor(.secondary)
                    
                    // 添加账号按钮（大号）
                    Button {
                        showAddAccount = true
                    } label: {
                        Label("添加账号", systemImage: "plus.circle.fill")
                            .font(.headline)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // 账号列表 - 按地区分组
                List(selection: $selectedAccount) {
                    // 遍历所有有账号的地区
                    ForEach(Storefront.allCases.filter { region in
                        // 过滤出包含账号的地区
                        accountManager.accounts.contains { $0.storefront == region }
                    }) { region in
                        // 每个地区作为一个 Section
                        Section(header: RegionHeader(region: region)) {
                            // 显示该地区的所有账号
                            ForEach(accountManager.accounts(for: region)) { account in
                                AccountRow(
                                    account: account,
                                    isSelected: account.id == accountManager.currentAccount?.id,
                                    onSelect: {
                                        // 切换为当前账号
                                        accountManager.switchAccount(to: account)
                                    },
                                    onDelete: {
                                        // 准备删除账号
                                        accountToDelete = account
                                        showDeleteConfirm = true
                                    }
                                )
                            }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle("账号管理")
        // 添加账号弹窗
        .sheet(isPresented: $showAddAccount) {
            AddAccountSheet()
        }
        // 删除确认对话框
        .alert("确认删除", isPresented: $showDeleteConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let account = accountToDelete {
                    accountManager.removeAccount(account)
                }
            }
        } message: {
            if let account = accountToDelete {
                Text("确定要删除账号 \(account.email) 吗？")
            }
        }
        // 删除所有账号确认对话框
        .alert("删除所有账号", isPresented: $showDeleteAllConfirm) {
            Button("取消", role: .cancel) {}
            Button("删除所有", role: .destructive) {
                accountManager.deleteAllAccountData()
            }
        } message: {
            Text("确定要删除所有账号吗？\n\n此操作将清除：\n• 所有已保存的账号\n• Keychain 中的密码和令牌\n• 设备标识符缓存\n\n此操作不可撤销！")
        }
    }
}

// MARK: - 地区标题组件
/// 显示地区旗帜和名称的标题视图
struct RegionHeader: View {
    /// 地区
    let region: Storefront
    
    var body: some View {
        HStack(spacing: 8) {
            Text(region.flag)   // 地区旗帜 emoji
                .font(.title2)
            Text(region.name)   // 地区名称
                .font(.headline)
        }
    }
}

// MARK: - 账号行视图
/// 单个账号的行视图，显示账号信息和操作按钮
struct AccountRow: View {
    // MARK: - 属性
    /// 账号信息
    let account: AppleAccount
    /// 是否为当前选中的账号
    let isSelected: Bool
    /// 选择账号的回调
    let onSelect: () -> Void
    /// 删除账号的回调
    let onDelete: () -> Void
    
    // MARK: - 环境和状态
    @EnvironmentObject var accountManager: AccountManager
    /// 是否显示重新登录弹窗
    @State private var showRelogin = false
    /// 是否正在加载
    @State private var isLoading = false
    
    var body: some View {
        HStack(spacing: 12) {
            // ==================== 头像 ====================
            ZStack {
                Circle()
                    .fill(account.isLoggedIn ? Color.green.opacity(0.2) : Color.gray.opacity(0.2))
                    .frame(width: 44, height: 44)
                
                Text(account.regionFlag)
                    .font(.title2)
            }
            
            // ==================== 账号信息 ====================
            VStack(alignment: .leading, spacing: 4) {
                // 邮箱和当前标签
                HStack {
                    Text(account.email)
                        .font(.headline)
                        .lineLimit(1)
                    
                    // 如果是当前账号，显示"当前"标签
                    if isSelected {
                        Text("当前")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                    }
                }
                
                // 状态信息行
                HStack(spacing: 8) {
                    // 登录状态指示器
                    HStack(spacing: 4) {
                        Circle()
                            .fill(account.isLoggedIn ? Color.green : Color.red)
                            .frame(width: 8, height: 8)
                        Text(account.isLoggedIn ? "已登录" : "未登录")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    // 地区名称
                    Text(account.storefront.name)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    // 上次登录时间（相对时间格式）
                    if let date = account.lastLoginDate {
                        Text("· \(date.formatted(.relative(presentation: .named)))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            Spacer()
            
            // ==================== 操作按钮 ====================
            if isLoading {
                // 加载中显示进度指示器
                ProgressView()
                    .scaleEffect(0.7)
            } else {
                HStack(spacing: 8) {
                    // 未登录时显示重新登录按钮
                    if !account.isLoggedIn {
                        Button {
                            showRelogin = true
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .help("重新登录")
                    }
                    
                    // 设为当前账号按钮
                    Button {
                        onSelect()
                    } label: {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "checkmark.circle")
                    }
                    .help("设为当前账号")
                    .disabled(isSelected)  // 已是当前账号时禁用
                    
                    // 删除按钮
                    Button {
                        onDelete()
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(.red)
                    }
                    .help("删除账号")
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        // 重新登录弹窗 - 使用统一的 AddAccountSheet
        .sheet(isPresented: $showRelogin) {
            AddAccountSheet(mode: .relogin(account))
        }
    }
}

// MARK: - 登录模式枚举
/// 登录弹窗的模式
enum LoginSheetMode {
    case addNew           // 添加新账号
    case relogin(AppleAccount)  // 重新登录现有账号
    
    var title: String {
        switch self {
        case .addNew:
            return "添加 Apple ID"
        case .relogin:
            return "重新登录"
        }
    }
    
    var actionButtonTitle: String {
        switch self {
        case .addNew:
            return "添加"
        case .relogin:
            return "登录"
        }
    }
    
    var existingAccount: AppleAccount? {
        switch self {
        case .addNew:
            return nil
        case .relogin(let account):
            return account
        }
    }
}

// MARK: - 添加账号弹窗
/// 添加新 Apple ID 账号或重新登录的弹窗视图
struct AddAccountSheet: View {
    // MARK: - 初始化参数
    /// 登录模式
    let mode: LoginSheetMode
    
    // MARK: - 环境
    @EnvironmentObject var accountManager: AccountManager
    @Environment(\.dismiss) private var dismiss
    
    // MARK: - 状态属性
    /// 邮箱输入
    @State private var email = ""
    /// 密码输入
    @State private var password = ""
    /// 选择的地区
    @State private var selectedRegion: Storefront = .china
    /// 是否正在加载
    @State private var isLoading = false
    /// 错误信息
    @State private var error: String?
    /// 是否显示双重认证界面
    @State private var showTwoFactor = false
    /// 双重认证验证码
    @State private var twoFactorCode = ""
    /// 等待双重认证的账号
    @State private var pendingAccount: AppleAccount?
    /// 临时保存的密码（用于双重认证）
    @State private var savedPassword = ""
    
    // MARK: - 初始化
    init(mode: LoginSheetMode = .addNew) {
        self.mode = mode
        // 如果是重新登录模式，预填充邮箱和地区
        if let account = mode.existingAccount {
            _email = State(initialValue: account.email)
            _selectedRegion = State(initialValue: account.storefront)
        }
    }
    
    /// 是否为重新登录模式
    private var isReloginMode: Bool {
        mode.existingAccount != nil
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // ==================== 标题栏 ====================
            HStack(spacing: 12) {
                // 取消/返回按钮
                Button(showTwoFactor ? "返回" : "取消") {
                    if showTwoFactor {
                        showTwoFactor = false
                        twoFactorCode = ""
                        error = nil
                    } else {
                        dismiss()
                    }
                }
                .keyboardShortcut(.cancelAction)  // Esc 键
                .frame(width: 60, alignment: .leading)
                
                Spacer(minLength: 0)
                
                // 中间标题
                Text(showTwoFactor ? "双重认证" : mode.title)
                    .font(.headline)
                    .lineLimit(1)
                
                Spacer(minLength: 0)
                
                // 添加/验证按钮
                if showTwoFactor {
                    Button("验证") {
                        verifyTwoFactor()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(twoFactorCode.count != 6 || isLoading)
                    .frame(width: 60, alignment: .trailing)
                } else {
                    Button(mode.actionButtonTitle) {
                        performLogin()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(email.isEmpty || password.isEmpty || isLoading)
                    .frame(width: 60, alignment: .trailing)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            
            Divider()
            
            // ==================== 内容区 ====================
            if showTwoFactor {
                // 双重认证界面
                TwoFactorContentView(
                    account: pendingAccount,
                    code: $twoFactorCode,
                    isLoading: $isLoading,
                    error: $error,
                    savedPassword: savedPassword
                )
            } else {
                // 登录表单
                ScrollView {
                    VStack(spacing: 20) {
                        // ========== 重新登录模式：显示账号头像 ==========
                        if isReloginMode, let existingAccount = mode.existingAccount {
                            VStack(spacing: 12) {
                                // 头像
                                ZStack {
                                    // 外圈渐变
                                    Circle()
                                        .fill(
                                            RadialGradient(
                                                colors: [Color.blue.opacity(0.15), Color.blue.opacity(0.05)],
                                                center: .center,
                                                startRadius: 20,
                                                endRadius: 45
                                            )
                                        )
                                        .frame(width: 90, height: 90)
                                    
                                    // 内圈
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.blue.opacity(0.2), Color.blue.opacity(0.1)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 70, height: 70)
                                    
                                    // 地区旗帜
                                    Text(selectedRegion.flag)
                                        .font(.system(size: 36))
                                }
                                
                                // 邮箱
                                Text(existingAccount.email)
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.primary)
                            }
                            .padding(.top, 8)
                        }
                        
                        // ========== 地区选择 ==========
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "globe")
                                    .font(.system(size: 13))
                                    .foregroundColor(.blue)
                                Text("App Store 地区")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            
                            Picker("地区", selection: $selectedRegion) {
                                // 常用地区
                                Section("常用地区") {
                                    ForEach(Storefront.popularRegions) { region in
                                        Text("\(region.flag) \(region.name)")
                                            .tag(region)
                                    }
                                }
                                
                                // 其他地区
                                Section("其他地区") {
                                    ForEach(Storefront.allCases.filter { !Storefront.popularRegions.contains($0) }) { region in
                                        Text("\(region.flag) \(region.name)")
                                            .tag(region)
                                    }
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                        }
                        
                        // ========== Apple ID 输入（仅添加新账号模式） ==========
                        if !isReloginMode {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Image(systemName: "person.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(.blue)
                                    Text("Apple ID")
                                        .font(.subheadline)
                                        .foregroundColor(.secondary)
                                }
                                
                                TextField("example@icloud.com", text: $email)
                                    .textFieldStyle(.roundedBorder)
                                    .disableAutocorrection(true)  // 禁用自动纠正
                            }
                        }
                        
                        // ========== 密码输入 ==========
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(.blue)
                                Text("密码")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                            }
                            
                            SecureField(isReloginMode ? "请输入您的 Apple ID 密码" : "••••••••", text: $password)
                                .textFieldStyle(.roundedBorder)
                        }
                        
                        // ========== 错误提示 ==========
                        if let error = error {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(.orange)
                                Text(error)
                                    .font(.system(size: 12))
                                    .foregroundColor(.red.opacity(0.9))
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.red.opacity(0.08))
                            )
                        }
                        
                        // ========== 加载指示器 ==========
                        if isLoading {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .scaleEffect(0.8)
                                Text("正在登录...")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        // ========== 安全提示 ==========
                        VStack(alignment: .leading, spacing: 8) {
                            Label("您的密码将安全存储在系统钥匙串中", systemImage: "lock.shield")
                            Label("支持双重认证账号", systemImage: "checkmark.shield")
                            Label("登录信息仅用于从 App Store 下载应用", systemImage: "info.circle")
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding()
                        .background(Color.gray.opacity(0.1))
                        .cornerRadius(8)
                    }
                    .padding()
                }
            }
        }
        .frame(width: 400, height: isReloginMode ? 480 : 500)
    }
    
    // MARK: - 方法
    
    /// 执行登录（添加新账号或重新登录）
    private func performLogin() {
        secureLog("[AddAccountSheet] 开始登录: \(SecureLogger.shared.maskEmail(email)), 模式: \(isReloginMode ? "重新登录" : "添加新账号")")
        isLoading = true
        error = nil
        
        Task {
            do {
                if isReloginMode, let existingAccount = mode.existingAccount {
                    // 重新登录模式
                    var accountToLogin = existingAccount
                    accountToLogin.storefront = selectedRegion
                    
                    secureLog("[AddAccountSheet] 调用 accountManager.relogin...")
                    try await accountManager.relogin(account: accountToLogin, password: password)
                    
                    // 成功后关闭弹窗
                    secureLog("[AddAccountSheet] 重新登录成功，关闭弹窗")
                    await MainActor.run {
                        dismiss()
                    }
                } else {
                    // 添加新账号模式
                    secureLog("[AddAccountSheet] 调用 accountManager.addAccount...")
                    _ = try await accountManager.addAccount(
                        email: email,
                        password: password,
                        storefront: selectedRegion
                    )
                    
                    // 成功后关闭弹窗
                    secureLog("[AddAccountSheet] 登录成功，关闭弹窗")
                    await MainActor.run {
                        dismiss()
                    }
                }
            } catch AccountError.twoFactorRequired {
                // 需要双重认证 - 保存密码用于后续验证
                secureLog("[AddAccountSheet] 需要双重认证，切换到2FA界面")
                await MainActor.run {
                    if isReloginMode, let existingAccount = mode.existingAccount {
                        var accountToLogin = existingAccount
                        accountToLogin.storefront = selectedRegion
                        pendingAccount = accountToLogin
                    } else {
                        pendingAccount = AppleAccount(email: email, storefront: selectedRegion)
                    }
                    savedPassword = password  // 保存密码
                    showTwoFactor = true
                    isLoading = false
                    secureLog("[AddAccountSheet] showTwoFactor = \(showTwoFactor)")
                }
            } catch {
                // 其他错误
                secureLog("[AddAccountSheet] 登录错误: \(error.localizedDescription)")
                await MainActor.run {
                    self.error = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
    
    /// 验证双重认证码
    private func verifyTwoFactor() {
        secureLog("[AddAccountSheet] 开始验证双重认证码")
        guard let account = pendingAccount else {
            secureLog("[AddAccountSheet] 错误: pendingAccount 为 nil")
            return
        }
        
        secureLog("[AddAccountSheet] pendingAccount: \(SecureLogger.shared.maskEmail(account.email))")
        
        isLoading = true
        error = nil
        
        Task {
            do {
                // 传递保存的密码用于验证
                secureLog("[AddAccountSheet] 调用 accountManager.verifyTwoFactor...")
                try await accountManager.verifyTwoFactor(for: account, code: twoFactorCode, password: savedPassword)
                secureLog("[AddAccountSheet] 验证成功，关闭弹窗")
                await MainActor.run {
                    dismiss()
                }
            } catch {
                secureLog("[AddAccountSheet] 验证错误: \(error.localizedDescription)")
                await MainActor.run {
                    self.error = error.localizedDescription
                    isLoading = false
                }
            }
        }
    }
}

// MARK: - 双重认证内容视图（不含按钮，按钮在标题栏）
/// 双重认证验证码输入视图内容部分
struct TwoFactorContentView: View {
    // MARK: - 属性
    /// 等待验证的账号
    let account: AppleAccount?
    /// 验证码输入绑定
    @Binding var code: String
    /// 加载状态绑定
    @Binding var isLoading: Bool
    /// 错误信息绑定
    @Binding var error: String?
    /// 保存的密码（用于发送短信验证码）
    var savedPassword: String = ""
    
    /// 验证码输入框焦点状态
    @FocusState private var isCodeFieldFocused: Bool
    /// 是否正在发送短信
    @State private var isSendingSMS: Bool = false
    /// 短信发送状态消息
    @State private var smsStatusMessage: String?
    /// 短信发送是否成功
    @State private var smsSuccess: Bool = false
    /// 可用的电话号码（用于短信验证）
    @State private var availablePhoneNumbers: [TrustedPhoneNumber] = []
    /// 是否正在加载电话号码
    @State private var isLoadingPhoneNumbers: Bool = false
    /// 选中的电话号码 ID
    @State private var selectedPhoneId: Int?
    /// 是否显示电话号码选择器
    @State private var showPhoneSelector: Bool = false
    
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Spacer(minLength: 12)
                
                // 图标 - 更现代的设计
                ZStack {
                    // 外圈渐变
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.blue.opacity(0.15), Color.blue.opacity(0.05)],
                                center: .center,
                                startRadius: 20,
                                endRadius: 50
                            )
                        )
                        .frame(width: 80, height: 80)
                    
                    // 内圈
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.blue.opacity(0.25), Color.blue.opacity(0.15)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 60, height: 60)
                    
                    // 图标
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color.blue, Color.blue.opacity(0.8)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }
                
                // 说明文字
                VStack(spacing: 6) {
                    if let account = account {
                        Text(maskEmail(account.email))
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                    
                    Text("请输入发送到您受信任设备的验证码")
                        .font(.system(size: 15))
                        .foregroundColor(.primary.opacity(0.8))
                        .multilineTextAlignment(.center)
                }
                
                // 验证码输入框 - 更现代的设计
                HStack(spacing: 8) {
                    ForEach(0..<6, id: \.self) { index in
                        let digit = getDigit(at: index)
                        let isCurrent = index == code.count
                        let isFilled = index < code.count
                        
                        ZStack {
                            // 背景
                            RoundedRectangle(cornerRadius: 10)
                                .fill(
                                    isFilled
                                        ? Color.blue.opacity(0.08)
                                        : Color(NSColor.controlBackgroundColor)
                                )
                            
                            // 边框
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(
                                    isCurrent
                                        ? Color.blue
                                        : (isFilled ? Color.blue.opacity(0.3) : Color.gray.opacity(0.2)),
                                    lineWidth: isCurrent ? 2 : 1
                                )
                            
                            // 数字
                            if !digit.isEmpty {
                                Text(digit)
                                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                                    .foregroundColor(.primary)
                            }
                            
                            // 光标动画
                            if isCurrent && !isLoading {
                                Rectangle()
                                    .fill(Color.blue)
                                    .frame(width: 2, height: 20)
                                    .opacity(isCurrent ? 1 : 0)
                                    .animation(
                                        Animation.easeInOut(duration: 0.6).repeatForever(autoreverses: true),
                                        value: isCurrent
                                    )
                            }
                        }
                        .frame(minWidth: 40, maxWidth: 48, minHeight: 48, maxHeight: 56)
                        .aspectRatio(0.85, contentMode: .fit)
                        .shadow(color: Color.black.opacity(0.04), radius: 4, x: 0, y: 2)
                    }
                }
                .frame(maxWidth: .infinity)
                .onTapGesture {
                    isCodeFieldFocused = true
                }
                
                // 隐藏的输入框（用于捕获键盘输入）
                TextField("", text: $code)
                    .textFieldStyle(.plain)
                    .frame(width: 1, height: 1)
                    .opacity(0.01)
                    .focused($isCodeFieldFocused)
                    .onChange(of: code) { _, newValue in
                        code = String(newValue.prefix(6).filter { $0.isNumber })
                    }
                    .onAppear {
                        isCodeFieldFocused = true
                    }
                
                // 错误信息
                if let error = error {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(.orange)
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundColor(.red.opacity(0.9))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color.red.opacity(0.08))
                    )
                }
                
                // 短信状态消息
                if let smsMessage = smsStatusMessage {
                    HStack(spacing: 8) {
                        Image(systemName: smsSuccess ? "checkmark.circle.fill" : "info.circle.fill")
                            .font(.system(size: 14))
                            .foregroundColor(smsSuccess ? .green : .blue)
                        Text(smsMessage)
                            .font(.system(size: 13))
                            .foregroundColor(smsSuccess ? .green.opacity(0.9) : .blue.opacity(0.9))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(smsSuccess ? Color.green.opacity(0.08) : Color.blue.opacity(0.08))
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
                
                // 加载指示器
                if isLoading {
                    HStack(spacing: 10) {
                        ProgressView()
                            .scaleEffect(0.85)
                        Text("正在验证...")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 8)
                }
                
                Spacer(minLength: 12)
                
                // 短信验证码按钮和提示信息
                VStack(spacing: 12) {
                    // 分隔线和"或"文字
                    HStack(spacing: 12) {
                        Rectangle()
                            .fill(Color.gray.opacity(0.2))
                            .frame(height: 1)
                        Text("或")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Rectangle()
                            .fill(Color.gray.opacity(0.2))
                            .frame(height: 1)
                    }
                    .padding(.horizontal, 20)
                    
                    // 短信验证码按钮
                    Button(action: {
                        requestSMSCode()
                    }) {
                        HStack(spacing: 6) {
                            // 使用 ZStack 固定图标/加载动画的宽度，防止布局跳动
                            ZStack {
                                if isSendingSMS {
                                    ProgressView()
                                        .scaleEffect(0.7)
                                } else {
                                    Image(systemName: "message.fill")
                                        .font(.system(size: 13))
                                }
                            }
                            .frame(width: 16, height: 16)
                            
                            Text("通过短信发送验证码")
                                .font(.system(size: 13, weight: .medium))
                                .lineLimit(1)
                        }
                        .foregroundColor(.blue)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(Color.blue.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(Color.blue.opacity(0.2), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isSendingSMS || isLoading || savedPassword.isEmpty)
                    .opacity((isSendingSMS || isLoading || savedPassword.isEmpty) ? 0.6 : 1)
                    
                    // 提示信息卡片
                    VStack(spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "iphone")
                                .font(.system(size: 11))
                            Text("验证码已发送到您的受信任设备")
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundColor(.secondary)
                        
                        HStack(spacing: 6) {
                            Image(systemName: "clock")
                                .font(.system(size: 11))
                            Text("请在 2 分钟内完成验证")
                                .font(.system(size: 11))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(NSColor.controlBackgroundColor))
                    )
                }
                
                Spacer(minLength: 16)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .sheet(isPresented: $showPhoneSelector) {
            PhoneNumberSelectorSheet(
                phoneNumbers: availablePhoneNumbers,
                selectedPhoneId: $selectedPhoneId,
                onSelect: { phoneId in
                    showPhoneSelector = false
                    if let phoneId = phoneId {
                        sendSMSToPhone(phoneId: phoneId)
                    }
                },
                onCancel: {
                    showPhoneSelector = false
                    isSendingSMS = false
                }
            )
        }
    }
    
    /// 获取指定位置的数字字符
    private func getDigit(at index: Int) -> String {
        guard index < code.count else { return "" }
        let start = code.index(code.startIndex, offsetBy: index)
        return String(code[start])
    }
    
    /// 遮蔽邮箱地址
    private func maskEmail(_ email: String) -> String {
        let parts = email.split(separator: "@")
        guard parts.count == 2 else { return email }
        
        let name = String(parts[0])
        let domain = String(parts[1])
        
        if name.count <= 2 {
            return "\(name.prefix(1))***@\(domain)"
        } else {
            let visiblePart = String(name.prefix(2))
            return "\(visiblePart)***@\(domain)"
        }
    }
    
    /// 请求短信验证码
    private func requestSMSCode() {
        guard let account = account else { return }
        guard !savedPassword.isEmpty else {
            smsStatusMessage = "密码未保存，无法发送短信验证码"
            smsSuccess = false
            return
        }
        
        isSendingSMS = true
        smsStatusMessage = nil
        
        Task {
            do {
                let api = AppStoreAPI(account: account)
                let phoneNumbers = try await api.getTrustedPhoneNumbers(email: account.email, password: savedPassword)
                
                await MainActor.run {
                    if phoneNumbers.isEmpty {
                        smsStatusMessage = "未找到可用的电话号码"
                        smsSuccess = false
                        isSendingSMS = false
                    } else if phoneNumbers.count == 1 {
                        // 只有一个号码，直接发送
                        sendSMSToPhone(phoneId: phoneNumbers[0].id)
                    } else {
                        // 多个号码，让用户选择
                        availablePhoneNumbers = phoneNumbers
                        showPhoneSelector = true
                    }
                }
            } catch {
                await MainActor.run {
                    smsStatusMessage = "获取电话号码失败: \(error.localizedDescription)"
                    smsSuccess = false
                    isSendingSMS = false
                }
            }
        }
    }
    
    /// 发送短信到指定电话号码
    private func sendSMSToPhone(phoneId: Int) {
        guard let account = account else { return }
        
        Task {
            do {
                let api = AppStoreAPI(account: account)
                try await api.sendSMSCode(email: account.email, password: savedPassword, phoneId: phoneId)
                
                await MainActor.run {
                    smsStatusMessage = "验证码已发送到您的手机"
                    smsSuccess = true
                    isSendingSMS = false
                    
                    // 3秒后清除成功消息
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                        if smsSuccess {
                            withAnimation {
                                smsStatusMessage = nil
                            }
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    smsStatusMessage = "发送失败: \(error.localizedDescription)"
                    smsSuccess = false
                    isSendingSMS = false
                }
            }
        }
    }
}

// MARK: - 电话号码选择器弹窗
struct PhoneNumberSelectorSheet: View {
    let phoneNumbers: [TrustedPhoneNumber]
    @Binding var selectedPhoneId: Int?
    let onSelect: (Int?) -> Void
    let onCancel: () -> Void
    
    var body: some View {
        VStack(spacing: 0) {
            // 标题栏
            HStack {
                Button("取消") {
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)
                
                Spacer()
                
                Text("选择电话号码")
                    .font(.headline)
                
                Spacer()
                
                // 占位，保持标题居中
                Button("取消") {}
                    .opacity(0)
            }
            .padding()
            
            Divider()
            
            // 电话号码列表
            VStack(spacing: 12) {
                Text("选择接收验证码的电话号码")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .padding(.top, 16)
                
                ForEach(phoneNumbers) { phone in
                    Button(action: {
                        selectedPhoneId = phone.id
                        onSelect(phone.id)
                    }) {
                        HStack(spacing: 12) {
                            Image(systemName: "iphone")
                                .font(.system(size: 20))
                                .foregroundColor(.blue)
                            
                            Text(phone.displayNumber)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(.primary)
                            
                            Spacer()
                            
                            if selectedPhoneId == phone.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.blue)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(NSColor.controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(
                                    selectedPhoneId == phone.id ? Color.blue : Color.clear,
                                    lineWidth: 2
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
                
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .frame(width: 350, height: 300)
    }
}

// MARK: - 预览
#Preview {
    AccountsView()
        .environmentObject(AccountManager.shared)
}