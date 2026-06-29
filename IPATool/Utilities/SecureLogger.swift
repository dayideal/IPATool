//
//  SecureLogger.swift
//  IPATool
//
//  安全日志工具
//  ================
//  提供安全的日志输出功能，在生产环境中自动屏蔽敏感信息
//  
//  主要功能：
//  1. 在 DEBUG 模式下输出完整日志
//  2. 在 Release 模式下屏蔽敏感信息
//  3. 提供日志级别控制
//  4. 自动脱敏敏感数据
//

import Foundation
import os.log

// ============================================================================
// MARK: - SecureLogger 主类
// ============================================================================

/// 安全日志工具
/// 
/// 在生产环境中自动屏蔽敏感信息
final class SecureLogger {
    
    // ========================================================================
    // MARK: - 单例模式
    // ========================================================================
    
    static let shared = SecureLogger()
    
    private init() {}
    
    // ========================================================================
    // MARK: - 日志级别
    // ========================================================================
    
    enum LogLevel: Int {
        case debug = 0
        case info = 1
        case warning = 2
        case error = 3
        case none = 4
    }
    
    /// 当前日志级别
    #if DEBUG
    var logLevel: LogLevel = .debug
    #else
    var logLevel: LogLevel = .warning
    #endif
    
    /// 是否在 Release 模式下完全禁用日志
    var disableInRelease: Bool = true
    
    // ========================================================================
    // MARK: - 日志方法
    // ========================================================================
    
    /// 调试日志（仅在 DEBUG 模式下输出）
    func debug(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        #if DEBUG
        log(.debug, message: message, file: file, function: function, line: line)
        #endif
    }
    
    /// 信息日志
    func info(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        log(.info, message: message, file: file, function: function, line: line)
    }
    
    /// 警告日志
    func warning(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        log(.warning, message: message, file: file, function: function, line: line)
    }
    
    /// 错误日志
    func error(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
        log(.error, message: message, file: file, function: function, line: line)
    }
    
    /// 通用日志方法
    private func log(_ level: LogLevel, message: String, file: String, function: String, line: Int) {
        #if DEBUG
        guard level.rawValue >= logLevel.rawValue else { return }
        
        let fileName = (file as NSString).lastPathComponent
        let prefix: String
        
        switch level {
        case .debug:
            prefix = "🔍 [DEBUG]"
        case .info:
            prefix = "ℹ️ [INFO]"
        case .warning:
            prefix = "⚠️ [WARNING]"
        case .error:
            prefix = "❌ [ERROR]"
        case .none:
            return
        }
        
        print("\(prefix) [\(fileName):\(line)] \(function): \(message)")
        #else
        // Release 模式下完全禁用日志输出
        // 只有严重错误才使用 NSLog 记录（用于崩溃诊断）
        if level == .error {
            NSLog("[IPATool] ERROR: %@", message)
        }
        #endif
    }
    
    // ========================================================================
    // MARK: - 敏感数据脱敏
    // ========================================================================
    
    /// 对邮箱地址脱敏
    /// 
    /// 例如：user@example.com -> u***@example.com
    func maskEmail(_ email: String) -> String {
        #if DEBUG
        return email
        #else
        guard let atIndex = email.firstIndex(of: "@") else {
            return "***"
        }
        
        let localPart = String(email[..<atIndex])
        let domainPart = String(email[atIndex...])
        
        if localPart.count <= 2 {
            return "***" + domainPart
        }
        
        return String(localPart.prefix(1)) + "***" + domainPart
        #endif
    }
    
    /// 对密码脱敏
    func maskPassword(_ password: String) -> String {
        return "********"
    }
    
    /// 对 Token 脱敏
    /// 
    /// 只显示前4位和后4位
    func maskToken(_ token: String) -> String {
        #if DEBUG
        return token
        #else
        guard token.count > 8 else {
            return "***"
        }
        return String(token.prefix(4)) + "..." + String(token.suffix(4))
        #endif
    }
    
    /// 对设备ID脱敏
    func maskDeviceId(_ deviceId: String) -> String {
        #if DEBUG
        return deviceId
        #else
        guard deviceId.count > 8 else {
            return "***"
        }
        return String(deviceId.prefix(4)) + "***" + String(deviceId.suffix(4))
        #endif
    }
    
    /// 对响应数据脱敏
    /// 
    /// 在 Release 模式下完全隐藏响应内容
    func maskResponse(_ response: String) -> String {
        #if DEBUG
        return response
        #else
        return "[Response hidden in production]"
        #endif
    }
}

// ============================================================================
// MARK: - 全局便捷函数
// ============================================================================

/// 安全日志 - 带级别参数的统一接口
///
/// - Parameters:
///   - message: 日志消息
///   - level: 日志级别（默认为 .debug）
///   - file: 调用文件（自动获取）
///   - function: 调用函数（自动获取）
///   - line: 调用行号（自动获取）
func secureLog(_ message: String, level: SecureLogger.LogLevel = .debug, file: String = #file, function: String = #function, line: Int = #line) {
    switch level {
    case .debug:
        SecureLogger.shared.debug(message, file: file, function: function, line: line)
    case .info:
        SecureLogger.shared.info(message, file: file, function: function, line: line)
    case .warning:
        SecureLogger.shared.warning(message, file: file, function: function, line: line)
    case .error:
        SecureLogger.shared.error(message, file: file, function: function, line: line)
    case .none:
        break
    }
}

/// 安全日志 - 信息级别
func secureLogInfo(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    SecureLogger.shared.info(message, file: file, function: function, line: line)
}

/// 安全日志 - 警告级别
func secureLogWarning(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    SecureLogger.shared.warning(message, file: file, function: function, line: line)
}

/// 安全日志 - 错误级别
func secureLogError(_ message: String, file: String = #file, function: String = #function, line: Int = #line) {
    SecureLogger.shared.error(message, file: file, function: function, line: line)
}

// ============================================================================
// MARK: - 调试日志函数（仅 DEBUG 模式）
// ============================================================================

/// 调试打印 - 仅在 DEBUG 模式下输出
///
/// 在 Release 模式下此函数不会产生任何输出
/// 用于替换代码中的 print() 语句
@inline(__always)
func debugPrint(_ items: Any..., separator: String = " ", terminator: String = "\n") {
    #if DEBUG
    let output = items.map { "\($0)" }.joined(separator: separator)
    Swift.print(output, terminator: terminator)
    #endif
}

/// 调试 NSLog - 仅在 DEBUG 模式下输出
///
/// 在 Release 模式下此函数不会产生任何输出
/// 用于替换代码中的 NSLog() 语句
@inline(__always)
func debugNSLog(_ format: String, _ args: CVarArg...) {
    #if DEBUG
    withVaList(args) { vaList in
        NSLogv(format, vaList)
    }
    #endif
}
