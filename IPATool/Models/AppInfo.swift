//
//  AppInfo.swift
//  IPATool
//
//  ================================================
//  App Store 应用信息模型
//  ================================================
//  
//  这个文件定义了与应用相关的所有数据模型：
//  1. AppInfo - 应用的详细信息
//  2. SearchResult - 搜索结果
//  3. AppSearchItem - 搜索结果中的单个应用
//  4. PurchaseRecord - 购买记录
//  5. DownloadHistory - 下载历史
//  6. AppCategory - 应用分类
//
//  ================================================

import Foundation

// ============================================================
// MARK: - 应用信息模型
// ============================================================
// 存储一个应用的完整信息
// 这些信息来自 App Store 的 API 响应

struct AppInfo: Identifiable, Codable, Hashable {
    
    // ========================================
    // MARK: 基本标识信息
    // ========================================
    
    /// 应用唯一标识符
    /// 使用 Bundle ID 作为 id，用于 ForEach 等
    let id: String
    
    /// App Store 中的轨道 ID
    /// 这是 Apple 分配的数字 ID，用于 API 请求
    /// 例如: 微信的 trackId 是 414478124
    let trackId: Int
    
    /// 应用的 Bundle ID
    /// 这是应用的唯一标识符
    /// 例如: "com.tencent.xin"（微信）
    let bundleId: String
    
    /// 应用名称
    /// 例如: "微信"
    let name: String
    
    /// 应用版本号
    /// 例如: "8.0.32"
    let version: String
    
    /// 开发商/卖家名称
    /// 例如: "Tencent Technology (Shenzhen) Company Limited"
    let seller: String
    
    // ========================================
    // MARK: 展示信息
    // ========================================
    
    /// 应用图标 URL
    /// 通常是 512x512 的高清图标
    let iconURL: URL?
    
    /// 应用描述
    /// App Store 中显示的详细描述
    let description: String?
    
    /// 更新说明
    /// 最新版本的更新内容
    let releaseNotes: String?
    
    /// 发布日期
    /// 当前版本的发布时间
    let releaseDate: Date?
    
    // ========================================
    // MARK: 价格信息
    // ========================================
    
    /// 价格（数字）
    /// 0 表示免费应用
    let price: Double
    
    /// 格式化后的价格
    /// 例如: "免费", "¥6.00", "$0.99"
    let formattedPrice: String
    
    /// 货币代码
    /// 例如: "CNY"（人民币）, "USD"（美元）
    let currency: String
    
    // ========================================
    // MARK: 技术信息
    // ========================================
    
    /// 文件大小（字节）
    /// 例如: 268435456 表示约 256MB
    let fileSizeBytes: Int64?
    
    /// 最低系统版本要求
    /// 例如: "13.0"
    let minimumOsVersion: String?
    
    /// 支持的设备列表
    /// 例如: ["iPhone12,1", "iPad7,5"]
    let supportedDevices: [String]
    
    // ========================================
    // MARK: 媒体信息
    // ========================================
    
    /// 截图 URL 列表
    /// App Store 中展示的应用截图
    let screenshots: [URL]
    
    /// 应用分类/类型
    /// 例如: ["社交", "娱乐"]
    let genres: [String]
    
    // ========================================
    // MARK: 评分信息
    // ========================================
    
    /// 平均评分（0-5）
    /// 例如: 4.8
    let rating: Double?
    
    /// 评分数量
    /// 例如: 15000000 表示 1500 万评分
    let ratingCount: Int?
    
    /// 内容分级
    /// 例如: "4+", "12+", "17+"
    let contentRating: String?
    
    // ========================================
    // MARK: 可用性信息
    // ========================================
    
    /// 应用是否仍在架上
    /// false 表示应用已下架
    var isAvailable: Bool = true
    
    /// 应用可用的地区列表
    /// 某些应用只在特定地区可用
    var storefronts: [Storefront] = []
    
    // ========================================
    // MARK: 初始化方法
    // ========================================
    
