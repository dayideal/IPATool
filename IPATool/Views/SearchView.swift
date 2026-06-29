//
//  SearchView.swift
//  IPATool
//
//  应用搜索视图 - 用于搜索 App Store 中的应用
//

import SwiftUI

// MARK: - SearchView ViewModel（单例，保持状态）
/// 使用单例模式保持搜索视图状态，避免切换菜单时数据丢失和重复刷新
@MainActor
class SearchViewModel: ObservableObject {
    static let shared = SearchViewModel()
    
    // 搜索相关状态
    @Published var searchText = ""
    @Published var searchResults: [AppInfo] = []
    @Published var isSearching = false
    @Published var selectedApp: AppInfo?
    @Published var searchHistory: [String] = []
    @Published var selectedCategory: AppCategory = .all
    @Published var selectedStorefront: Storefront = .china
    
    // 排行榜相关状态
    @Published var topFreeApps: [AppInfo] = []
    @Published var topPaidApps: [AppInfo] = []
    @Published var isLoadingCharts = false
    @Published var selectedChartType: ChartType = .topFree
    @Published var chartsLoadError: String? = nil
    
    // 是否已初始化（只在应用启动时加载一次）
    @Published var hasInitialized = false
    
    // 上次刷新时的账户 token（用于判断切换账户后是否需要刷新）
    @Published var lastAccountRefreshToken: UUID?
    
    private init() {
        loadSearchHistory()
    }
    
    func loadSearchHistory() {
        searchHistory = UserDefaults.standard.stringArray(forKey: "searchHistory") ?? []
    }
    
    func saveSearchHistory() {
        UserDefaults.standard.set(searchHistory, forKey: "searchHistory")
    }
    
    enum ChartType: String, CaseIterable {
        case topFree = "免费榜"
        case topPaid = "付费榜"
        // case topGrossing = "畅销榜"
        
        var apiType: AppStoreAPI.ChartType {
            switch self {
            case .topFree: return .topFree
            case .topPaid: return .topPaid
            // case .topGrossing: return .topGrossing
            }
        }
    }
}

// MARK: - 主搜索视图
struct SearchView: View {
    @EnvironmentObject var accountManager: AccountManager
    @EnvironmentObject var downloadManager: DownloadManager
    
    // 使用单例 ViewModel 保持状态
    @StateObject private var viewModel = SearchViewModel.shared
    
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                // 左侧：搜索结果列表 - 固定宽度，不会被压缩
                VStack(spacing: 0) {
                    SearchBar(
                        text: $viewModel.searchText,
                        isSearching: $viewModel.isSearching,
                        onSearch: performSearch,
                        onClear: clearSearch
                    )
                    
                    FilterBar(
                        selectedCategory: $viewModel.selectedCategory,
                        selectedStorefront: $viewModel.selectedStorefront,
                        onCategoryChange: {
                            // 分类改变时重新加载排行榜
                            loadTopCharts()
                        },
                        onStorefrontChange: {
                            // 地区改变时重新加载排行榜
                            loadTopCharts()
                        }
                    )
                    
                    Divider()
                    
                    if viewModel.isSearching || viewModel.isLoadingCharts {
                        VStack {
                            ProgressView()
                                .scaleEffect(1.5)
                            Text(viewModel.isSearching ? "搜索中..." : "加载排行榜...")
                                .foregroundColor(.secondary)
                                .padding(.top)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if viewModel.searchText.isEmpty {
                        TopChartsView(
                            topFreeApps: viewModel.topFreeApps,
                            topPaidApps: viewModel.topPaidApps,
                            selectedChartType: $viewModel.selectedChartType,
                            selectedApp: $viewModel.selectedApp,
                            loadError: viewModel.chartsLoadError,
                            history: viewModel.searchHistory,
                            onSelectHistory: { term in
                                viewModel.searchText = term
                                performSearch()
                            },
                            onClearHistory: {
                                viewModel.searchHistory.removeAll()
                                viewModel.saveSearchHistory()
                            },
                            onRefresh: {
                                viewModel.chartsLoadError = nil
                                loadTopCharts()
                            },
                            onAcquire: { app in
                                acquireApp(app)
                            }
                        )
                    } else if viewModel.searchResults.isEmpty {
                        VStack(spacing: 16) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 48))
                                .foregroundColor(.secondary)
                            Text("未找到 \"\(viewModel.searchText)\"")
                                .font(.headline)
                            Text("尝试其他关键词或切换地区")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(viewModel.searchResults, selection: $viewModel.selectedApp) { app in
                            AppSearchRow(app: app)
                                .tag(app)
                        }
                        .listStyle(.plain)
                    }
                }
                .frame(width: max(400, geometry.size.width * 0.4))
                
                Divider()
                
