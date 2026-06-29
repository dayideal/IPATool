//
//  CustomDownloadView.swift
//  IPATool
//
//  自定义下载视图 - 用户输入应用 Track ID，通过第三方 API 获取版本列表，选择下载
//  流程：输入 Track ID → 查询应用信息 + 版本历史 → 选择版本 → 下载
//

import SwiftUI

// MARK: - 第三方 API 响应结构
// 版本历史 API 响应
struct BilinHistoryResponse: Codable {
    let code: Int
    let msg: String
    let total: Int
    let data: [BilinVersionInfo]
}

struct BilinVersionInfo: Codable, Identifiable {
    let bundle_version: String
    let external_identifier: Int
    let created_at: String
    
    var id: Int { external_identifier }
    
    var formattedDate: String {
        // 解析日期 "2025-12-18 01:32:09"
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if let date = formatter.date(from: created_at) {
            let displayFormatter = DateFormatter()
            displayFormatter.dateFormat = "yyyy-MM-dd"
            return displayFormatter.string(from: date)
        }
        return created_at
    }
}

// MARK: - 历史查询记录模型
/// 保存成功查询过的应用信息
struct QueryHistoryRecord: Codable, Identifiable, Equatable {
    let trackId: Int
    let appName: String?
    let bundleId: String?
    let latestVersion: String?
    let versionCount: Int
    let queryDate: Date
    var note: String?  // 用户自定义备注
    
    var id: Int { trackId }
    
    /// 格式化的查询日期
    var formattedQueryDate: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: queryDate)
    }
    
    /// 显示名称（优先使用备注，然后应用名，最后使用 Track ID）
    var displayName: String {
        // 优先使用备注
        if let note = note, !note.isEmpty {
            return note
        }
        // 然后使用应用名
        if let name = appName, !name.isEmpty, !name.hasPrefix("com.unknown") {
            return name
        }
        return "ID: \(trackId)"
    }
}

// MARK: - 自定义下载视图模型（保持状态）
/// 使用 ObservableObject 保持视图切换时数据不丢失
class CustomDownloadViewModel: ObservableObject {
    static let shared = CustomDownloadViewModel()
    
    // UserDefaults 键名
    private static let historyKey = "CustomDownloadQueryHistory"
    private static let maxHistoryCount = 50  // 最多保存 50 条记录
    
    // 输入状态
    @Published var appIdInput = ""
    @Published var selectedStorefront: Storefront = .china
    
    // 加载状态
    @Published var isLoading = false
    @Published var errorMessage: String?
    
    // 应用信息
    @Published var appInfo: AppInfo?
    
    // 第三方版本历史
    @Published var bilinVersions: [BilinVersionInfo] = []
    @Published var selectedBilinVersion: BilinVersionInfo?
    @Published var isLoadingBilinVersions = false
    
    // 下载状态
    @Published var isDownloading = false
    @Published var downloadingVersionId: Int? = nil
    
    // 历史查询记录
    @Published var queryHistory: [QueryHistoryRecord] = []
    
    // 上次刷新时的账户 token（用于判断切换账户后是否需要刷新）
    @Published var lastAccountRefreshToken: UUID?
    
    private init() {
        loadHistory()
    }
    
    // MARK: - 历史记录管理
    
    /// 加载历史记录
    private func loadHistory() {
        guard let data = UserDefaults.standard.data(forKey: Self.historyKey) else {
            queryHistory = []
            return
        }
        do {
            queryHistory = try JSONDecoder().decode([QueryHistoryRecord].self, from: data)
            NSLog("[CustomDownloadViewModel] 加载历史记录: %d 条", queryHistory.count)
        } catch {
            NSLog("[CustomDownloadViewModel] 加载历史记录失败: %@", error.localizedDescription)
            queryHistory = []
        }
    }
    
    /// 保存历史记录
    private func saveHistory() {
        do {
            let data = try JSONEncoder().encode(queryHistory)
            UserDefaults.standard.set(data, forKey: Self.historyKey)
            NSLog("[CustomDownloadViewModel] 保存历史记录: %d 条", queryHistory.count)
        } catch {
            NSLog("[CustomDownloadViewModel] 保存历史记录失败: %@", error.localizedDescription)
        }
    }
    