    /// 创建应用信息
    /// - Parameters:
    ///   - trackId: App Store 轨道 ID
    ///   - bundleId: 应用的 Bundle ID
    ///   - name: 应用名称
    ///   - version: 版本号
    ///   - seller: 开发商名称
    ///   - 其他参数都有默认值
    init(
        trackId: Int,
        bundleId: String,
        name: String,
        version: String,
        seller: String,
        iconURL: URL? = nil,
        description: String? = nil,
        releaseNotes: String? = nil,
        releaseDate: Date? = nil,
        price: Double = 0,
        formattedPrice: String = "免费",
        currency: String = "CNY",
        fileSizeBytes: Int64? = nil,
        minimumOsVersion: String? = nil,
        supportedDevices: [String] = [],
        screenshots: [URL] = [],
        genres: [String] = [],
        rating: Double? = nil,
        ratingCount: Int? = nil,
        contentRating: String? = nil,
        isAvailable: Bool = true,
        storefronts: [Storefront] = []
    ) {
        self.id = bundleId
        self.trackId = trackId
        self.bundleId = bundleId
        self.name = name
        self.version = version
        self.seller = seller
        self.iconURL = iconURL
        self.description = description
        self.releaseNotes = releaseNotes
        self.releaseDate = releaseDate
        self.price = price
        self.formattedPrice = formattedPrice
        self.currency = currency
        self.fileSizeBytes = fileSizeBytes
        self.minimumOsVersion = minimumOsVersion
        self.supportedDevices = supportedDevices
        self.screenshots = screenshots
        self.genres = genres
        self.rating = rating
        self.ratingCount = ratingCount
        self.contentRating = contentRating
        self.isAvailable = isAvailable
        self.storefronts = storefronts
    }
    
    // ========================================
    // MARK: 计算属性
    // ========================================
    
    /// 是否为免费应用
    var isFree: Bool {
        price == 0
    }
    