                // 右侧：应用详情 - 占用剩余空间
                if let app = viewModel.selectedApp {
                    AppDetailView(app: app)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 16) {
                        Image(systemName: "apps.iphone")
                            .font(.system(size: 64))
                            .foregroundColor(.secondary)
                        Text("选择一个应用查看详情")
                            .font(.headline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .navigationTitle("搜索")
        .onAppear {
            // 检查是否需要刷新（首次加载或账户切换后）
            let needsRefresh = accountManager.needsRefresh(lastToken: viewModel.lastAccountRefreshToken)
            
            if !viewModel.hasInitialized {
                // 首次启动时的初始化
                syncStorefrontWithCurrentAccount()
                loadTopCharts()
                viewModel.hasInitialized = true
                viewModel.lastAccountRefreshToken = accountManager.accountRefreshToken
            } else if needsRefresh {
                // 账户切换后需要刷新
                secureLog("[SearchView] 检测到账户切换，刷新数据", level: .info)
                syncStorefrontWithCurrentAccount()
                viewModel.searchResults = []
                viewModel.selectedApp = nil
                loadTopCharts()
                viewModel.lastAccountRefreshToken = accountManager.accountRefreshToken
            }
        }
        .onChange(of: accountManager.accountRefreshToken) { oldValue, newValue in
            // 账户切换时实时响应
            if oldValue != newValue && viewModel.hasInitialized {
                secureLog("[SearchView] accountRefreshToken 变化，同步地区并刷新数据", level: .info)
                syncStorefrontWithCurrentAccount()
                viewModel.searchResults = []
                viewModel.selectedApp = nil
                loadTopCharts()
                viewModel.lastAccountRefreshToken = newValue
            }
        }
    }
    
    private func performSearch() {
        guard !viewModel.searchText.isEmpty else { return }
        
        if !viewModel.searchHistory.contains(viewModel.searchText) {
            viewModel.searchHistory.insert(viewModel.searchText, at: 0)
            if viewModel.searchHistory.count > 10 {
                viewModel.searchHistory.removeLast()
            }
            viewModel.saveSearchHistory()
        }
        
        viewModel.isSearching = true
        viewModel.selectedApp = nil
        
        Task {
            do {
                // 使用当前选中的地区进行搜索（与排行榜一致）
                // 如果有当前账户且地区匹配，使用账户信息
                let searchAccount: AppleAccount
                if let currentAccount = accountManager.currentAccount,
                   currentAccount.storefront == viewModel.selectedStorefront {
                    searchAccount = currentAccount
                } else {
                    // 创建一个临时账户用于指定地区搜索
                    searchAccount = AppleAccount(email: "", storefront: viewModel.selectedStorefront)
                }
                let api = AppStoreAPI(account: searchAccount)
                let results = try await api.searchApps(query: viewModel.searchText)
                
                await MainActor.run {
                    viewModel.searchResults = results
                    viewModel.isSearching = false
                }
            } catch {
                await MainActor.run {
                    viewModel.searchResults = []
                    viewModel.isSearching = false
                }
            }
        }
    }
    
    private func clearSearch() {
        viewModel.searchText = ""
        viewModel.searchResults = []
        viewModel.selectedApp = nil
    }
    
    /// 同步地区选择器与当前账户
    private func syncStorefrontWithCurrentAccount() {
        if let account = accountManager.currentAccount, account.isLoggedIn {
            // 始终更新地区选择器以匹配当前账户
            let previousStorefront = viewModel.selectedStorefront
            viewModel.selectedStorefront = account.storefront
            secureLog("[SearchView] 同步地区选择器: \(previousStorefront.name) -> \(account.storefront.name)", level: .debug)
        }
    }
    
    private func loadTopCharts(retryCount: Int = 0) {
        viewModel.isLoadingCharts = true
        viewModel.chartsLoadError = nil
        
        let maxRetries = 3
        let retryDelay: UInt64 = 1_000_000_000 // 1秒
        
        Task {
            do {
                // 使用选中的地区来加载排行榜
                let account = AppleAccount(email: "", storefront: viewModel.selectedStorefront)
                let api = AppStoreAPI(account: account)
                
                // 获取分类 ID（全部分类时传 nil）
                let genreId = viewModel.selectedCategory == .all ? nil : viewModel.selectedCategory.genreId
                
                // 并行加载免费榜和付费榜
                async let freeApps = api.getTopCharts(type: .topFree, genreId: genreId, limit: 25)
                async let paidApps = api.getTopCharts(type: .topPaid, genreId: genreId, limit: 25)
                
                var (free, paid) = try await (freeApps, paidApps)
                
                // 获取详细信息（包括版本）- 批量查询
                let freeIds = free.map { $0.trackId }
                let paidIds = paid.map { $0.trackId }
                
                // 并行获取详细信息（这一步失败不影响基本功能）
                do {
                    async let freeDetails = api.lookupApps(trackIds: freeIds)
                    async let paidDetails = api.lookupApps(trackIds: paidIds)
                    
                    let (freeDetailMap, paidDetailMap) = try await (freeDetails, paidDetails)
                    
                    // 合并详细信息
                    free = free.map { app in
                        if let detail = freeDetailMap[app.trackId] {
                            return detail
                        }
                        return app
                    }
                    
                    paid = paid.map { app in
                        if let detail = paidDetailMap[app.trackId] {
                            return detail
                        }
                        return app
                    }
                } catch {
                    // 获取详细信息失败时只记录日志，不影响基本显示
                    secureLog("[SearchView] 获取应用详细信息失败: \(error)", level: .warning)
                }
                
                await MainActor.run {
                    viewModel.topFreeApps = free
                    viewModel.topPaidApps = paid
                    viewModel.isLoadingCharts = false
                    viewModel.chartsLoadError = nil
                }
            } catch {
                secureLog("[SearchView] 加载排行榜失败 (尝试 \(retryCount + 1)/\(maxRetries)): \(error)", level: .error)
                
                // 如果还有重试次数，则重试
                if retryCount < maxRetries - 1 {
                    secureLog("[SearchView] 将在 1 秒后重试...", level: .info)
                    try? await Task.sleep(nanoseconds: retryDelay)
                    await MainActor.run {
                        loadTopCharts(retryCount: retryCount + 1)
                    }
                } else {
                    // 已达最大重试次数
                    await MainActor.run {
                        viewModel.isLoadingCharts = false
                        // 根据错误类型设置友好的错误信息
                        let errorMessage = error.localizedDescription
                        if errorMessage.contains("timed out") || errorMessage.contains("超时") {
                            viewModel.chartsLoadError = "网络请求超时，请检查网络连接后重试"
                        } else if errorMessage.contains("network") || errorMessage.contains("网络") || errorMessage.contains("Internet") {
                            viewModel.chartsLoadError = "网络连接失败，请检查网络设置"
                        } else if errorMessage.contains("decode") || errorMessage.contains("parse") || errorMessage.contains("解析") {
                            viewModel.chartsLoadError = "数据解析失败，请稍后重试"
                        } else {
                            viewModel.chartsLoadError = "加载排行榜失败: \(errorMessage)"
                        }
                    }
                }
            }
        }
    }
    
    /// 获取应用（购买并下载）
    private func acquireApp(_ app: AppInfo) {
        // 始终使用当前选中的账户进行购买和下载
        // 用户在左侧"快速切换"中选中哪个账户，就用哪个账户
        
        // 1. 优先使用当前选中的账户
        if let currentAccount = accountManager.currentAccount, currentAccount.isLoggedIn {
            secureLog("[SearchView] 使用当前选中的账户: \(SecureLogger.shared.maskEmail(currentAccount.email)) (\(currentAccount.storefront.name))", level: .debug)
            startDownload(app: app, account: currentAccount)
            return
        }
        
        // 2. 如果没有当前账户但有已登录的账户，提示用户选择
        if !accountManager.loggedInAccounts.isEmpty {
            // 自动使用第一个已登录的账户
            if let firstLoggedIn = accountManager.loggedInAccounts.first {
                secureLog("[SearchView] 当前无选中账户，使用第一个已登录账户: \(SecureLogger.shared.maskEmail(firstLoggedIn.email))", level: .debug)
                startDownload(app: app, account: firstLoggedIn)
            }
            return
        }
        
        // 3. 如果没有已登录账户，提示添加
        NotificationCenter.default.post(name: .addAccount, object: nil)
    }
    
    /// 开始下载任务
    private func startDownload(app: AppInfo, account: AppleAccount) {
        let task = downloadManager.addDownload(app: app, account: account)
        
        // 启动下载任务
        Task {
            await task.start()
        }
        
        // 发送下载开始通知
        NotificationCenter.default.post(name: .downloadStarted, object: task)
    }
}

// MARK: - Search Bar
struct SearchBar: View {
    @Binding var text: String
    @Binding var isSearching: Bool
    let onSearch: () -> Void
    let onClear: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                
                TextField("搜索 App Store...", text: $text)
                    .textFieldStyle(.plain)
                    .onSubmit {
                        onSearch()
                    }
                
