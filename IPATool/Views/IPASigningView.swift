//
//  IPASigningView.swift
//  IPATool
//
//  IPA 签名视图
//  ==========
//  提供 IPA 文件重签名的用户界面
//
//  功能说明：
//  1. 选择本地 IPA 文件（砸壳后的）
//  2. 选择签名证书
//  3. 配置签名选项
//  4. 执行签名并显示进度
//  5. 签名完成后可安装到设备
//

import SwiftUI
import UniformTypeIdentifiers

// ============================================================================
// MARK: - IPASigningView 签名视图
// ============================================================================

/// IPA 签名视图
struct IPASigningView: View {
    
    // ========================================================================
    // MARK: - 状态对象
    // ========================================================================
    
    /// 签名服务
    @StateObject private var signer = IPASigner.shared
    
    /// 应用安装服务
    @StateObject private var installer = AppInstaller.shared
    
    // ========================================================================
    // MARK: - 状态属性
    // ========================================================================
    
    /// 选择的 IPA 文件 URL
    @State private var selectedIPAURL: URL?
    
    /// 选择的证书
    @State private var selectedCertificate: IPASigner.SigningCertificate?
    
    /// 签名选项
    @State private var signingOptions = IPASigner.SigningOptions()
    
    /// 是否显示文件选择器
    @State private var showFilePicker = false
    
    /// 签名后的 IPA 路径
    @State private var signedIPAURL: URL?
    
    /// 错误信息
    @State private var errorMessage: String?
    
    /// 是否显示错误弹窗
    @State private var showError = false
    
    /// 是否显示成功弹窗
    @State private var showSuccess = false
    
    /// 是否显示安装选项弹窗
    @State private var showInstallOptions = false
    
    /// 是否显示免费证书获取弹窗
    @State private var showFreeCertificateSheet = false
    
    /// 拖拽高亮状态
    @State private var isDragOver = false
    
    // ========================================================================
    // MARK: - 视图主体
    // ========================================================================
    