    /// 格式化后的文件大小
    /// 例如: "256.5 MB"
    var formattedFileSize: String {
        guard let bytes = fileSizeBytes else { return "未知" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
    
    /// 格式化后的评分显示
    /// 例如: "★★★★☆ (1500万)"
    var formattedRating: String {
        guard let rating = rating else { return "暂无评分" }
        // 根据评分生成星星字符串
        let stars = Int(rating.rounded())
        let starString = String(repeating: "★", count: stars) + String(repeating: "☆", count: 5 - stars)
        // 如果有评分数量，添加到后面
        if let count = ratingCount {
            return "\(starString) (\(formatNumber(count)))"
        }
        return starString
    }
    
    /// 格式化大数字
    /// - Parameter num: 原始数字
    /// - Returns: 格式化后的字符串，如 "1.5万"
    private func formatNumber(_ num: Int) -> String {
        if num >= 10000 {
            return String(format: "%.1f万", Double(num) / 10000)
        }
        return "\(num)"
    }
}

// ============================================================
// MARK: - 搜索结果模型
// ============================================================
// App Store 搜索 API 返回的结果格式

struct SearchResult: Codable {
    /// 结果数量
    let resultCount: Int
    
    /// 搜索结果列表
    let results: [AppSearchItem]
}

// ============================================================
// MARK: - 搜索结果项
// ============================================================
// App Store API 返回的原始数据格式
// 字段名称需要与 API 返回的 JSON 字段完全匹配

struct AppSearchItem: Codable {
    let trackId: Int              // 应用 ID
    let trackName: String         // 应用名称
    let bundleId: String          // Bundle ID
    let version: String           // 版本号
    let sellerName: String        // 开发商名称
    let artworkUrl512: String?    // 512x512 图标 URL
    let artworkUrl100: String?    // 100x100 图标 URL
    let description: String?      // 应用描述
    let releaseNotes: String?     // 更新说明
    let releaseDate: String?      // 应用首次发布日期（ISO 8601 格式）
    let currentVersionReleaseDate: String? // 当前版本发布日期（ISO 8601 格式）- 这是正确的版本日期
    let price: Double?            // 价格
    let formattedPrice: String?   // 格式化价格
    let currency: String?         // 货币代码
    let fileSizeBytes: String?    // 文件大小（字符串格式）
    let minimumOsVersion: String? // 最低系统版本
    let supportedDevices: [String]? // 支持的设备
    let screenshotUrls: [String]? // 截图 URL 列表
    let genres: [String]?         // 应用分类
    let averageUserRating: Double? // 平均评分
    let userRatingCount: Int?     // 评分数量
    let contentAdvisoryRating: String? // 内容分级
    
    /// 将 API 返回的数据转换为 AppInfo 模型
    /// - Returns: 转换后的 AppInfo 对象
    func toAppInfo() -> AppInfo {
        // 解析日期字符串 - 优先使用 currentVersionReleaseDate（当前版本发布日期）
        // 而不是 releaseDate（应用首发日期）
        let dateFormatter = ISO8601DateFormatter()
        let releaseDateTime = (currentVersionReleaseDate ?? releaseDate).flatMap { dateFormatter.date(from: $0) }
        
        return AppInfo(
            trackId: trackId,
            bundleId: bundleId,
            name: trackName,
            version: version,
            seller: sellerName,
            // 优先使用 512 尺寸的图标，如果没有则使用 100 尺寸
            iconURL: (artworkUrl512 ?? artworkUrl100).flatMap { URL(string: $0) },
            description: description,
            releaseNotes: releaseNotes,
            releaseDate: releaseDateTime,
            price: price ?? 0,
            formattedPrice: formattedPrice ?? "免费",
            currency: currency ?? "CNY",
            fileSizeBytes: fileSizeBytes.flatMap { Int64($0) },
            minimumOsVersion: minimumOsVersion,
            supportedDevices: supportedDevices ?? [],
            screenshots: (screenshotUrls ?? []).compactMap { URL(string: $0) },
            genres: genres ?? [],
            rating: averageUserRating,
            ratingCount: userRatingCount,
            contentRating: contentAdvisoryRating
        )
    }
}

// ============================================================
// MARK: - 购买记录
// ============================================================
// 记录用户购买应用的历史

struct PurchaseRecord: Identifiable, Codable {
    /// 记录唯一标识符
    let id: UUID
    
    /// 购买的应用信息
    let app: AppInfo
    
    /// 购买时间
    let purchaseDate: Date
    
    /// 购买使用的账号（邮箱）
    let account: String
    
    /// 购买时的地区
    let storefront: Storefront
    
    /// 创建购买记录
    init(app: AppInfo, account: String, storefront: Storefront) {
        self.id = UUID()
        self.app = app
        self.purchaseDate = Date()  // 使用当前时间
        self.account = account
        self.storefront = storefront
    }
}

// ============================================================
// MARK: - 下载历史
// ============================================================
// 记录用户下载应用的历史

struct DownloadHistory: Identifiable, Codable {
    /// 记录唯一标识符
    let id: UUID
    
    /// 下载的应用信息
    let app: AppInfo
    
    /// 下载时间
    let downloadDate: Date
    
    /// 本地文件路径
    let localPath: String
    
    /// 下载使用的账号（邮箱）
    let account: String
    
    /// 文件大小（字节）
    let fileSize: Int64
    
    /// 创建下载记录
    init(app: AppInfo, localPath: String, account: String, fileSize: Int64) {
        self.id = UUID()
        self.app = app
        self.downloadDate = Date()  // 使用当前时间
        self.localPath = localPath
        self.account = account
        self.fileSize = fileSize
    }
}

// ============================================================
// MARK: - 应用分类枚举
// ============================================================
// App Store 中的应用分类
// 用于分类筛选搜索结果

enum AppCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case games = "游戏"
    case social = "社交"
    case photo = "摄影与录像"
    case entertainment = "娱乐"
    case music = "音乐"
    case productivity = "效率"
    case utilities = "工具"
    case education = "教育"
    case lifestyle = "生活"
    case finance = "财务"
    case health = "健康健美"
    case news = "新闻"
    case travel = "旅游"
    case food = "美食佳饮"
    case shopping = "购物"
    case sports = "体育"
    case books = "图书"
    case business = "商务"
    case developer = "开发者工具"
    case graphics = "图形和设计"
    case medical = "医疗"
    case navigation = "导航"
    case reference = "参考资料"
    case weather = "天气"
    
    var id: String { rawValue }
    
    /// 分类对应的 Genre ID
    /// 这是 Apple API 使用的分类 ID
    var genreId: String {
        switch self {
        case .all: return "0"
        case .games: return "6014"
        case .social: return "6005"
        case .photo: return "6008"
        case .entertainment: return "6016"
        case .music: return "6011"
        case .productivity: return "6007"
        case .utilities: return "6002"
        case .education: return "6017"
        case .lifestyle: return "6012"
        case .finance: return "6015"
        case .health: return "6013"
        case .news: return "6009"
        case .travel: return "6003"
        case .food: return "6023"
        case .shopping: return "6024"
        case .sports: return "6004"
        case .books: return "6018"
        case .business: return "6000"
        case .developer: return "6026"
        case .graphics: return "6027"
        case .medical: return "6020"
        case .navigation: return "6010"
        case .reference: return "6006"
        case .weather: return "6001"
        }
    }
}