                if !text.isEmpty {
                    Button {
                        onClear()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(8)
            
            Button("搜索") {
                onSearch()
            }
            .disabled(text.isEmpty || isSearching)
        }
        .padding()
    }
}

// MARK: - Filter Bar
struct FilterBar: View {
    @Binding var selectedCategory: AppCategory
    @Binding var selectedStorefront: Storefront
    var onCategoryChange: () -> Void
    var onStorefrontChange: () -> Void
    @EnvironmentObject var accountManager: AccountManager
    
    var body: some View {
        HStack {
            // 分类筛选（暂时隐藏）
            // Menu {
            //     ForEach(AppCategory.allCases) { category in
            //         Button(category.rawValue) {
            //             selectedCategory = category
            //             onCategoryChange()
            //         }
            //     }
            // } label: {
            //     Label(selectedCategory.rawValue, systemImage: "line.3.horizontal.decrease.circle")
            // }
            
            Spacer()
            
            // 地区选择器
            Menu {
                ForEach(Storefront.allCases) { storefront in
                    Button("\(storefront.flag) \(storefront.name)") {
                        selectedStorefront = storefront
                        onStorefrontChange()
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(selectedStorefront.flag)
                    Text(selectedStorefront.name)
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
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Color(NSColor.controlBackgroundColor))
    }
}

// MARK: - Top Charts View (排行榜视图)
struct TopChartsView: View {
    let topFreeApps: [AppInfo]
    let topPaidApps: [AppInfo]
    @Binding var selectedChartType: SearchViewModel.ChartType
    @Binding var selectedApp: AppInfo?
    let loadError: String?  // 加载错误信息
    let history: [String]
    let onSelectHistory: (String) -> Void
    let onClearHistory: () -> Void
    let onRefresh: () -> Void
    let onAcquire: (AppInfo) -> Void
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // 搜索历史
                if !history.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("搜索历史", systemImage: "clock.arrow.circlepath")
                                .font(.headline)
                                .foregroundColor(.primary)
                            Spacer()
                            Button {
                                onClearHistory()
                            } label: {
                                Text("清除")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                        
                        FlowLayout(spacing: 10) {
                            ForEach(history, id: \.self) { term in
                                Button {
                                    onSelectHistory(term)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "magnifyingglass")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                        Text(term)
                                            .font(.subheadline)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 20)
                                            .fill(Color(NSColor.controlBackgroundColor))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 20)
                                            .stroke(Color.gray.opacity(0.2), lineWidth: 1)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
                
                // 排行榜头部
                VStack(spacing: 16) {
                    HStack(alignment: .center) {
                        HStack(spacing: 8) {
                            Image(systemName: "chart.line.uptrend.xyaxis")
                                .font(.title2)
                                .foregroundColor(.blue)
                            Text("排行榜")
                                .font(.title2)
                                .fontWeight(.bold)
                        }
                        
                        Spacer()
                        
                        Button {
                            onRefresh()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.body)
                                .foregroundColor(.secondary)
                                .padding(8)
                                .background(Circle().fill(Color(NSColor.controlBackgroundColor)))
                        }
                        .buttonStyle(.plain)
                        .help("刷新排行榜")
                    }
                    
                    // 排行榜类型选择器 - 更美观的设计
                    HStack(spacing: 0) {
                        ForEach(SearchViewModel.ChartType.allCases, id: \.self) { type in
                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    selectedChartType = type
                                }
                            } label: {
                                VStack(spacing: 4) {
                                    Image(systemName: chartIcon(for: type))
                                        .font(.title3)
                                    Text(type.rawValue)
                                        .font(.caption)
                                        .fontWeight(.medium)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(selectedChartType == type ? Color.accentColor : Color.clear)
                                )
                                .foregroundColor(selectedChartType == type ? .white : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(4)
                    .background(
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color(NSColor.controlBackgroundColor))
                    )
                }
                .padding(.horizontal, 20)
                
                // 排行榜列表
                let currentApps = selectedChartType == .topFree ? topFreeApps :
                                  selectedChartType == .topPaid ? topPaidApps : topFreeApps
                                  // selectedChartType == .topGrossing ? topFreeApps : topFreeApps // 畅销榜（已注释）
                
                if currentApps.isEmpty {
                    VStack(spacing: 16) {
                        if let error = loadError {
                            // 显示错误信息
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 48))
                                .foregroundColor(.orange)
                            Text("加载失败")
                                .font(.headline)
                                .foregroundColor(.primary)
                            Text(error)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        } else {
                            Image(systemName: "chart.bar.xaxis")
                                .font(.system(size: 56))
                                .foregroundColor(.secondary.opacity(0.5))
                            Text("暂无排行榜数据")
                                .font(.headline)
                                .foregroundColor(.secondary)
                        }
                        Button {
                            onRefresh()
                        } label: {
                            Label(loadError != nil ? "重试" : "点击加载", systemImage: "arrow.clockwise")
                                .font(.subheadline)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                                .background(Color.accentColor)
                                .foregroundColor(.white)
                                .cornerRadius(20)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 60)
                } else {
                    // 使用单列列表布局，更清晰
                    VStack(spacing: 12) {
                        ForEach(Array(currentApps.enumerated()), id: \.element.id) { index, app in
                            TopChartAppCard(
                                app: app,
                                rank: index + 1,
                                isSelected: selectedApp?.id == app.id,
                                showPrice: selectedChartType == .topPaid,
                                onAcquire: onAcquire
                            )
                            .onTapGesture {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    selectedApp = app
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
            .padding(.vertical, 20)
        }
    }
    
    private func chartIcon(for type: SearchViewModel.ChartType) -> String {
        switch type {
        case .topFree: return "arrow.down.app.fill"
        case .topPaid: return "dollarsign.circle.fill"
        // case .topGrossing: return "chart.bar.fill"
        }
    }
}

// MARK: - Top Chart App Card (排行榜应用卡片)
struct TopChartAppCard: View {
    let app: AppInfo
    let rank: Int
    let isSelected: Bool
    var showPrice: Bool = false
    var onAcquire: ((AppInfo) -> Void)? = nil
    
    @EnvironmentObject var accountManager: AccountManager
    @State private var isAcquiring = false
    
    var body: some View {
        HStack(spacing: 12) {
            // 排名徽章 - 前三名特殊样式
            ZStack {
                if rank <= 3 {
                    // 前三名使用渐变背景
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: rankGradientColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 28, height: 28)
                        .shadow(color: rankShadowColor.opacity(0.4), radius: 3, x: 0, y: 1)
                } else {
                    Circle()
                        .fill(Color.gray.opacity(0.15))
                        .frame(width: 28, height: 28)
                }
                
                if rank <= 3 {
                    Text("\(rank)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                } else {
                    Text("\(rank)")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 28)
            
            // 应用图标
            AsyncImage(url: app.iconURL) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.gray.opacity(0.2))
            }
            .frame(width: 52, height: 52)
            .cornerRadius(12)
            
            // 应用信息 - 使用更紧凑的布局
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .foregroundColor(.primary)
                
                Text(app.seller)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                
                HStack(spacing: 6) {
                    // 版本
                    if !app.version.isEmpty {
                        Text("v\(app.version)")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    
                    // 评分
                    if let rating = app.rating, rating > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                                .foregroundColor(.orange)
                            Text(String(format: "%.1f", rating))
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    // 文件大小
                    if app.fileSizeBytes != nil {
                        Text(app.formattedFileSize)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                }
            }
            
            Spacer(minLength: 8)
            
            // 右侧：获取按钮
            // 检查是否有登录账号
            if accountManager.loggedInAccounts.isEmpty {
                // 没有登录账号，显示灰色按钮并提示
                Button {
                    // 触发添加账号
                    NotificationCenter.default.post(name: .addAccount, object: nil)
                } label: {
                    Text("登录")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.gray.opacity(0.15))
                        .cornerRadius(14)
                }
                .buttonStyle(.plain)
                .help("请先登录 Apple ID")
            } else {
                Button {
                    if let onAcquire = onAcquire {
                        isAcquiring = true
                        onAcquire(app)
                        // 延迟重置状态，让用户看到反馈
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            isAcquiring = false
                        }
                    }
                } label: {
                    if isAcquiring {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 50, height: 26)
                    } else if showPrice && !app.isFree {
                        Text(app.formattedPrice)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.blue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(Color.blue.opacity(0.12))
                            .cornerRadius(14)
                    } else {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.system(size: 11))
                            Text("获取")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundColor(.blue)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.blue.opacity(0.12))
                        .cornerRadius(14)
                    }
                }
                .buttonStyle(.plain)
                .disabled(isAcquiring)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isSelected ? Color.accentColor.opacity(0.08) : Color(NSColor.controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(
                    isSelected ? Color.accentColor.opacity(0.5) : Color.gray.opacity(0.1),
                    lineWidth: isSelected ? 2 : 1
                )
        )
        .contentShape(Rectangle())
    }
    
    // 排名渐变颜色
    private var rankGradientColors: [Color] {
        switch rank {
        case 1: return [Color(red: 1.0, green: 0.84, blue: 0.0), Color(red: 1.0, green: 0.65, blue: 0.0)] // 金色
        case 2: return [Color(red: 0.75, green: 0.75, blue: 0.8), Color(red: 0.6, green: 0.6, blue: 0.65)] // 银色
        case 3: return [Color(red: 0.8, green: 0.5, blue: 0.2), Color(red: 0.7, green: 0.4, blue: 0.15)] // 铜色
        default: return [Color.blue.opacity(0.7), Color.blue.opacity(0.5)]
        }
    }
    
    // 排名阴影颜色
    private var rankShadowColor: Color {
        switch rank {
        case 1: return Color.orange
        case 2: return Color.gray
        case 3: return Color.brown
        default: return Color.blue
        }
    }
}

// MARK: - Search History View (保留向后兼容)
struct SearchHistoryView: View {
    let history: [String]
    let onSelect: (String) -> Void
    let onClear: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !history.isEmpty {
                HStack {
                    Text("搜索历史")
                        .font(.headline)
                    Spacer()
                    Button("清除") {
                        onClear()
                    }
                    .font(.caption)
                }
                
                FlowLayout(spacing: 8) {
                    ForEach(history, id: \.self) { term in
                        Button {
                            onSelect(term)
                        } label: {
                            Text(term)
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.gray.opacity(0.1))
                                .cornerRadius(16)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            
            Text("热门搜索")
                .font(.headline)
            
            FlowLayout(spacing: 8) {
                ForEach(["微信", "抖音", "支付宝", "淘宝", "王者荣耀", "原神", "QQ", "网易云音乐"], id: \.self) { term in
                    Button {
                        onSelect(term)
                    } label: {
                        Text(term)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.1))
                            .cornerRadius(16)
                    }
                    .buttonStyle(.plain)
                }
            }
            
            Spacer()
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Flow Layout
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
        return result.size
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x,
                                       y: bounds.minY + result.positions[index].y),
                          proposal: .unspecified)
        }
    }
    