    var body: some View {
        VStack(spacing: 0) {
            // ============ 标题栏 ============
            HStack {
                Text("IPA 签名")
                    .font(.headline)
                Spacer()
                
                // 刷新证书按钮
                Button {
                    Task {
                        await signer.refreshCertificates()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("刷新证书列表")
            }
            .padding()
            
            Divider()
            
            // ============ 主内容区 ============
            ScrollView {
                VStack(spacing: 20) {
                    
                    // -------- IPA 文件选择区 --------
                    ipaSelectionSection
                    
                    // -------- 证书选择区 --------
                    certificateSelectionSection
                    
                    // -------- 签名选项区 --------
                    optionsSection
                    
                    // -------- 签名进度区 --------
                    if signer.isSigning {
                        progressSection
                    }
                    
                    // -------- 签名结果区 --------
                    if let signedURL = signedIPAURL {
                        resultSection(signedURL: signedURL)
                    }
                    
                    Spacer()
                }
                .padding()
            }
            
            Divider()
            
            // ============ 底部操作栏 ============
            HStack {
                // 帮助信息
                HStack(spacing: 4) {
                    Image(systemName: "info.circle")
                        .foregroundColor(.blue)
                    Text("使用本地开发者证书对砸壳后的 IPA 进行重签名")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // 签名按钮
                Button {
                    startSigning()
                } label: {
                    HStack {
                        Image(systemName: "signature")
                        Text("开始签名")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSign)
            }
            .padding()
        }
        .navigationTitle("IPA 签名")
        .onAppear {
            // 首次加载时刷新证书列表
            if signer.availableCertificates.isEmpty {
                Task {
                    await signer.refreshCertificates()
                }
            }
        }
        // 文件选择器
        .fileImporter(
            isPresented: $showFilePicker,
            allowedContentTypes: [UTType(filenameExtension: "ipa")!],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    // 获取安全访问权限
                    if url.startAccessingSecurityScopedResource() {
                        selectedIPAURL = url
                        signedIPAURL = nil // 清除之前的签名结果
                    }
                }
            case .failure(let error):
                errorMessage = error.localizedDescription
                showError = true
            }
        }
        // 错误弹窗
        .alert("签名失败", isPresented: $showError) {
            Button("确定", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "未知错误")
        }
        // 成功弹窗
        .alert("签名成功", isPresented: $showSuccess) {
            Button("在 Finder 中显示") {
                if let url = signedIPAURL {
                    NSWorkspace.shared.selectFile(url.path, inFileViewerRootedAtPath: "")
                }
            }
            Button("安装到设备") {
                showInstallOptions = true
            }
            Button("确定", role: .cancel) {}
        } message: {
            Text("IPA 已成功签名！")
        }
        // 安装选项弹窗
        .sheet(isPresented: $showInstallOptions) {
            if let url = signedIPAURL {
                InstallOptionsSheet(ipaURL: url)
            }
        }
        // 免费证书获取弹窗
        .sheet(isPresented: $showFreeCertificateSheet) {
            FreeCertificateView(accountManager: AccountManager.shared)
        }
        // 支持拖拽
        .onDrop(of: [.fileURL], isTargeted: $isDragOver) { providers in
            handleDrop(providers: providers)
        }
    }
    
    // ========================================================================
    // MARK: - 视图组件
    // ========================================================================
    
    /// IPA 文件选择区
    private var ipaSelectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("选择 IPA 文件", systemImage: "doc.zipper")
                .font(.headline)
            
            // 拖拽区域
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(
                        isDragOver ? Color.blue : Color.gray.opacity(0.3),
                        style: StrokeStyle(lineWidth: 2, dash: [8])
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(isDragOver ? Color.blue.opacity(0.1) : Color.clear)
                    )
                
                if let url = selectedIPAURL {
                    // 已选择文件
                    HStack(spacing: 12) {
                        Image(systemName: "doc.zipper")
                            .font(.largeTitle)
                            .foregroundColor(.blue)
                        
                        VStack(alignment: .leading, spacing: 4) {
                            Text(url.lastPathComponent)
                                .font(.headline)
                            Text(url.deletingLastPathComponent().path)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        
                        Spacer()
                        
                        Button {
                            selectedIPAURL?.stopAccessingSecurityScopedResource()
                            selectedIPAURL = nil
                            signedIPAURL = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding()
                } else {
                    // 未选择文件
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.down.doc")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        
                        Text("拖拽 IPA 文件到此处")
                            .foregroundColor(.secondary)
                        
                        Text("或")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        Button("选择文件...") {
                            showFilePicker = true
                        }
                    }
                    .padding(.vertical, 30)
                }
            }
            .frame(height: selectedIPAURL == nil ? 150 : 80)
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 证书选择区
    private var certificateSelectionSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("选择签名证书", systemImage: "key")
                    .font(.headline)
                
                Spacer()
                
                if signer.availableCertificates.isEmpty {
                    Button("刷新") {
                        Task {
                            await signer.refreshCertificates()
                        }
                    }
                    .font(.caption)
                }
            }
            
            if signer.availableCertificates.isEmpty {
                // 无证书提示
                HStack {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundColor(.orange)
                    Text("未找到可用的签名证书")
                        .foregroundColor(.secondary)
                }
                .padding()
                .frame(maxWidth: .infinity)
                .background(Color.orange.opacity(0.1))
                .cornerRadius(8)
                
                // 帮助提示
                VStack(alignment: .leading, spacing: 8) {
                    Text("如何获取签名证书：")
                        .font(.caption)
                        .fontWeight(.medium)
                    Text("1. 使用 Xcode 登录 Apple ID 并创建开发证书")
                    Text("2. 或在 Apple Developer 网站下载证书并导入钥匙串")
                    Text("3. 免费 Apple ID 可创建 7 天有效期的开发证书")
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .padding()
                .background(Color.gray.opacity(0.1))
                .cornerRadius(8)
                
                // 免费证书获取按钮
                Button {
                    showFreeCertificateSheet = true
                } label: {
                    HStack {
                        Image(systemName: "key.fill")
                        Text("自动获取免费证书")
                    }
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
            } else {
                // 证书列表
                ForEach(signer.availableCertificates) { cert in
                    CertificateRow(
                        certificate: cert,
                        isSelected: selectedCertificate?.id == cert.id
                    ) {
                        selectedCertificate = cert
                    }
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 签名选项区
    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("签名选项", systemImage: "slider.horizontal.3")
                .font(.headline)
            
            VStack(alignment: .leading, spacing: 8) {
                // 移除插件
                Toggle("移除插件 (PlugIns)", isOn: $signingOptions.removePlugins)
                    .help("移除应用扩展，可能影响部分功能但提高兼容性")
                
                // 移除 Watch 应用
                Toggle("移除 Watch 应用", isOn: $signingOptions.removeWatchApp)
                    .help("移除 Apple Watch 应用，减小包体积")
                
                // 启用调试
                Toggle("启用调试模式 (get-task-allow)", isOn: $signingOptions.enableGetTaskAllow)
                    .help("允许附加调试器，开发模式需要启用")
                
                Divider()
                
                // 修改 Bundle ID
                Toggle("修改 Bundle ID", isOn: $signingOptions.changeBundleId)
                    .help("修改应用标识符，可同时安装多个版本")
                
                if signingOptions.changeBundleId {
                    HStack {
                        Text("新 Bundle ID:")
                            .font(.caption)
                        TextField("com.example.app", text: $signingOptions.newBundleId)
                            .textFieldStyle(.roundedBorder)
                    }
                    .padding(.leading, 20)
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 签名进度区
    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("签名进度", systemImage: "arrow.triangle.2.circlepath")
                .font(.headline)
            
            VStack(spacing: 8) {
                ProgressView(value: signer.progress)
                    .progressViewStyle(.linear)
                
                HStack {
                    Text(signer.statusMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(Int(signer.progress * 100))%")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding()
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(12)
    }
    
    /// 签名结果区
    private func resultSection(signedURL: URL) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("签名完成", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundColor(.green)
            
            HStack(spacing: 12) {
                Image(systemName: "doc.zipper")
                    .font(.title2)
                    .foregroundColor(.green)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(signedURL.lastPathComponent)
                        .font(.subheadline)
                        .fontWeight(.medium)
                    Text(signedURL.deletingLastPathComponent().path)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // 操作按钮
                HStack(spacing: 8) {
                    Button {
                        NSWorkspace.shared.selectFile(signedURL.path, inFileViewerRootedAtPath: "")
                    } label: {
                        Image(systemName: "folder")
                    }
                    .help("在 Finder 中显示")
                    
                    Button {
                        showInstallOptions = true
                    } label: {
                        Image(systemName: "iphone.and.arrow.forward")
                    }
                    .help("安装到设备")
                }
                .buttonStyle(.plain)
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
    
    /// 是否可以开始签名
    private var canSign: Bool {
        selectedIPAURL != nil &&
        selectedCertificate != nil &&
        !signer.isSigning &&
        (!signingOptions.changeBundleId || !signingOptions.newBundleId.isEmpty)
    }
    
    // ========================================================================
    // MARK: - 方法
    // ========================================================================
    
    /// 开始签名
    private func startSigning() {
        guard let ipaURL = selectedIPAURL,
              let certificate = selectedCertificate else {
            return
        }
        
        signedIPAURL = nil
        
        Task {
            do {
                let outputURL = try await signer.signIPA(
                    at: ipaURL,
                    with: certificate,
                    options: signingOptions
                )
                
                await MainActor.run {
                    signedIPAURL = outputURL
                    showSuccess = true
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    showError = true
                }
            }
        }
    }
    
    /// 处理拖拽
    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
            guard error == nil,
                  let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil),
                  url.pathExtension.lowercased() == "ipa" else {
                return
            }
            
            DispatchQueue.main.async {
                if url.startAccessingSecurityScopedResource() {
                    selectedIPAURL = url
                    signedIPAURL = nil
                }
            }
        }
        
        return true
    }
}

// ============================================================================
// MARK: - CertificateRow 证书行视图
// ============================================================================

/// 证书行视图
struct CertificateRow: View {
    let certificate: IPASigner.SigningCertificate
    let isSelected: Bool
    let onSelect: () -> Void
    
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 12) {
                // 选中状态
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? .blue : .secondary)
                
                // 证书图标
                Image(systemName: "key.fill")
                    .foregroundColor(certificate.isExpired ? .red : .blue)
                
                // 证书信息
                VStack(alignment: .leading, spacing: 4) {
                    Text(certificate.name)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(certificate.isExpired ? .red : .primary)
                    
                    HStack(spacing: 8) {
                        // 证书类型
                        Text(certificate.type.rawValue)
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                certificate.type == .development ?
                                    Color.blue.opacity(0.2) : Color.orange.opacity(0.2)
                            )
                            .cornerRadius(4)
                        
                        // 团队 ID
                        if !certificate.teamId.isEmpty {
                            Text("团队: \(certificate.teamId)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                
                Spacer()
                
                // 过期信息
                VStack(alignment: .trailing, spacing: 2) {
                    if certificate.isExpired {
                        Text("已过期")
                            .font(.caption)
                            .foregroundColor(.red)
                    } else {
                        Text("剩余 \(certificate.daysUntilExpiration) 天")
                            .font(.caption)
                            .foregroundColor(certificate.daysUntilExpiration < 30 ? .orange : .green)
                    }
                    Text(certificate.formattedExpirationDate)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.blue.opacity(0.1) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.blue : Color.gray.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(certificate.isExpired)
    }
}

// ============================================================================
// MARK: - Preview 预览
// ============================================================================

#Preview {
    IPASigningView()
}