    /// 添加历史记录（成功查询后调用）
    func addHistoryRecord(trackId: Int, appName: String?, bundleId: String?, latestVersion: String?, versionCount: Int) {
        // 保存旧记录的备注
        let existingNote = queryHistory.first(where: { $0.trackId == trackId })?.note
        
        var record = QueryHistoryRecord(
            trackId: trackId,
            appName: appName,
            bundleId: bundleId,
            latestVersion: latestVersion,
            versionCount: versionCount,
            queryDate: Date()
        )
        
        // 保留原有备注
        record.note = existingNote
        
        // 移除相同 trackId 的旧记录
        queryHistory.removeAll { $0.trackId == trackId }
        
        // 添加到头部
        queryHistory.insert(record, at: 0)
        
        // 限制数量
        if queryHistory.count > Self.maxHistoryCount {
            queryHistory = Array(queryHistory.prefix(Self.maxHistoryCount))
        }
        
        saveHistory()
        NSLog("[CustomDownloadViewModel] 添加历史记录: %d - %@", trackId, appName ?? "未知")
    }
    
    /// 删除单条历史记录
    func removeHistoryRecord(_ record: QueryHistoryRecord) {
        queryHistory.removeAll { $0.trackId == record.trackId }
        saveHistory()
    }
    
    /// 清空所有历史记录
    func clearAllHistory() {
        queryHistory.removeAll()
        saveHistory()
    }
    
    /// 重置页面（清空当前查询结果，回到初始状态）
    func resetView() {
        appIdInput = ""
        appInfo = nil
        bilinVersions = []
        selectedBilinVersion = nil
        errorMessage = nil
        isLoading = false
        isLoadingBilinVersions = false
        downloadingVersionId = nil
        NSLog("[CustomDownloadViewModel] 页面已重置")
    }
    
    /// 更新历史记录的备注
    func updateHistoryNote(trackId: Int, note: String?) {
        if let index = queryHistory.firstIndex(where: { $0.trackId == trackId }) {
            queryHistory[index].note = note?.isEmpty == true ? nil : note
            saveHistory()
            NSLog("[CustomDownloadViewModel] 更新备注: %d - %@", trackId, note ?? "nil")
        }
    }
}

// MARK: - 自定义下载视图
struct CustomDownloadView: View {
    @EnvironmentObject var accountManager: AccountManager
    @EnvironmentObject var downloadManager: DownloadManager
    