    struct FlowResult {
        var size: CGSize = .zero
        var positions: [CGPoint] = []
        
        init(in maxWidth: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0
            var y: CGFloat = 0
            var maxHeight: CGFloat = 0
            
            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)
                
                if x + size.width > maxWidth && x > 0 {
                    x = 0
                    y += maxHeight + spacing
                    maxHeight = 0
                }
                
                positions.append(CGPoint(x: x, y: y))
                maxHeight = max(maxHeight, size.height)
                x += size.width + spacing
            }
            
            size = CGSize(width: maxWidth, height: y + maxHeight)
        }
    }
}

// MARK: - App Search Row
struct AppSearchRow: View {
    let app: AppInfo
    
    var body: some View {
        HStack(spacing: 12) {
            AsyncImage(url: app.iconURL) { image in
                image
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.gray.opacity(0.2))
            }
            .frame(width: 60, height: 60)
            .cornerRadius(12)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name)
                    .font(.headline)
                    .lineLimit(1)
                
                Text(app.seller)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                
                HStack(spacing: 8) {
                    Text(app.formattedPrice)
                        .font(.caption)
                        .foregroundColor(app.isFree ? .green : .blue)
                    
                    if let rating = app.rating {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill")
                                .font(.caption2)
                                .foregroundColor(.orange)
                            Text(String(format: "%.1f", rating))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    Text(app.formattedFileSize)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
        }
        .padding(.vertical, 8)
    }
}

// MARK: - App Detail View
struct AppDetailView: View {
    let app: AppInfo
    
    @EnvironmentObject var accountManager: AccountManager
    @EnvironmentObject var downloadManager: DownloadManager
    
    @State private var isDownloading = false
    @State private var downloadProgress: Double = 0
    @State private var error: String?
    @State private var showAccountPicker = false
    
