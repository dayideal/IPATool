//
//  FreeCertificateView.swift
//  IPATool
//
//  免费开发者证书获取视图
//  ======================
//  提供自动获取免费 Apple 开发者证书的用户界面
//
//  功能说明：
//  1. 登录 Apple ID（使用已保存的账号）
//  2. 输入设备 UDID
//  3. 输入目标 Bundle ID
//  4. 一键获取证书和描述文件
//

import SwiftUI

// ============================================================================
// MARK: - FreeCertificateView 免费证书视图
// ============================================================================

/// 免费证书获取视图
struct FreeCertificateView: View {
    
    // ========================================================================
    // MARK: - 环境对象
    // ========================================================================
    
    @Environment(\.dismiss) private var dismiss
    
    // ========================================================================
    // MARK: - 状态对象
    // ========================================================================
    
    /// 免费证书管理器
    @StateObject private var manager = FreeCertificateManager()
    
    /// 账号管理器
    @ObservedObject var accountManager: AccountManager
    
    // ========================================================================
    // MARK: - 状态属性
    // ========================================================================
    
    /// 选择的账号
    @State private var selectedAccount: AppleAccount?
    
    /// 已连接的设备列表
    @State private var connectedDevices: [ConnectedDevice] = []
    
    /// 选择的设备
    @State private var selectedDevice: ConnectedDevice?
    
    /// 设备 UDID（手动输入模式）
    @State private var deviceUDID: String = ""
    
    /// 设备名称（手动输入模式）
    @State private var deviceName: String = ""
    
    /// 是否正在加载设备
    @State private var isLoadingDevices: Bool = false
    
    /// 是否使用手动输入模式
    @State private var useManualInput: Bool = false
    
    /// 目标 Bundle ID
    @State private var bundleId: String = ""
    
    /// 应用名称
    @State private var appName: String = ""
    
    /// 是否使用通配符 Bundle ID
    @State private var useWildcardBundleId: Bool = true
    
    /// 错误信息
    @State private var errorMessage: String?
    
    /// 是否显示错误弹窗
    @State private var showError: Bool = false
    
    /// 是否显示成功弹窗
    @State private var showSuccess: Bool = false
    
    /// 获取结果
    @State private var result: FreeCertificateResult?
    
    /// 重新认证密码
    @State private var reauthPassword: String = ""
    
    /// 是否正在重新认证
    @State private var isReauthenticating: Bool = false
    
    // ========================================================================
    // MARK: - 视图主体
    // ========================================================================
    
    var body: some View {
        VStack(spacing: 0) {
            // ============ 标题栏 ============
            HStack {
                Text("获取免费开发者证书")
                    .font(.headline)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding()
            
            Divider()
            
            // ============ 主内容区 ============
            ScrollView {
                VStack(spacing: 20) {
                    // 说明区
                    infoSection
                    
                    // 账号选择区
                    accountSection
                    
                    // 设备信息区
                    deviceSection
                    
                    // Bundle ID 设置区
                    bundleIdSection
                    
                    // 进度区
                    if manager.isProcessing {
                        progressSection
                    }
                    
                    // 会话过期提示
                    if case .sessionExpired = manager.progress {
                        sessionExpiredSection
                    }
                    
                    // 结果区
                    if let result = result {
                        resultSection(result: result)
                    }
                }
                .padding()
            }
            
            Divider()
            
            // ============ 底部操作栏 ============
            HStack {
                Button("取消") {
                    if manager.isProcessing {
                        manager.cancel()
                    } else {
                        dismiss()
                    }
                }
                .keyboardShortcut(.escape, modifiers: [])
                
                Spacer()
                
                Button {
                    startObtainingCertificate()
                } label: {
                    HStack {
                        if manager.isProcessing {
                            ProgressView()
                                .scaleEffect(0.7)
                                .frame(width: 16, height: 16)
                        } else {
                            Image(systemName: "key.fill")
                        }
                        Text(manager.isProcessing ? "获取中..." : "获取证书")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canStart || manager.isProcessing)
            }
            .padding()
        }
        .frame(width: 500, height: 650)
        .onAppear {
            // 自动选择第一个账号
            if selectedAccount == nil {
                selectedAccount = accountManager.accounts.first
            }
            // 设置默认设备名
            if deviceName.isEmpty {
                deviceName = Host.current().localizedName ?? "iPhone"
            }
            // 加载已连接的设备
            loadConnectedDevices()
        }
        // 错误弹窗
        .alert("获取失败", isPresented: $showError) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "未知错误")
        }
        // 成功弹窗
        .alert("获取成功", isPresented: $showSuccess) {
            Button("完成") {
                dismiss()
            }
        } message: {
            Text("免费开发者证书和描述文件已成功获取！\n证书有效期为 7 天。")
        }
    }
    