    // 使用共享的视图模型保持状态
    @StateObject private var viewModel = CustomDownloadViewModel.shared
    
    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                // 顶部：输入区域
                VStack(alignment: .leading, spacing: 16) {
                    Text("自定义下载")
                        .font(.title2)
                        .fontWeight(.bold)
                    
                    Text("输入 Track ID，自动获取版本列表并下载")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    Divider()
                    
                    // 地区选择
                    HStack {
                        Text("地区：")
                            .foregroundColor(.secondary)
                        
                        Menu {
                            ForEach(Storefront.allCases) { storefront in
                                Button("\(storefront.flag) \(storefront.name)") {
                                    viewModel.selectedStorefront = storefront
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(viewModel.selectedStorefront.flag)
                                Text(viewModel.selectedStorefront.name)
                                    .font(.subheadline)
                                Image(systemName: "chevron.down")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.accentColor.opacity(0.1))
                            )
                        }
                        .buttonStyle(.plain)
                        
                        Spacer()
                    }
                    
                    // 输入框和按钮
                    HStack(spacing: 12) {
                        TextField("输入 Track ID...", text: $viewModel.appIdInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                performSearch()
                            }
                        
                        // 查询按钮
                        Button {
                            performSearch()
                        } label: {
                            if viewModel.isLoading {
                                HStack(spacing: 6) {
                                    ProgressView()
                                        .scaleEffect(0.7)
                                    Text("查询中...")
                                }
                            } else {
                                Label("查询", systemImage: "magnifyingglass")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.appIdInput.isEmpty || viewModel.isLoading)
                        
                        // 重置按钮（当有查询结果或错误信息时显示）
                        if viewModel.appInfo != nil || viewModel.errorMessage != nil {
                            Button {
                                viewModel.resetView()
                            } label: {
                                Label("重置", systemImage: "arrow.counterclockwise")
                            }
                            .buttonStyle(.bordered)
                            .help("清空当前查询结果，返回历史记录页面")
                        }
                    }
                    
                    // 提示信息
                    if accountManager.loggedInAccounts.isEmpty {
                        HStack(spacing: 4) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundColor(.orange)
                            Text("请先登录账号才能下载")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }
                }
                .padding()
            
            Divider()
            
            // 结果区域
            if let error = viewModel.errorMessage {
                // 错误信息
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 48))
                        .foregroundColor(.orange)
                    Text(error)
                        .multilineTextAlignment(.center)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let app = viewModel.appInfo {
                // 应用信息和版本列表
                HStack(spacing: 0) {
                    // 左侧：应用信息和版本列表
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // 应用头部信息
                            appHeaderView(app: app)
                            
                            Divider()
                            
                            // 版本列表
                            versionListSection
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minWidth: 350, maxWidth: 500)
                    
                    Divider()
                    
                    // 右侧：应用详情
                    appDetailView(app: app)
                        .frame(maxWidth: .infinity)
                }
            } else {
                // 空状态 + 历史记录
                VStack(spacing: 0) {
                    // 顶部提示
                    VStack(spacing: 12) {
                        Image(systemName: "text.badge.plus")
                            .font(.system(size: 48))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text("输入 Track ID 查询")
                            .font(.headline)
                            .foregroundColor(.secondary)
                        Text("自动获取版本列表，选择版本下载")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 30)
                    .padding(.bottom, 20)
                    
                    // 历史记录区域
                    if !viewModel.queryHistory.isEmpty {
                        Divider()
                            .padding(.horizontal)
                        
                        historySection
                    }
                    
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: geometry.size.width, height: geometry.size.height)
        .clipped()
        }
        .navigationTitle("自定义下载")
        .onAppear {
            NSLog("[CustomDownloadView] 视图已加载 onAppear")
            
            // 检查是否需要刷新（账户切换后）
            let needsRefresh = accountManager.needsRefresh(lastToken: viewModel.lastAccountRefreshToken)
            
            if viewModel.lastAccountRefreshToken == nil {
                // 首次加载，只同步地区
                syncStorefrontIfNeeded()
                viewModel.lastAccountRefreshToken = accountManager.accountRefreshToken
            } else if needsRefresh {
                // 账户切换后需要刷新
                NSLog("[CustomDownloadView] 检测到账户切换，重置页面数据")
                viewModel.resetView()
                syncStorefrontIfNeeded()
                viewModel.lastAccountRefreshToken = accountManager.accountRefreshToken
            }
        }
    }
    
    // MARK: - 同步地区与当前账户（仅在没有数据时）
    private func syncStorefrontIfNeeded() {
        // 如果已经有应用数据，不自动同步地区（保持用户选择）
        guard viewModel.appInfo == nil else {
            NSLog("[CustomDownloadView] 已有应用数据，跳过地区同步")
            return
        }
        
        if let account = accountManager.currentAccount, account.isLoggedIn {
            viewModel.selectedStorefront = account.storefront
            NSLog("[CustomDownloadView] 同步地区为当前账户: %@ -> %@", account.email, account.storefront.name)
        }
    }
    
    // MARK: - 应用头部信息视图
    @ViewBuilder
    private func appHeaderView(app: AppInfo) -> some View {
        HStack(alignment: .top, spacing: 16) {
            // 应用图标 - 如果没有图标URL（下架应用），显示 App Store 默认图标
            if let iconURL = app.iconURL {
                AsyncImage(url: iconURL) { image in
                    image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } placeholder: {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.gray.opacity(0.2))
                }
                .frame(width: 80, height: 80)
                .cornerRadius(16)
            } else {
                // 下架应用使用 App Store 风格的默认图标
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(
                            LinearGradient(
                                colors: [Color.blue, Color.blue.opacity(0.7)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    Image(systemName: "app.badge.fill")
                        .font(.system(size: 40))
                        .foregroundColor(.white)
                }
                .frame(width: 80, height: 80)
            }
            
            VStack(alignment: .leading, spacing: 6) {
                Text(app.name)
                    .font(.title3)
                    .fontWeight(.bold)
                
                Text(app.seller)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                
                HStack(spacing: 12) {
                    // 评分
                    if let rating = app.rating, rating > 0 {
                        HStack(spacing: 4) {
                            Image(systemName: "star.fill")
                                .font(.caption)
                                .foregroundColor(.orange)
                            Text(String(format: "%.1f", rating))
                                .font(.caption)
                        }
                    }
                    
                    // 价格
                    Text(app.formattedPrice)
                        .font(.caption)
                        .foregroundColor(app.isFree ? .green : .blue)
                    
                    // 大小
                    Text(app.formattedFileSize)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                // Track ID 和 Bundle ID
                HStack(spacing: 12) {
                    Label("ID: \(String(app.trackId))", systemImage: "number")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text(app.bundleId)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
        }
    }
    
    // MARK: - 版本列表区域
    @ViewBuilder
    private var versionListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("版本历史")
                    .font(.headline)
                
                Text("共 \(viewModel.bilinVersions.count) 个版本")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                // 刷新按钮
                Button {
                    loadBilinVersionHistory()
                } label: {
                    if viewModel.isLoadingBilinVersions {
                        ProgressView()
                            .scaleEffect(0.7)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption)
                    }
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isLoadingBilinVersions)
                .help("刷新版本列表")
            }
            
            if viewModel.isLoadingBilinVersions {
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        ProgressView()
                        Text("正在加载版本列表...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 20)
            } else if viewModel.bilinVersions.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "clock.badge.questionmark")
                            .font(.title)
                            .foregroundColor(.secondary)
                        Text("暂无版本历史记录")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Text("该应用可能尚未被收录")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 20)
            } else {
                // 版本列表
                VStack(spacing: 0) {
                    ForEach(viewModel.bilinVersions) { version in
                        VersionDownloadRow(
                            version: version,
                            isLatest: version.id == viewModel.bilinVersions.first?.id,
                            isDownloading: viewModel.downloadingVersionId == version.id,
                            canDownload: !accountManager.loggedInAccounts.isEmpty,
                            onDownload: {
                                downloadVersion(version)
                            }
                        )
                        
                        if version.id != viewModel.bilinVersions.last?.id {
                            Divider()
                                .padding(.leading, 12)
                        }
                    }
                }
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
            }
        }
    }
    
    // MARK: - 历史记录区域
    @ViewBuilder
    private var historySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("历史查询")
                    .font(.headline)
                
                Text("\(viewModel.queryHistory.count) 条记录")
                    .font(.caption)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                // 清空按钮
                Button {
                    viewModel.clearAllHistory()
                } label: {
                    Text("清空")
                        .font(.caption)
                        .foregroundColor(.red)
                }
                .buttonStyle(.plain)
                .disabled(viewModel.queryHistory.isEmpty)
            }
            .padding(.horizontal)
            .padding(.top, 16)
            
            // 历史记录列表
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.queryHistory) { record in
                        HistoryRecordRow(
                            record: record,
                            onSelect: {
                                // 选择历史记录，填充输入框并查询
                                viewModel.appIdInput = String(record.trackId)
                                lookupAppAndVersions()
                            },
                            onDelete: {
                                viewModel.removeHistoryRecord(record)
                            },
                            onEditNote: { note in
                                viewModel.updateHistoryNote(trackId: record.trackId, note: note)
                            }
                        )
                        
                        if record.id != viewModel.queryHistory.last?.id {
                            Divider()
                                .padding(.leading, 60)
                        }
                    }
                }
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
                .padding(.horizontal)
            }
        }
    }
    
    // MARK: - 应用详情视图
    @ViewBuilder
    private func appDetailView(app: AppInfo) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let description = app.description {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("描述")
                            .font(.headline)
                        
                        Text(description)
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                }
                
                if !app.screenshots.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("预览")
                            .font(.headline)
                        
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(app.screenshots.prefix(5), id: \.self) { url in
                                    AsyncImage(url: url) { image in
                                        image
                                            .resizable()
                                            .aspectRatio(contentMode: .fit)
                                    } placeholder: {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color.gray.opacity(0.2))
                                    }
                                    .frame(height: 200)
                                    .cornerRadius(8)
                                }
                            }
                        }
                    }
                }
                
                // 更新说明
                if let notes = app.releaseNotes {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("更新说明")
                            .font(.headline)
                        
                        Text(notes)
                            .font(.body)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding()
        }
    }
    
    // MARK: - 执行查询（仅支持 Track ID）
    private func performSearch() {
        let input = viewModel.appIdInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        
        // 仅支持 Track ID 查询
        guard let _ = Int(input) else {
            viewModel.errorMessage = "请输入有效的 Track ID（数字）"
            return
        }
        
        lookupAppAndVersions()
    }
    
    // MARK: - 查询应用信息和版本历史
    private func lookupAppAndVersions() {
        NSLog("[CustomDownloadView] lookupAppAndVersions 被调用, appIdInput = '%@'", viewModel.appIdInput)
        guard !viewModel.appIdInput.isEmpty else {
            NSLog("[CustomDownloadView] appIdInput 为空，退出")
            return
        }
        
        let input = viewModel.appIdInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trackId = Int(input) else {
            viewModel.errorMessage = "请输入有效的 Track ID（数字）"
            return
        }
        
        viewModel.isLoading = true
        viewModel.errorMessage = nil
        viewModel.appInfo = nil
        viewModel.bilinVersions = []
        viewModel.selectedBilinVersion = nil
        
        NSLog("[CustomDownloadView] ===== 开始查询应用 =====")
        NSLog("[CustomDownloadView] Track ID: %d", trackId)
        NSLog("[CustomDownloadView] 地区: %@", viewModel.selectedStorefront.name)
        
        Task {
            do {
                // 并行查询应用信息和版本历史
                async let appResult = lookupAppInfo(trackId: trackId)
                async let versionsResult = fetchBilinVersions(trackId: trackId)
                
                let (app, versions) = try await (appResult, versionsResult)
                
                await MainActor.run {
                    viewModel.isLoading = false
                    
                    // 优先使用 Bilin 版本信息（支持已下架应用）
                    if !versions.isEmpty {
                        // Bilin 有版本信息，即使 iTunes 找不到也展示
                        viewModel.bilinVersions = versions
                        
                        if let app = app {
                            // iTunes 也找到了应用，使用完整信息
                            viewModel.appInfo = app
                            NSLog("[CustomDownloadView] ✓ 查询成功: %@, %d 个版本", app.name, versions.count)
                            // 保存历史记录
                            viewModel.addHistoryRecord(
                                trackId: trackId,
                                appName: app.name,
                                bundleId: app.bundleId,
                                latestVersion: versions.first?.bundle_version,
                                versionCount: versions.count
                            )
                        } else {
                            // iTunes 找不到（可能已下架），创建占位信息
                            let placeholder = createPlaceholderAppInfo(trackId: trackId)
                            viewModel.appInfo = placeholder
                            NSLog("[CustomDownloadView] ✓ 应用可能已下架，但获取到 %d 个历史版本", versions.count)
                            // 保存历史记录（已下架应用）
                            viewModel.addHistoryRecord(
                                trackId: trackId,
                                appName: nil,
                                bundleId: placeholder.bundleId,
                                latestVersion: versions.first?.bundle_version,
                                versionCount: versions.count
                            )
                        }
                    } else if let app = app {
                        // Bilin 没有版本，但 iTunes 有应用信息
                        viewModel.appInfo = app
                        viewModel.bilinVersions = []
                        NSLog("[CustomDownloadView] ✓ 找到应用: %@，但无历史版本记录", app.name)
                        // 保存历史记录（无版本信息）
                        viewModel.addHistoryRecord(
                            trackId: trackId,
                            appName: app.name,
                            bundleId: app.bundleId,
                            latestVersion: app.version,
                            versionCount: 0
                        )
                    } else {
                        // 两者都找不到
                        viewModel.errorMessage = "未找到应用\n请检查 Track ID 是否正确，或尝试切换地区"
                    }
                }
            } catch {
                NSLog("[CustomDownloadView] ✗ 查询失败: %@", error.localizedDescription)
                await MainActor.run {
                    viewModel.isLoading = false
                    viewModel.errorMessage = "查询失败: \(error.localizedDescription)"
                }
            }
        }
    }
    
    // MARK: - 查询应用信息
    private func lookupAppInfo(trackId: Int) async throws -> AppInfo? {
        NSLog("[CustomDownloadView] 正在查询应用信息: trackId=%d, storefront=%@", trackId, viewModel.selectedStorefront.countryCode)
        let account = AppleAccount(email: "", storefront: viewModel.selectedStorefront)
        let api = AppStoreAPI(account: account)
        
        do {
            let result = try await api.lookupApp(trackId: trackId)
            if let app = result {
                NSLog("[CustomDownloadView] ✓ 找到应用: %@", app.name)
            } else {
                NSLog("[CustomDownloadView] ✗ 未找到应用 (API 返回 nil)")
            }
            return result
        } catch {
            NSLog("[CustomDownloadView] ✗ 查询应用失败: %@", error.localizedDescription)
            throw error
        }
    }
    
    // MARK: - 从第三方 API 获取版本历史
    private func fetchBilinVersions(trackId: Int) async throws -> [BilinVersionInfo] {
        let url = URL(string: "http://apis.bilin.eu.org/history/\(trackId)")!
        var request = URLRequest(url: url)
        
        // 设置完整的请求头（与 Bilin 网站一致）
        request.setValue("keep-alive", forHTTPHeaderField: "Connection")
        request.setValue("zh-CN,zh-Hans;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("apis.bilin.eu.org", forHTTPHeaderField: "Host")
        request.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 26_2 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.2 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        request.setValue("https://appstore.bilin.eu.org", forHTTPHeaderField: "Origin")
        request.setValue("https://appstore.bilin.eu.org", forHTTPHeaderField: "Referer")
        
        NSLog("[CustomDownloadView] ===== 请求 Bilin API =====")
        NSLog("[CustomDownloadView] URL: %@", url.absoluteString)
        NSLog("[CustomDownloadView] 请求头: %@", String(describing: request.allHTTPHeaderFields ?? [:]))
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            
            if let httpResponse = response as? HTTPURLResponse {
                NSLog("[CustomDownloadView] Bilin API 响应状态码: %d", httpResponse.statusCode)
            }
            
            // 打印原始响应数据
            if let rawString = String(data: data, encoding: .utf8) {
                NSLog("[CustomDownloadView] Bilin API 原始响应: %@", String(rawString.prefix(500)))
            }
            
            let bilinResponse = try JSONDecoder().decode(BilinHistoryResponse.self, from: data)
            
            NSLog("[CustomDownloadView] Bilin API 解析结果: code=%d, msg=%@, total=%d", bilinResponse.code, bilinResponse.msg, bilinResponse.total)
            
            if bilinResponse.code == 200 {
                NSLog("[CustomDownloadView] ✓ 获取到 %d 个版本", bilinResponse.data.count)
                return bilinResponse.data
            } else {
                NSLog("[CustomDownloadView] ✗ Bilin API 返回错误: %@", bilinResponse.msg)
            }
            return []
        } catch {
            NSLog("[CustomDownloadView] ✗ Bilin API 请求失败: %@", error.localizedDescription)
            throw error
        }
    }
    
    // MARK: - 为已下架应用创建占位信息
    private func createPlaceholderAppInfo(trackId: Int) -> AppInfo {
        // 使用与文件名一致的命名格式：com.unknown.{trackId}
        let placeholderBundleId = "com.unknown.\(trackId)"
        return AppInfo(
            trackId: trackId,
            bundleId: placeholderBundleId,
            name: placeholderBundleId,  // 名称与 bundleId 一致，确保与文件名匹配
            version: "",
            seller: "未知开发商",
            iconURL: nil,
            description: "此应用可能已从 App Store 下架，如您已购买此应用，仍可下载安装。",
            releaseNotes: nil,
            releaseDate: nil,
            price: 0,
            formattedPrice: "未知",
            currency: "CNY",
            fileSizeBytes: nil,
            minimumOsVersion: nil,
            supportedDevices: [],
            screenshots: [],
            genres: [],
            rating: nil,
            ratingCount: nil,
            contentRating: nil
        )
    }
    
    // MARK: - 刷新版本历史
    private func loadBilinVersionHistory() {
        guard let app = viewModel.appInfo else { return }
        
        viewModel.isLoadingBilinVersions = true
        
        Task {
            do {
                let versions = try await fetchBilinVersions(trackId: app.trackId)
                await MainActor.run {
                    viewModel.bilinVersions = versions
                    viewModel.isLoadingBilinVersions = false
                }
            } catch {
                NSLog("[CustomDownloadView] 加载版本历史失败: %@", error.localizedDescription)
                await MainActor.run {
                    viewModel.isLoadingBilinVersions = false
                }
            }
        }
    }
    
    // MARK: - 下载指定版本
    private func downloadVersion(_ version: BilinVersionInfo) {
        guard let app = viewModel.appInfo else { return }
        guard let account = accountManager.currentAccount ?? accountManager.loggedInAccounts.first else {
            viewModel.errorMessage = "请先登录账号才能下载"
            return
        }
        
        viewModel.downloadingVersionId = version.id
        
        NSLog("[CustomDownloadView] ===== 开始下载版本 =====")
        NSLog("[CustomDownloadView] 应用: %@", app.name)
        NSLog("[CustomDownloadView] 版本: %@", version.bundle_version)
        NSLog("[CustomDownloadView] 版本 ID: %d", version.external_identifier)
        NSLog("[CustomDownloadView] 使用账户: %@", account.email)
        
        Task {
            do {
                let api = AppStoreAPI(account: account)
                
                // 步骤 1: 先尝试获取下载链接
                NSLog("[CustomDownloadView] 步骤 1: 尝试获取下载链接...")
                var downloadInfo: AppStoreAPI.DownloadInfo?
                var needPurchase = false
                
                do {
                    downloadInfo = try await api.getDownloadInfo(
                        trackId: app.trackId,
                        versionId: String(version.external_identifier)
                    )
                    NSLog("[CustomDownloadView] ✓ 获取下载链接成功")
                } catch {
                    NSLog("[CustomDownloadView] ✗ 获取下载链接失败: %@", error.localizedDescription)
                    needPurchase = true
                }
                
                // 步骤 2: 如果失败，尝试购买应用
                if needPurchase {
                    NSLog("[CustomDownloadView] 步骤 2: 尝试购买/获取应用...")
                    do {
                        let purchaseResult = try await api.purchaseApp(trackId: app.trackId)
                        NSLog("[CustomDownloadView] ✓ 购买/获取成功: %@", purchaseResult ? "true" : "false")
                    } catch {
                        // 购买失败不一定是错误，可能已经拥有该应用
                        let errorMessage = error.localizedDescription
                        if errorMessage.contains("已购买") || errorMessage.contains("already") {
                            NSLog("[CustomDownloadView] ✓ 应用已购买")
                        } else {
                            NSLog("[CustomDownloadView] 购买返回: %@", errorMessage)
                        }
                    }
                    
                    // 步骤 3: 再次尝试获取下载链接
                    NSLog("[CustomDownloadView] 步骤 3: 再次尝试获取下载链接...")
                    downloadInfo = try await api.getDownloadInfo(
                        trackId: app.trackId,
                        versionId: String(version.external_identifier)
                    )
                    NSLog("[CustomDownloadView] ✓ 获取下载链接成功")
                }
                
                guard let info = downloadInfo else {
                    throw NSError(domain: "CustomDownload", code: 1, userInfo: [
                        NSLocalizedDescriptionKey: "无法获取下载链接，请确认账户已购买/获取该应用"
                    ])
                }
                
                NSLog("[CustomDownloadView] ✓ 下载链接: %@", info.downloadURL.absoluteString.prefix(50) + "...")
                
                // 步骤 4: 创建下载任务
                NSLog("[CustomDownloadView] 步骤 4: 创建下载任务...")
                
                // 创建带版本信息的 AppInfo
                let versionedApp = AppInfo(
                    trackId: app.trackId,
                    bundleId: app.bundleId,
                    name: app.name,
                    version: version.bundle_version,
                    seller: app.seller,
                    iconURL: app.iconURL,
                    description: app.description,
                    releaseNotes: app.releaseNotes,
                    releaseDate: app.releaseDate,
                    price: app.price,
                    formattedPrice: app.formattedPrice,
                    currency: app.currency,
                    fileSizeBytes: app.fileSizeBytes,
                    minimumOsVersion: app.minimumOsVersion,
                    supportedDevices: app.supportedDevices,
                    screenshots: app.screenshots,
                    genres: app.genres,
                    rating: app.rating,
                    ratingCount: app.ratingCount,
                    contentRating: app.contentRating
                )
                
                await MainActor.run {
                    // 创建下载任务
                    let task = downloadManager.addDownload(
                        app: versionedApp,
                        account: account,
                        versionId: String(version.external_identifier),
                        selectedVersionString: version.bundle_version
                    )
                    NotificationCenter.default.post(name: .downloadStarted, object: task)
                    
                    Task {
                        await task.start()
                    }
                    
                    viewModel.downloadingVersionId = nil
                    NSLog("[CustomDownloadView] ✓ 下载任务已创建")
                }
                
            } catch {
                NSLog("[CustomDownloadView] ✗ 下载失败: %@", error.localizedDescription)
                await MainActor.run {
                    viewModel.downloadingVersionId = nil
                    viewModel.errorMessage = "下载失败: \(error.localizedDescription)"
                }
            }
        }
    }
}

