//
//  Cookie.swift
//  IPATool
//
//  用于存储和管理 HTTP Cookie
//

import Foundation

/// HTTP Cookie 模型
/// 用于持久化存储和传递认证 Cookie
public struct Cookie: Sendable, Codable, Equatable, Hashable {
    public var name: String
    public var value: String
    public var path: String
    public var domain: String?
    public var expiresAt: TimeInterval?
    public var httpOnly: Bool
    public var secure: Bool

    public init(
        name: String,
        value: String,
        path: String,
        domain: String? = nil,
        expiresAt: TimeInterval? = nil,
        httpOnly: Bool = false,
        secure: Bool = false
    ) {
        self.name = name
        self.value = value
        self.path = path
        self.domain = domain
        self.expiresAt = expiresAt
        self.httpOnly = httpOnly
        self.secure = secure
    }
}

// MARK: - 从 HTTPCookie 创建
public extension Cookie {
    /// 从系统 HTTPCookie 创建
    init(from httpCookie: HTTPCookie) {
        let expires: TimeInterval? = if let expiresDate = httpCookie.expiresDate {
            expiresDate.timeIntervalSince1970
        } else {
            nil
        }
        self.init(
            name: httpCookie.name,
            value: httpCookie.value,
            path: httpCookie.path,
            domain: httpCookie.domain,
            expiresAt: expires,
            httpOnly: httpCookie.isHTTPOnly,
            secure: httpCookie.isSecure
        )
    }
    
    /// 转换为系统 HTTPCookie
    func toHTTPCookie() -> HTTPCookie? {
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name,
            .value: value,
            .path: path
        ]
        
        if let domain = domain {
            properties[.domain] = domain
        }
        
        if let expiresAt = expiresAt {
            properties[.expires] = Date(timeIntervalSince1970: expiresAt)
        }
        
        if secure {
            properties[.secure] = true
        }
        
        return HTTPCookie(properties: properties)
    }
}

// MARK: - Cookie 数组扩展
public extension [Cookie] {
    /// 合并新的 HTTPCookie 到数组中
    /// 相同 name 的 cookie 会被新值覆盖
    mutating func mergeCookies(_ httpCookies: [HTTPCookie]) {
        let cookies = httpCookies.map { Cookie(from: $0) }
        var dict: [String: Cookie] = [:]
        self.forEach { cookie in dict[cookie.name] = cookie }
        cookies.forEach { cookie in dict[cookie.name] = cookie }
        self = Array(dict.values)
    }
    
    /// 从 HTTPURLResponse 提取并合并 Cookie
    mutating func mergeCookies(from response: HTTPURLResponse, url: URL) {
        if let headerFields = response.allHeaderFields as? [String: String] {
            let httpCookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
            mergeCookies(httpCookies)
        }
    }
    
    /// 构建 Cookie 请求头
    /// - Parameter endpoint: 请求的 URL
    /// - Returns: Cookie 请求头数组，格式为 [("Cookie", "name1=value1; name2=value2")]
    func buildCookieHeader(_ endpoint: URL) -> [(String, String)] {
        guard let components = URLComponents(url: endpoint, resolvingAgainstBaseURL: true),
              let requestHost = components.host
        else {
            return []
        }

        let requestPath = components.path.isEmpty ? "/" : components.path
        let validCookies = filterValidCookies(
            for: endpoint,
            components: components,
            requestHost: requestHost,
            requestPath: requestPath
        )

        guard !validCookies.isEmpty else {
            return []
        }

        let cookieHeader = validCookies.joined(separator: "; ")
        return [("Cookie", cookieHeader)]
    }
    
    /// 构建 Cookie 请求头字符串
    /// - Parameter endpoint: 请求的 URL
    /// - Returns: Cookie 字符串，格式为 "name1=value1; name2=value2"
    func buildCookieString(for endpoint: URL) -> String? {
        let headers = buildCookieHeader(endpoint)
        return headers.first?.1
    }

    private func filterValidCookies(
        for endpoint: URL,
        components: URLComponents,
        requestHost: String,
        requestPath: String
    ) -> [String] {
        var validCookies: [String] = []

        for cookie in self {
            guard !cookie.name.isEmpty, !cookie.value.isEmpty else { continue }
            guard isValidCookie(
                cookie,
                for: endpoint,
                components: components,
                requestHost: requestHost,
                requestPath: requestPath
            ) else { continue }
            validCookies.append("\(cookie.name)=\(cookie.value)")
        }

        return validCookies
    }

    private func isValidCookie(
        _ cookie: Cookie,
        for _: URL,
        components: URLComponents,
        requestHost: String,
        requestPath: String
    ) -> Bool {
        if let cookieDomain = cookie.domain {
            guard matchesDomain(cookieDomain: cookieDomain, requestHost: requestHost) else {
                return false
            }
        }

        guard matchesPath(cookiePath: cookie.path, requestPath: requestPath) else {
            return false
        }

        if let expiresAt = cookie.expiresAt {
            guard expiresAt > Date().timeIntervalSince1970 else {
                return false
            }
        }

        if cookie.secure {
            guard components.scheme == "https" else { return false }
        }

        return true
    }

    private func matchesDomain(cookieDomain: String, requestHost: String) -> Bool {
        var normalizedCookieDomain = cookieDomain.lowercased()
        let normalizedRequestHost = requestHost.lowercased()
        
        // 处理以 . 开头的 domain（这是 cookies 的标准格式，表示适用于所有子域）
        if normalizedCookieDomain.hasPrefix(".") {
            normalizedCookieDomain = String(normalizedCookieDomain.dropFirst())
        }

        // 精确匹配
        if normalizedRequestHost == normalizedCookieDomain {
            return true
        }
        
        // 子域匹配：requestHost 以 .cookieDomain 结尾
        if normalizedRequestHost.hasSuffix("." + normalizedCookieDomain) {
            return true
        }
        
        // 顶级域匹配：检查是否共享相同的根域
        // 例如：buy.itunes.apple.com 和 developerservices2.apple.com 都应该能接受 .apple.com 的 cookie
        let requestParts = normalizedRequestHost.components(separatedBy: ".")
        let cookieParts = normalizedCookieDomain.components(separatedBy: ".")
        
        // 如果 cookie domain 是更短的（更通用的），检查 request host 是否以它结尾
        if cookieParts.count <= requestParts.count {
            var matches = true
            for i in 0..<cookieParts.count {
                let requestIndex = requestParts.count - cookieParts.count + i
                if requestParts[requestIndex] != cookieParts[i] {
                    matches = false
                    break
                }
            }
            if matches {
                return true
            }
        }
        
        return false
    }

    private func matchesPath(cookiePath: String, requestPath: String) -> Bool {
        if cookiePath == "/" { return true }
        if requestPath == cookiePath { return true }
        guard requestPath.hasPrefix(cookiePath) else { return false }

        let nextIndex = cookiePath.endIndex
        if nextIndex < requestPath.endIndex {
            let nextChar = requestPath[nextIndex]
            return cookiePath.hasSuffix("/") || nextChar == "/"
        }

        return true
    }
    
    /// 转换为 HTTPCookie 数组
    func toHTTPCookies() -> [HTTPCookie] {
        return compactMap { $0.toHTTPCookie() }
    }
}