    // 版本历史相关状态
    @State private var versionIds: [String] = []  // 版本 ID 列表（快速获取）
    @State private var loadedVersions: [String: AppStoreAPI.AppVersion] = [:]  // 已加载的版本详情（按 ID 缓存）
    @State private var selectedVersion: AppStoreAPI.AppVersion? = nil
    @State private var isLoadingVersionIds = false  // 是否正在加载版本 ID 列表
    @State private var isLoadingVersionDetails = false  // 是否正在加载版本详情
    @State private var showVersionHistory = false  // 是否展开版本历史列表
    @State private var currentPage = 0  // 当前页码（从 0 开始）
    @State private var needsPurchase = false  // 是否需要购买才能查看版本历史
    @State private var isPurchasing = false  // 是否正在购买
    @State private var useBilinAPI = false  // 是否使用 Bilin API 数据
    @State private var bilinVersions: [BilinVersionInfo] = []  // Bilin API 版本列表
    private let versionsPerPage = 10  // 每页显示的版本数
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 16) {
                    AsyncImage(url: app.iconURL) { image in
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    } placeholder: {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(Color.gray.opacity(0.2))
                    }
                    .frame(width: 128, height: 128)
                    .cornerRadius(20)
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Text(app.name)
                            .font(.title)
                            .fontWeight(.bold)
                        
                        Text(app.seller)
                            .font(.title3)
                            .foregroundColor(.secondary)
                        
                        HStack(spacing: 16) {
                            VStack {
                                Text(app.formattedRating)
                                    .font(.caption)
                                Text("评分")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            
                            Divider()
                                .frame(height: 30)
                            
                            VStack {
                                Text(app.contentRating ?? "4+")
                                    .font(.caption)
                                Text("年龄")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                            
                            Divider()
                                .frame(height: 30)
                            
                            VStack {
                                Text(app.formattedFileSize)
                                    .font(.caption)
                                Text("大小")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        Spacer()
                        
                        HStack {
                            Button {
                                // 优先使用当前选中的账户
                                if let currentAccount = accountManager.currentAccount, currentAccount.isLoggedIn {
                                    startDownload(with: currentAccount)
                                } else if accountManager.loggedInAccounts.isEmpty {
                                    // 没有已登录账号，提示添加
                                    NotificationCenter.default.post(name: .addAccount, object: nil)
                                } else {
                                    // 有已登录账户但没有当前选中的，使用第一个
                                    startDownload(with: accountManager.loggedInAccounts[0])
                                }
                            } label: {
                                if isDownloading {
                                    HStack(spacing: 8) {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                        Text("处理中...")
                                            .font(.subheadline)
                                    }
                                    .frame(width: 120)
                                } else {
                                    Label(app.isFree ? "获取" : app.formattedPrice, systemImage: "arrow.down.circle.fill")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isDownloading)
                            
                            // 三个点图标（已注释下拉账户选择功能，仅保留图标）
                            if accountManager.loggedInAccounts.count > 1 {
                                /*
                                Menu {
                                    ForEach(accountManager.loggedInAccounts) { account in
                                        Button {
                                            startDownload(with: account)
                                        } label: {
                                            Label {
                                                VStack(alignment: .leading) {
                                                    Text(account.email)
                                                    Text(account.storefront.name)
                                                        .font(.caption)
                                                }
                                            } icon: {
                                                Text(account.regionFlag)
                                            }
                                        }
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                }
                                .disabled(isDownloading)
                                */
                                Image(systemName: "ellipsis.circle")
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }
                
                if let error = error {
                    Text(error)
                        .foregroundColor(.red)
                        .font(.caption)
                }
                
                Divider()
                
                // 版本区域 - 可展开查看历史版本
                VStack(alignment: .leading, spacing: 12) {
                    // 版本标题栏
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("版本 \(selectedVersion?.version ?? app.version)")
                                    .font(.headline)
                                
                                if selectedVersion != nil && selectedVersion?.id != versionIds.first {
                                    Text("历史版本")
                                        .font(.caption2)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.2))
                                        .foregroundColor(.orange)
                                        .cornerRadius(4)
                                }
                            }
                            
                            if selectedVersion != nil && selectedVersion?.version != app.version {
                                Text("当前最新版本: \(app.version)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        
                        Spacer()
                        
                        // 展开/折叠历史版本
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if !showVersionHistory && versionIds.isEmpty {
                                    loadVersionIds()
                                }
                                showVersionHistory.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if isLoadingVersionIds {
                                    ProgressView()
                                        .scaleEffect(0.7)
                                } else {
                                    Image(systemName: "clock.arrow.circlepath")
                                }
                                Text("历史版本")
                                    .font(.subheadline)
                                Image(systemName: showVersionHistory ? "chevron.up" : "chevron.down")
                                    .font(.caption)
                            }
                            .foregroundColor(.blue)
                        }
                        .buttonStyle(.plain)
                        .disabled(isLoadingVersionIds || accountManager.loggedInAccounts.isEmpty)
                    }
                    
                    // 版本更新说明
                    if let notes = selectedVersion?.releaseNotes ?? app.releaseNotes {
                        Text(notes)
                            .font(.body)
                            .foregroundColor(.secondary)
                            .lineLimit(showVersionHistory ? nil : 3)
                    }
                    
                    // 选中版本的详细信息
                    if let version = selectedVersion {
                        HStack(spacing: 16) {
                            if let size = version.fileSizeBytes {
                                Label(ByteCountFormatter.string(fromByteCount: size, countStyle: .file), systemImage: "internaldrive")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            // 注意：API 不提供版本发布日期，只有应用首发日期
                            // 所以这里不显示日期，避免误导用户
                        }
                    }
                    
                    // 版本历史列表（展开时显示）
                    if showVersionHistory {
                        Divider()
                            .padding(.vertical, 4)
                        
                        if isLoadingVersionIds {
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
                        } else if useBilinAPI && !bilinVersions.isEmpty {
                            // 使用 Bilin API 数据显示版本列表
                            let totalBilinPages = max(1, (bilinVersions.count + versionsPerPage - 1) / versionsPerPage)
                            let bilinStartIndex = currentPage * versionsPerPage
                            let bilinEndIndex = min(bilinStartIndex + versionsPerPage, bilinVersions.count)
                            let currentPageBilinVersions = Array(bilinVersions[bilinStartIndex..<bilinEndIndex])
                            
                            // 数据来源标识
                            HStack {
                                Label("来源: Bilin API", systemImage: "globe")
                                    .font(.caption2)
                                    .foregroundColor(.blue)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.blue.opacity(0.1))
                                    .cornerRadius(4)
                                Spacer()
                            }
                            .padding(.bottom, 4)
                            
                            // 版本列表
                            VStack(spacing: 0) {
                                ForEach(currentPageBilinVersions) { version in
                                    BilinVersionRowView(
                                        version: version,
                                        isLatest: version.id == bilinVersions.first?.id,
                                        onDownload: {
                                            downloadBilinVersion(version)
                                        }
                                    )
                                    
                                    if version.id != currentPageBilinVersions.last?.id {
                                        Divider()
                                            .padding(.leading, 8)
                                    }
                                }
                            }
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(8)
                            
                            // 分页控制栏
                            HStack(spacing: 16) {
                                // 版本统计
                                Text("共 \(bilinVersions.count) 个版本")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                
                                Spacer()
                                
                                // 分页导航
                                HStack(spacing: 8) {
                                    // 上一页按钮
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            currentPage = max(0, currentPage - 1)
                                        }
                                    } label: {
                                        Image(systemName: "chevron.left")
                                            .font(.caption)
                                            .foregroundColor(currentPage > 0 ? .blue : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(currentPage == 0)
                                    
                                    // 页码信息
                                    Text("\(currentPage + 1) / \(totalBilinPages)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .frame(minWidth: 50)
                                    
                                    // 下一页按钮
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            currentPage = min(totalBilinPages - 1, currentPage + 1)
                                        }
                                    } label: {
                                        Image(systemName: "chevron.right")
                                            .font(.caption)
                                            .foregroundColor(currentPage < totalBilinPages - 1 ? .blue : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(currentPage >= totalBilinPages - 1)
                                }
                                
                                // 刷新按钮
                                Button {
                                    loadVersionIds()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.caption)
                                        .foregroundColor(.blue)
                                }
                                .buttonStyle(.plain)
                                .disabled(isLoadingVersionIds)
                                .help("刷新版本列表")
                            }
                            .padding(.top, 8)
                        } else if versionIds.isEmpty && bilinVersions.isEmpty {
                            HStack {
                                Spacer()
                                VStack(spacing: 12) {
                                    Image(systemName: needsPurchase ? "cart.badge.questionmark" : "clock.badge.questionmark")
                                        .font(.title)
                                        .foregroundColor(needsPurchase ? .orange : .secondary)
                                    
                                    if needsPurchase {
                                        Text("需要先购买此应用")
                                            .font(.subheadline)
                                            .foregroundColor(.primary)
                                        Text("购买后即可查看和下载历史版本")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                        
                                        Button {
                                            purchaseAndLoadVersions()
                                        } label: {
                                            if isPurchasing {
                                                HStack(spacing: 6) {
                                                    ProgressView()
                                                        .scaleEffect(0.7)
                                                    Text("购买中...")
                                                        .font(.subheadline)
                                                }
                                                .frame(width: 120)
                                            } else {
                                                HStack(spacing: 4) {
                                                    Image(systemName: "cart.fill")
                                                        .font(.system(size: 12))
                                                    Text(app.isFree ? "获取应用" : "购买应用")
                                                        .font(.subheadline)
                                                }
                                            }
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .disabled(isPurchasing)
                                        .padding(.top, 4)
                                    } else {
                                        Text("无法获取版本历史")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.vertical, 20)
                        } else {
                            // 分页信息
                            let totalPages = max(1, (versionIds.count + versionsPerPage - 1) / versionsPerPage)
                            let startIndex = currentPage * versionsPerPage
                            let endIndex = min(startIndex + versionsPerPage, versionIds.count)
                            let currentPageVersionIds = Array(versionIds[startIndex..<endIndex])
                            
                            // 版本列表
                            VStack(spacing: 0) {
                                if isLoadingVersionDetails {
                                    HStack {
                                        Spacer()
                                        VStack(spacing: 8) {
                                            ProgressView()
                                            Text("正在加载版本详情...")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .padding(.vertical, 20)
                                } else {
                                    ForEach(currentPageVersionIds, id: \.self) { versionId in
                                        if let version = loadedVersions[versionId] {
                                            VersionRowView(
                                                version: version,
                                                isLatest: versionId == versionIds.first,
                                                onDownload: {
                                                    selectedVersion = version
                                                    downloadSelectedVersion()
                                                }
                                            )
                                            
                                            if versionId != currentPageVersionIds.last {
                                                Divider()
                                                    .padding(.leading, 8)
                                            }
                                        } else {
                                            // 版本详情未加载时显示占位符
                                            HStack {
                                                Text("版本 ID: \(versionId)")
                                                    .font(.caption)
                                                    .foregroundColor(.secondary)
                                                Spacer()
                                                ProgressView()
                                                    .scaleEffect(0.6)
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 10)
                                        }
                                    }
                                }
                            }
                            .background(Color(NSColor.controlBackgroundColor))
                            .cornerRadius(8)
                            
                            // 分页控制栏
                            HStack(spacing: 16) {
                                // 版本统计
                                Text("共 \(versionIds.count) 个版本")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                
                                Spacer()
                                
                                // 分页导航
                                HStack(spacing: 8) {
                                    // 上一页按钮
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            currentPage = max(0, currentPage - 1)
                                        }
                                        // 加载新页面的版本详情
                                        loadCurrentPageVersionDetails()
                                    } label: {
                                        Image(systemName: "chevron.left")
                                            .font(.caption)
                                            .foregroundColor(currentPage > 0 ? .blue : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(currentPage == 0 || isLoadingVersionDetails)
                                    
                                    // 页码信息
                                    Text("\(currentPage + 1) / \(totalPages)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .frame(minWidth: 50)
                                    
                                    // 下一页按钮
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            currentPage = min(totalPages - 1, currentPage + 1)
                                        }
                                        // 加载新页面的版本详情
                                        loadCurrentPageVersionDetails()
                                    } label: {
                                        Image(systemName: "chevron.right")
                                            .font(.caption)
                                            .foregroundColor(currentPage < totalPages - 1 ? .blue : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(currentPage >= totalPages - 1 || isLoadingVersionDetails)
                                }
                                
                                // 刷新按钮
                                Button {
                                    loadVersionIds()
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.caption)
                                        .foregroundColor(.blue)
                                }
                                .buttonStyle(.plain)
                                .disabled(isLoadingVersionIds || isLoadingVersionDetails)
                                .help("刷新版本列表")
                            }
                            .padding(.top, 8)
                        }
                    }
                }
                
                Divider()
                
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
                
                VStack(alignment: .leading, spacing: 12) {
                    Text("信息")
                        .font(.headline)
                    
                    InfoRow(label: "Bundle ID", value: app.bundleId)
                    InfoRow(label: "Track ID", value: String(app.trackId))
                    InfoRow(label: "版本", value: app.version)
                    InfoRow(label: "最低系统", value: app.minimumOsVersion ?? "未知")
                    
                    if !app.genres.isEmpty {
                        InfoRow(label: "分类", value: app.genres.joined(separator: ", "))
                    }
                }
            }
            .padding()
        }
        .onChange(of: app.trackId) { oldValue, newValue in
            // 当应用改变时，重置版本历史状态
            if oldValue != newValue {
                versionIds = []
                loadedVersions = [:]
                selectedVersion = nil
                isLoadingVersionIds = false
                isLoadingVersionDetails = false
                showVersionHistory = false
                currentPage = 0  // 重置页码
                needsPurchase = false  // 重置购买状态
                isPurchasing = false
                useBilinAPI = false  // 重置 Bilin API 状态
                bilinVersions = []
            }
        }
        .sheet(isPresented: $showAccountPicker) {
            AccountPickerSheet(app: app) { account in
                startDownload(with: account)
            }
        }
    }
    
    // MARK: - 从 Bilin API 获取版本历史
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
        
        secureLog("[AppDetailView] 请求 Bilin API: \(url.absoluteString)", level: .debug)
        
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            
            if let httpResponse = response as? HTTPURLResponse {
                secureLog("[AppDetailView] Bilin API 响应状态码: \(httpResponse.statusCode)", level: .debug)
            }
            
            let bilinResponse = try JSONDecoder().decode(BilinHistoryResponse.self, from: data)
            
            secureLog("[AppDetailView] Bilin API 解析结果: code=\(bilinResponse.code), total=\(bilinResponse.total)", level: .debug)
            
            if bilinResponse.code == 200 && !bilinResponse.data.isEmpty {
                secureLog("[AppDetailView] ✓ 从 Bilin API 获取到 \(bilinResponse.data.count) 个版本", level: .info)
                return bilinResponse.data
            }
            return []
        } catch {
            secureLog("[AppDetailView] ✗ Bilin API 请求失败: \(error.localizedDescription)", level: .warning)
            throw error
        }
    }
    
    // MARK: - 加载版本 ID 列表（优先使用 Bilin API）
    private func loadVersionIds() {
        isLoadingVersionIds = true
        loadedVersions = [:]  // 清空已加载的版本详情
        currentPage = 0  // 重置页码
        needsPurchase = false  // 重置购买状态
        useBilinAPI = false  // 重置 Bilin API 状态
        bilinVersions = []  // 清空 Bilin 版本
        
        Task {
            // 步骤 1: 优先尝试 Bilin API
            do {
                secureLog("[AppDetailView] 尝试从 Bilin API 获取版本历史...", level: .debug)
                let versions = try await fetchBilinVersions(trackId: app.trackId)
                
                if !versions.isEmpty {
                    await MainActor.run {
                        bilinVersions = versions
                        useBilinAPI = true
                        isLoadingVersionIds = false
                        needsPurchase = false
                        secureLog("[AppDetailView] 使用 Bilin API 数据，共 \(versions.count) 个版本", level: .info)
                    }
                    return
                }
            } catch {
                secureLog("[AppDetailView] Bilin API 获取失败，尝试原有接口: \(error.localizedDescription)", level: .debug)
            }
            
            // 步骤 2: Bilin API 无数据，回退到原有 AppStore API
            guard let account = accountManager.currentAccount ?? accountManager.loggedInAccounts.first else {
                await MainActor.run {
                    error = "请先登录账号以查看历史版本"
                    isLoadingVersionIds = false
                }
                return
            }
            
            do {
                secureLog("[AppDetailView] 使用 AppStore API 获取版本历史...", level: .debug)
                let api = AppStoreAPI(account: account)
                // 快速获取版本 ID 列表
                let ids = try await api.getVersionIds(trackId: app.trackId, bundleId: app.bundleId)
                
                await MainActor.run {
                    versionIds = ids
                    useBilinAPI = false
                    isLoadingVersionIds = false
                    needsPurchase = false
                    // 加载第一页的版本详情
                    loadCurrentPageVersionDetails()
                }
            } catch {
                await MainActor.run {
                    // 检查是否是需要购买的错误
                    let errorMessage = error.localizedDescription
                    if errorMessage.contains("购买") || errorMessage.contains("9610") {
                        needsPurchase = true
                        self.error = nil  // 清除错误消息，使用购买提示代替
                    } else {
                        self.error = "获取版本列表失败: \(errorMessage)"
                        needsPurchase = false
                    }
                    isLoadingVersionIds = false
                }
            }
        }
    }
    
    // MARK: - 购买应用并加载版本历史
    private func purchaseAndLoadVersions() {
        // 优先使用当前选中的账户
        guard let account = accountManager.currentAccount ?? accountManager.loggedInAccounts.first else {
            error = "请先登录账号"
            return
        }
        
        isPurchasing = true
        error = nil
        
        Task {
            do {
                // 使用 AccountManager 的购买方法（带自动令牌刷新）
                let appInfo = app
                _ = try await accountManager.purchaseAppWithTokenRefresh(appInfo, with: account)
                
                await MainActor.run {
                    isPurchasing = false
                    needsPurchase = false
                    // 购买成功后重新加载版本列表
                    loadVersionIds()
                }
            } catch {
                await MainActor.run {
                    isPurchasing = false
                    self.error = "购买失败: \(error.localizedDescription)"
                }
            }
        }
    }
    
    // MARK: - 加载当前页的版本详情
    private func loadCurrentPageVersionDetails() {
        // 优先使用当前选中的账户
        guard let account = accountManager.currentAccount ?? accountManager.loggedInAccounts.first else {
            return
        }
        
        guard !versionIds.isEmpty else {
            return
        }
        
        // 计算当前页需要加载的版本 ID
        let startIndex = currentPage * versionsPerPage
        let endIndex = min(startIndex + versionsPerPage, versionIds.count)
        let currentPageVersionIds = Array(versionIds[startIndex..<endIndex])
        
        // 过滤出还未加载的版本 ID
        let idsToLoad = currentPageVersionIds.filter { loadedVersions[$0] == nil }
        
        guard !idsToLoad.isEmpty else {
            // 所有版本详情已加载
            return
        }
        
        isLoadingVersionDetails = true
        
        Task {
            do {
                let api = AppStoreAPI(account: account)
                // 只加载当前页需要的版本详情
                let details = try await api.getVersionDetails(trackId: app.trackId, versionIds: idsToLoad)
                
                await MainActor.run {
                    // 将加载的版本详情存入缓存
                    for version in details {
                        loadedVersions[version.id] = version
                    }
                    isLoadingVersionDetails = false
                }
            } catch {
                await MainActor.run {
                    self.error = "获取版本详情失败: \(error.localizedDescription)"
                    isLoadingVersionDetails = false
                }
            }
        }
    }
    
    // MARK: - 下载 Bilin 版本
    private func downloadBilinVersion(_ version: BilinVersionInfo) {
        // 优先使用当前选中的账户
        guard let account = accountManager.currentAccount ?? accountManager.loggedInAccounts.first else {
            error = "请先登录账号以下载应用"
            return
        }
        
        // 检查账号是否已登录
        guard account.isLoggedIn else {
            error = "账号未登录，请先登录后再获取应用"
            return
        }
        
        isDownloading = true
        error = nil
        
        secureLog("[AppDetailView] ===== 开始下载 Bilin 版本 =====", level: .info)
        secureLog("[AppDetailView] 应用: \(app.name)", level: .debug)
        secureLog("[AppDetailView] 版本: \(version.bundle_version)", level: .debug)
        secureLog("[AppDetailView] 版本 ID: \(version.external_identifier)", level: .debug)
        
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
        
        // 创建下载任务，传入 Bilin 版本 ID（与原始下载流程一致，由 DownloadManager 处理购买逻辑）
        let task = downloadManager.addDownload(
            app: versionedApp,
            account: account,
            versionId: String(version.external_identifier),
            selectedVersionString: version.bundle_version
        )
        
        // 发送下载开始通知
        NotificationCenter.default.post(name: .downloadStarted, object: task)
        
        Task {
            await task.start()
            
            // 下载完成后更新状态
            await MainActor.run {
                isDownloading = false
                if task.status == .failed {
                    self.error = task.errorMessage
                }
            }
        }
    }
    
    // MARK: - 下载选中的版本
    private func downloadSelectedVersion() {
        // 优先使用当前选中的账户
        guard let account = accountManager.currentAccount ?? accountManager.loggedInAccounts.first else {
            error = "请先登录账号以下载应用"
            return
        }
        
        startDownload(with: account)
    }
    
    // MARK: - 开始下载
    private func startDownload(with account: AppleAccount) {
        // 检查账号是否已登录
        guard account.isLoggedIn else {
            error = "账号未登录，请先登录后再获取应用"
            return
        }
        
        isDownloading = true
        error = nil
        
        // 创建下载任务，传入选中的版本ID和版本号（如果有）
        let versionId = selectedVersion?.id
        let versionString = selectedVersion?.version
        let task = downloadManager.addDownload(app: app, account: account, versionId: versionId, selectedVersionString: versionString)
        
        // 发送下载开始通知
        NotificationCenter.default.post(name: .downloadStarted, object: task)
        
        Task {
            await task.start()
            
            // 下载完成后更新状态
            await MainActor.run {
                isDownloading = false
                if task.status == .failed {
                    error = task.errorMessage
                }
            }
        }
    }
}

struct InfoRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .textSelection(.enabled)
        }
        .font(.subheadline)
    }
}