// MARK: - 版本下载行视图
struct VersionDownloadRow: View {
    let version: BilinVersionInfo
    let isLatest: Bool
    let isDownloading: Bool
    let canDownload: Bool
    let onDownload: () -> Void
    
    @State private var isHovering = false
    
    var body: some View {
        HStack(spacing: 12) {
            // 版本信息
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("v\(version.bundle_version)")
                        .font(.system(.subheadline, weight: .medium))
                    
                    if isLatest {
                        Text("最新")
                            .font(.caption2)
                            .fontWeight(.medium)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.15))
                            .foregroundColor(.green)
                            .cornerRadius(4)
                    }
                }
                
                // 版本 ID 和发布日期
                HStack(spacing: 12) {
                    Label("ID: \(String(version.external_identifier))", systemImage: "number")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Label(version.formattedDate, systemImage: "calendar")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
            
            // 下载按钮
            Button {
                onDownload()
            } label: {
                if isDownloading {
                    HStack(spacing: 4) {
                        ProgressView()
                            .scaleEffect(0.6)
                        Text("下载中")
                            .font(.caption)
                    }
                    .frame(width: 70)
                } else {
                    Label("下载", systemImage: "arrow.down.circle.fill")
                        .font(.caption)
                        .frame(width: 70)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .disabled(!canDownload || isDownloading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovering ? Color.gray.opacity(0.05) : Color.clear)
        )
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

// MARK: - 历史记录行视图
struct HistoryRecordRow: View {
    let record: QueryHistoryRecord
    let onSelect: () -> Void
    let onDelete: () -> Void
    let onEditNote: (String?) -> Void  // 编辑备注回调
    
    @State private var isHovering = false
    @State private var isEditingNote = false
    @State private var noteInput = ""
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                // 图标
                Image(systemName: "clock.arrow.circlepath")
                    .font(.title2)
                    .foregroundColor(.secondary)
                    .frame(width: 36, height: 36)
                
                // 应用信息
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(record.displayName)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        
                        // 备注标记
                        if record.note != nil && !record.note!.isEmpty {
                            Image(systemName: "note.text")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }
                    }
                    
                    HStack(spacing: 8) {
                        Text("ID: \(String(record.trackId))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        if let version = record.latestVersion, !version.isEmpty {
                            Text("v\(version)")
                                .font(.caption)
                                .foregroundColor(.blue)
                        }
                        
                        if record.versionCount > 0 {
                            Text("\(record.versionCount) 个版本")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        Text(record.formattedQueryDate)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                Spacer()
                
                // 操作按钮
                if isHovering {
                    HStack(spacing: 8) {
                        // 编辑备注按钮
                        Button {
                            noteInput = record.note ?? ""
                            isEditingNote = true
                        } label: {
                            Image(systemName: "pencil.circle.fill")
                                .font(.body)
                                .foregroundColor(.blue)
                        }
                        .buttonStyle(.plain)
                        .help("编辑备注")
                        
                        // 删除按钮
                        Button {
                            onDelete()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.body)
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("删除记录")
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            
            // 备注编辑区域
            if isEditingNote {
                HStack(spacing: 8) {
                    TextField("输入备注名称...", text: $noteInput)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    
                    Button("保存") {
                        onEditNote(noteInput.isEmpty ? nil : noteInput)
                        isEditingNote = false
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    
                    Button("取消") {
                        isEditingNote = false
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isHovering ? Color.accentColor.opacity(0.1) : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if !isEditingNote {
                onSelect()
            }
        }
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

// MARK: - Preview
#Preview {
    CustomDownloadView()
        .environmentObject(AccountManager.shared)
        .environmentObject(DownloadManager.shared)
}