    // ========================================================================
    // MARK: - 视图组件
    // ========================================================================
    
    /// 说明信息区
    private var infoSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "info.circle.fill")
                    .foregroundColor(.blue)
                Text("关于免费开发者证书")
                    .font(.subheadline)
                    .fontWeight(.medium)
            }
            
            VStack(alignment: .leading, spacing: 4) {
                Text("• 使用普通 Apple ID 即可获取免费开发者证书")
                Text("• 免费证书有效期为 7 天，到期后需要重新获取")
                Text("• 每个免费账号最多可注册 3 台设备")
                Text("• 签名的应用只能安装在已注册的设备上")
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.blue.opacity(0.1))
        .cornerRadius(10)
    }
    
    /// 账号选择区
    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Apple ID 账号", systemImage: "person.circle")
                .font(.headline)
            
            if accountManager.accounts.isEmpty {
                // 无账号提示
                VStack(spacing: 12) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(.largeTitle)
                        .foregroundColor(.orange)
                    
                    Text("请先在账号管理中添加 Apple ID")
                        .foregroundColor(.secondary)
                    
                    Button("前往添加账号") {
                        // TODO: 导航到账号管理
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.orange.opacity(0.1))
                .cornerRadius(8)
            } else {
                // 账号选择器
                Picker("选择账号", selection: $selectedAccount) {
                    ForEach(accountManager.accounts) { account in
                        HStack {
                            Image(systemName: "person.circle.fill")
                            Text(account.email)
                        }
                        .tag(account as AppleAccount?)
                    }
                }
                .pickerStyle(.menu)
                
                if let account = selectedAccount {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text("已选择: \(account.email)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 设备信息区
    private var deviceSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("设备信息", systemImage: "iphone")
                    .font(.headline)
                
                Spacer()
                
                // 刷新按钮
                Button {
                    loadConnectedDevices()
                } label: {
                    if isLoadingDevices {
                        ProgressView()
                            .scaleEffect(0.7)
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.plain)
                .disabled(isLoadingDevices)
                .help("刷新设备列表")
            }
            
            VStack(alignment: .leading, spacing: 8) {
                // 检测到的设备列表
                if !connectedDevices.isEmpty && !useManualInput {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("检测到的设备")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Picker("选择设备", selection: $selectedDevice) {
                            ForEach(connectedDevices) { device in
                                HStack {
                                    Image(systemName: "iphone")
                                    Text(device.displayName)
                                }
                                .tag(device as ConnectedDevice?)
                            }
                        }
                        .pickerStyle(.menu)
                        
                        if let device = selectedDevice {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(.green)
                                        .font(.caption)
                                    Text("UDID: \(device.udid)")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                        }
                    }
                    
                    // 切换到手动输入
                    Button {
                        useManualInput = true
                    } label: {
                        HStack {
                            Image(systemName: "keyboard")
                            Text("手动输入 UDID")
                        }
                        .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.blue)
                } else if isLoadingDevices {
                    HStack {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("正在检测设备...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
                } else if connectedDevices.isEmpty && !useManualInput {
                    // 没有检测到设备
                    VStack(spacing: 8) {
                        Image(systemName: "iphone.slash")
                            .font(.title2)
                            .foregroundColor(.secondary)
                        Text("未检测到已连接的设备")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        HStack(spacing: 16) {
                            Button {
                                loadConnectedDevices()
                            } label: {
                                HStack {
                                    Image(systemName: "arrow.clockwise")
                                    Text("重新检测")
                                }
                            }
                            
                            Button {
                                useManualInput = true
                            } label: {
                                HStack {
                                    Image(systemName: "keyboard")
                                    Text("手动输入")
                                }
                            }
                        }
                        .font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                
                // 手动输入模式
                if useManualInput {
                    VStack(alignment: .leading, spacing: 8) {
                        if !connectedDevices.isEmpty {
                            Button {
                                useManualInput = false
                            } label: {
                                HStack {
                                    Image(systemName: "arrow.left")
                                    Text("返回选择设备")
                                }
                                .font(.caption)
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(.blue)
                        }
                        
                        // UDID 输入
                        VStack(alignment: .leading, spacing: 4) {
                            Text("设备 UDID")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            HStack {
                                TextField("输入 40 位设备 UDID", text: $deviceUDID)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(.body, design: .monospaced))
                                
                                Button {
                                    // 从剪贴板粘贴
                                    if let clipboardString = NSPasteboard.general.string(forType: .string) {
                                        deviceUDID = clipboardString.trimmingCharacters(in: .whitespacesAndNewlines)
                                    }
                                } label: {
                                    Image(systemName: "doc.on.clipboard")
                                }
                                .help("从剪贴板粘贴")
                            }
                        }
                        
                        // 设备名称输入
                        VStack(alignment: .leading, spacing: 4) {
                            Text("设备名称")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            TextField("例如: 我的 iPhone", text: $deviceName)
                                .textFieldStyle(.roundedBorder)
                        }
                        
                        // 帮助信息
                        VStack(alignment: .leading, spacing: 4) {
                            Text("如何获取设备 UDID:")
                                .font(.caption)
                                .fontWeight(.medium)
                            Text("1. 将 iPhone/iPad 连接到 Mac")
                            Text("2. 打开 Finder，在侧边栏选择设备")
                            Text("3. 点击设备名称下方的信息，直到显示 UDID")
                            Text("4. 右键点击 UDID 可以复制")
                        }
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(.top, 4)
                    }
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// Bundle ID 设置区
    private var bundleIdSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("应用 Bundle ID", systemImage: "app.badge")
                .font(.headline)
            
            VStack(alignment: .leading, spacing: 8) {
                // 通配符选项
                Toggle("使用通配符 Bundle ID（推荐）", isOn: $useWildcardBundleId)
                    .help("通配符 Bundle ID 可以用于签名任意应用")
                
                if useWildcardBundleId {
                    HStack {
                        Image(systemName: "info.circle")
                            .foregroundColor(.blue)
                        Text("将创建通配符 App ID (*)，可用于签名任意 Bundle ID 的应用")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } else {
                    // 自定义 Bundle ID
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Bundle ID")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        TextField("com.example.myapp", text: $bundleId)
                            .textFieldStyle(.roundedBorder)
                    }
                    
                    VStack(alignment: .leading, spacing: 4) {
                        Text("应用名称")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        TextField("我的应用", text: $appName)
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 进度区
    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("获取进度", systemImage: "arrow.triangle.2.circlepath")
                .font(.headline)
            
            VStack(spacing: 8) {
                ProgressView(value: manager.progress.progressValue)
                    .progressViewStyle(.linear)
                
                HStack {
                    // 进度图标
                    progressIcon
                    
                    Text(manager.progress.description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Spacer()
                    
                    Text("\(Int(manager.progress.progressValue * 100))%")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 会话过期提示区
    private var sessionExpiredSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text("会话已过期")
                    .font(.headline)
                    .foregroundColor(.orange)
            }
            
            VStack(alignment: .leading, spacing: 8) {
                Text("您的 Apple ID 登录会话已过期。")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                
                Text("请选择以下方式之一继续：")
                    .font(.caption)
                    .fontWeight(.medium)
                
                VStack(alignment: .leading, spacing: 12) {
                    // 方式 1：重新输入密码
                    VStack(alignment: .leading, spacing: 8) {
                        Text("方式 1：输入密码重新认证")
                            .font(.caption)
                            .fontWeight(.medium)
                        
                        SecureField("Apple ID 密码", text: $reauthPassword)
                            .textFieldStyle(.roundedBorder)
                        
                        Button {
                            reauthenticateAndRetry()
                        } label: {
                            HStack {
                                if isReauthenticating {
                                    ProgressView()
                                        .scaleEffect(0.7)
                                        .frame(width: 14, height: 14)
                                } else {
                                    Image(systemName: "key.fill")
                                }
                                Text(isReauthenticating ? "认证中..." : "重新认证")
                            }
                        }
                        .disabled(reauthPassword.isEmpty || isReauthenticating)
                    }
                    .padding()
                    .background(Color.blue.opacity(0.05))
                    .cornerRadius(8)
                    
                    Divider()
                    
                    // 方式 2：去账号管理重新登录
                    VStack(alignment: .leading, spacing: 4) {
                        Text("方式 2：前往账号管理重新登录")
                            .font(.caption)
                            .fontWeight(.medium)
                        
                        Text("如果方式 1 不起作用，请在账号管理中退出后重新登录。")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        
                        HStack(spacing: 12) {
                            Button {
                                // 重置状态，允许用户重试
                                manager.progress = FreeCertificateProgress.idle
                            } label: {
                                HStack {
                                    Image(systemName: "arrow.clockwise")
                                    Text("重试")
                                }
                            }
                            
                            Button {
                                dismiss()
                            } label: {
                                HStack {
                                    Image(systemName: "person.crop.circle")
                                    Text("去登录")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .padding()
            .background(Color.orange.opacity(0.1))
            .cornerRadius(8)
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 进度图标
    @ViewBuilder
    private var progressIcon: some View {
        switch manager.progress {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundColor(.red)
        case .sessionExpired:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.orange)
        default:
            ProgressView()
                .scaleEffect(0.6)
                .frame(width: 14, height: 14)
        }
    }
    
    /// 结果区
    private func resultSection(result: FreeCertificateResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("获取成功", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundColor(.green)
            
            VStack(alignment: .leading, spacing: 8) {
                // 证书信息
                HStack {
                    Image(systemName: "key.fill")
                        .foregroundColor(.blue)
                    VStack(alignment: .leading) {
                        Text("开发证书")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text(result.certificate.name)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Divider()
                
                // 描述文件信息
                HStack {
                    Image(systemName: "doc.text.fill")
                        .foregroundColor(.orange)
                    VStack(alignment: .leading) {
                        Text("描述文件")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text(result.provisioningProfile.name)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Divider()
                
                // 有效期提示
                HStack {
                    Image(systemName: "clock")
                        .foregroundColor(.orange)
                    Text("证书有效期: 7 天")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(Color.green.opacity(0.1))
            .cornerRadius(8)
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    // ========================================================================
    // MARK: - 计算属性
    // ========================================================================
    
    /// 是否可以开始
    private var canStart: Bool {
        guard selectedAccount != nil else { return false }
        
        // 检查设备信息
        if useManualInput {
            // 手动输入模式：检查 UDID 和名称
            guard !deviceUDID.isEmpty && deviceUDID.count >= 25 else { return false }
            guard !deviceName.isEmpty else { return false }
        } else {
            // 设备选择模式：检查是否选择了设备
            guard selectedDevice != nil else { return false }
        }
        
        if !useWildcardBundleId {
            guard !bundleId.isEmpty && !appName.isEmpty else { return false }
        }
        
        return true
    }
    
    /// 实际使用的设备 UDID
    private var effectiveDeviceUDID: String {
        if useManualInput {
            return deviceUDID.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            return selectedDevice?.udid ?? ""
        }
    }
    
    /// 实际使用的设备名称
    private var effectiveDeviceName: String {
        if useManualInput {
            return deviceName
        } else {
            return selectedDevice?.name ?? "iPhone"
        }
    }
    
    /// 实际使用的 Bundle ID
    private var effectiveBundleId: String {
        if useWildcardBundleId {
            // 使用账号邮箱前缀生成唯一的通配符 Bundle ID
            let prefix: String
            if let account = selectedAccount,
               let emailPrefix = account.email.components(separatedBy: "@").first {
                prefix = emailPrefix
            } else {
                prefix = "app"
            }
            return "com.\(prefix.replacingOccurrences(of: ".", with: "-")).wildcard"
        } else {
            return bundleId
        }
    }
    
    /// 实际使用的应用名称
    private var effectiveAppName: String {
        if useWildcardBundleId {
            return "Wildcard"
        } else {
            return appName
        }
    }
    
    // ========================================================================
    // MARK: - 方法
    // ========================================================================
    
    /// 加载已连接的设备
    private func loadConnectedDevices() {
        guard !isLoadingDevices else { return }
        
        isLoadingDevices = true
        
        Task {
            do {
                let devices = try await LibimobiledeviceManager.shared.listConnectedDevices()
                
                await MainActor.run {
                    connectedDevices = devices
                    isLoadingDevices = false
                    
                    // 自动选择第一个设备
                    if selectedDevice == nil, let firstDevice = devices.first {
                        selectedDevice = firstDevice
                    }
                    
                    // 如果没有检测到设备，自动切换到手动输入模式
                    if devices.isEmpty {
                        useManualInput = true
                    }
                }
            } catch {
                await MainActor.run {
                    connectedDevices = []
                    isLoadingDevices = false
                    useManualInput = true
                    print("加载设备失败: \(error.localizedDescription)")
                }
            }
        }
    }
    
    /// 开始获取证书
    private func startObtainingCertificate() {
        guard let account = selectedAccount else { return }
        
        result = nil
        
        Task {
            do {
                let certificateResult = try await manager.obtainFreeCertificate(
                    account: account,
                    deviceUDID: effectiveDeviceUDID,
                    deviceName: effectiveDeviceName,
                    bundleId: effectiveBundleId,
                    appName: effectiveAppName
                )
                
                await MainActor.run {
                    result = certificateResult
                    showSuccess = true
                }
            } catch {
                await MainActor.run {
                    // 检查是否是会话过期错误
                    // 如果 manager.progress 已经被设置为 sessionExpired，则不显示 alert
                    if case .sessionExpired = manager.progress {
                        // 会话过期，界面已经显示了 sessionExpiredSection
                        // 不需要额外显示 alert
                        return
                    }
                    
                    // 其他错误显示 alert
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }
    
    /// 重新认证并重试
    private func reauthenticateAndRetry() {
        guard let account = selectedAccount else {
            errorMessage = "请选择账号"
            showError = true
            return
        }
        
        guard !reauthPassword.isEmpty else {
            errorMessage = "请输入密码"
            showError = true
            return
        }
        
        isReauthenticating = true
        
        Task {
            do {
                // 创建 API 实例并重新认证
                let api = AppStoreAPI(account: account)
                let authResult = try await api.authenticate(
                    email: account.email,
                    password: reauthPassword
                )
                
                // 根据认证结果更新账号
                switch authResult {
                case .success(let authenticatedAccount):
                    // 保存更新后的账号
                    await MainActor.run {
                        if let index = accountManager.accounts.firstIndex(where: { $0.id == account.id }) {
                            accountManager.accounts[index] = authenticatedAccount
                        }
                        
                        // 更新选择的账号
                        selectedAccount = authenticatedAccount
                        
                        // 重置状态
                        isReauthenticating = false
                        reauthPassword = ""
                        manager.progress = FreeCertificateProgress.idle
                    }
                    
                    // 开始重新获取证书
                    startObtainingCertificate()
                    
                case .requiresTwoFactor:
                    await MainActor.run {
                        isReauthenticating = false
                        errorMessage = "需要双重认证，请在账号管理中重新登录"
                        showError = true
                    }
                    
                case .failure(let error):
                    await MainActor.run {
                        isReauthenticating = false
                        errorMessage = "认证失败: \(error.localizedDescription)"
                        showError = true
                    }
                }
                
            } catch {
                await MainActor.run {
                    isReauthenticating = false
                    errorMessage = "重新认证失败: \(error.localizedDescription)"
                    showError = true
                }
            }
        }
    }
}

// ============================================================================
// MARK: - Preview 预览
// ============================================================================

#Preview {
    FreeCertificateView(accountManager: AccountManager.shared)
}