// MARK: - Version Row View (版本行视图 - 用于内嵌列表)
struct VersionRowView: View {
    let version: AppStoreAPI.AppVersion
    let isLatest: Bool
    let onDownload: () -> Void
    
    @State private var isHovering = false
    @State private var isDownloading = false
    
    var body: some View {
        HStack(spacing: 12) {
            // 版本信息
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("v\(version.version)")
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
                
                HStack(spacing: 12) {
                    if let size = version.fileSizeBytes {
                        Label(ByteCountFormatter.string(fromByteCount: size, countStyle: .file), systemImage: "internaldrive")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    // 注意：API 不提供版本发布日期，所以不显示日期
                }
                
                if let notes = version.releaseNotes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            
            Spacer()
            
            // 获取按钮
            Button {
                isDownloading = true
                onDownload()
                // 延迟重置状态
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    isDownloading = false
                }
            } label: {
                if isDownloading {
                    ProgressView()
                        .scaleEffect(0.7)
                        .frame(width: 50, height: 24)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11))
                        Text("获取")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(.blue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.12))
                    .cornerRadius(14)
                }
            }
            .buttonStyle(.plain)
            .disabled(isDownloading)
            .opacity(isHovering ? 1 : 0.8)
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

// MARK: - Bilin Version Row View (Bilin API 版本行视图)
struct BilinVersionRowView: View {
    let version: BilinVersionInfo
    let isLatest: Bool
    let onDownload: () -> Void
    
    @State private var isHovering = false
    @State private var isDownloading = false
    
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
            
            // 获取按钮
            Button {
                isDownloading = true
                onDownload()
                // 延迟重置状态
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    isDownloading = false
                }
            } label: {
                if isDownloading {
                    ProgressView()
                        .scaleEffect(0.7)
                        .frame(width: 50, height: 24)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11))
                        Text("获取")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundColor(.blue)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.blue.opacity(0.12))
                    .cornerRadius(14)
                }
            }
            .buttonStyle(.plain)
            .disabled(isDownloading)
            .opacity(isHovering ? 1 : 0.8)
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

// MARK: - Version Picker Sheet (保留兼容性，但主要使用内嵌列表)
struct VersionPickerSheet: View {
    let app: AppInfo
    let versions: [AppStoreAPI.AppVersion]
    @Binding var selectedVersion: AppStoreAPI.AppVersion?
    let isLoading: Bool
    let onRefresh: () -> Void
    let onDownload: (AppStoreAPI.AppVersion) -> Void  // 下载回调
    
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("版本历史")
                    .font(.headline)
                
                Spacer()
                
                Button {
                    onRefresh()
                } label: {
                    if isLoading {
                        ProgressView()
                            .scaleEffect(0.7)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .buttonStyle(.plain)
                .disabled(isLoading)
            }
            
            Text(app.name)
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Divider()
            
            if versions.isEmpty && !isLoading {
                VStack(spacing: 12) {
                    Image(systemName: "clock.badge.questionmark")
                        .font(.system(size: 40))
                        .foregroundColor(.secondary)
                    Text("无法获取版本历史")
                        .foregroundColor(.secondary)
                    Text("此应用可能不支持查看历史版本")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 20)
            } else if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在加载版本历史...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 20)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(versions) { version in
                            Button {
                                if selectedVersion?.id == version.id {
                                    // 再次点击取消选择（恢复最新版本）
                                    selectedVersion = nil
                                } else {
                                    selectedVersion = version
                                }
                                dismiss()
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack {
                                            Text("版本 \(version.version)")
                                                .font(.headline)
                                            
                                            if version.id == versions.first?.id {
                                                Text("最新")
                                                    .font(.caption2)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(Color.green.opacity(0.2))
                                                    .foregroundColor(.green)
                                                    .cornerRadius(4)
                                            }
                                        }
                                        
                                        HStack(spacing: 12) {
                                            if let size = version.fileSizeBytes {
                                                Label(ByteCountFormatter.string(fromByteCount: size, countStyle: .file), systemImage: "internaldrive")
                                                    .font(.caption)
                                                    .foregroundColor(.secondary)
                                            }
                                            // 注意：API 不提供版本发布日期，所以不显示日期
                                        }
                                        
                                        if let notes = version.releaseNotes {
                                            Text(notes)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                        }
                                    }
                                    
                                    Spacer()
                                    
                                    if selectedVersion?.id == version.id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.blue)
                                    }
                                }
                                .padding(.vertical, 10)
                                .padding(.horizontal, 12)
                                .background(selectedVersion?.id == version.id ? Color.blue.opacity(0.1) : Color.clear)
                                .cornerRadius(8)
                            }
                            .buttonStyle(.plain)
                            
                            if version.id != versions.last?.id {
                                Divider()
                                    .padding(.leading, 12)
                            }
                        }
                    }
                }
                .frame(maxHeight: 300)
            }
            
            Divider()
            
            HStack {
                if selectedVersion != nil {
                    Button("恢复最新版本") {
                        selectedVersion = nil
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.orange)
                }
                
                Spacer()
                
                if let version = selectedVersion {
                    Button {
                        onDownload(version)
                        dismiss()
                    } label: {
                        Label("下载此版本", systemImage: "arrow.down.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }
                
                Button("取消") {
                    dismiss()
                }
            }
        }
        .padding()
        .frame(width: 400)
    }
}

// MARK: - Account Picker Sheet
struct AccountPickerSheet: View {
    let app: AppInfo
    let onSelect: (AppleAccount) -> Void
    
    @EnvironmentObject var accountManager: AccountManager
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        VStack(spacing: 16) {
            Text("选择下载账号")
                .font(.headline)
            
            Text("使用哪个账号下载 \(app.name)?")
                .font(.subheadline)
                .foregroundColor(.secondary)
            
            Divider()
            
            ForEach(accountManager.loggedInAccounts) { account in
                Button {
                    onSelect(account)
                    dismiss()
                } label: {
                    HStack {
                        Text(account.regionFlag)
                            .font(.title)
                        VStack(alignment: .leading) {
                            Text(account.email)
                            Text(account.storefront.name)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        if account.id == accountManager.currentAccount?.id {
                            Text("当前")
                                .font(.caption)
                                .foregroundColor(.blue)
                        }
                    }
                    .padding(8)
                }
                .buttonStyle(.plain)
            }
            
            Divider()
            
            Button("取消") {
                dismiss()
            }
        }
        .padding()
        .frame(width: 350)
    }
}

#Preview {
    SearchView()
        .environmentObject(AccountManager.shared)
        .environmentObject(DownloadManager.shared)
}