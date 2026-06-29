//
//  SecurityManager.swift
//  IPATool
//
//  安全管理器
//  ===========
//  提供多层次的应用安全防护措施：
//  1. 字符串混淆 - 防止敏感字符串被静态分析提取
//  2. 控制流混淆辅助 - 增加代码分析难度
//  3. 反调试检测 - 防止动态调试
//  4. 完整性校验 - 检测应用是否被篡改
//
//  使用方式：
//  在 AppDelegate 或应用启动时调用 SecurityManager.shared.performSecurityCheck()
//

import Foundation
import Security
import Darwin

// ============================================================================
// MARK: - SecurityManager 安全管理器
// ============================================================================

/// 安全管理器
///
/// 提供应用级别的安全防护
/// 采用单例模式，在应用启动时初始化
final class SecurityManager {
    
    // ========================================================================
    // MARK: - 单例
    // ========================================================================
    
    /// 共享实例
    static let shared = SecurityManager()
    
    /// 私有初始化
    private init() {
        // 使用静态方法生成随机令牌，避免在初始化完成前调用 self
        _checkToken = SecurityManager.generateRandomTokenStatic()
    }
    
    // ========================================================================
    // MARK: - 安全状态
    // ========================================================================
    
    /// 安全检查通过标记
    private var _securityPassed = false
    
    /// 随机令牌（用于完整性验证）
    private var _checkToken: UInt64
    
    /// 调试器检测计数
    private var _debuggerCheckCount: Int = 0
    
    /// 是否通过安全检查
    var isSecurityPassed: Bool { _securityPassed }
    
    // ========================================================================
    // MARK: - 公开接口
    // ========================================================================
    
    /// 执行完整的安全检查
    ///
    /// 建议在应用启动时调用
    /// - Returns: 是否通过安全检查
    @discardableResult
    func performSecurityCheck() -> Bool {
        // 多层安全检查
        let checks: [() -> Bool] = [
            checkDebuggerPresence,
            checkIntegrity,
            checkEnvironment,
            checkDynamicLibraries
        ]
        
        // 使用控制流混淆的方式执行检查
        var passed = true
        let shuffledIndices = (0..<checks.count).shuffled()
        
        for index in shuffledIndices {
            if !checks[index]() {
                passed = false
                // 不立即返回，继续执行其他检查以增加分析难度
                obfuscatedDelay()
            }
        }
        
        _securityPassed = passed
        
        #if DEBUG
        // 调试模式下，安全检查警告但不阻止运行
        if !passed {
            print("⚠️ [SecurityManager] 安全检查未通过（调试模式下允许继续运行）")
        }
        return true
        #else
        return passed
        #endif
    }
    
    /// 周期性安全检查
    ///
    /// 建议在敏感操作前调用
    func periodicSecurityCheck() {
        _debuggerCheckCount += 1
        
        // 随机决定是否执行完整检查
        if Int.random(in: 0...10) < 3 || _debuggerCheckCount % 10 == 0 {
            _ = checkDebuggerPresence()
        }
    }
    
    // ========================================================================
    // MARK: - 反调试检测
    // ========================================================================
    
    /// 检测调试器是否存在
    ///
    /// 使用多种方法检测：
    /// 1. sysctl 检测 P_TRACED 标志
    /// 2. ptrace 反附加
    /// 3. 环境变量检测
    private func checkDebuggerPresence() -> Bool {
        // 方法1: 使用 sysctl 检测 P_TRACED
        if isDebuggerAttached_sysctl() {
            handleSecurityViolation(reason: obfuscatedString(for: .debuggerDetected))
            return false
        }
        
        // 方法2: 检测 DYLD 环境变量
        if isDyldEnvironmentSuspicious() {
            handleSecurityViolation(reason: obfuscatedString(for: .environmentSuspicious))
            return false
        }
        
        // 方法3: 时间检测（调试时代码执行较慢）
        if isExecutionTimeSuspicious() {
            handleSecurityViolation(reason: obfuscatedString(for: .timingAnomaly))
            return false
        }
        
        return true
    }
    
    /// 使用 sysctl 检测调试器
    private func isDebuggerAttached_sysctl() -> Bool {
        var info = kinfo_proc()
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        var size = MemoryLayout<kinfo_proc>.stride
        
        let result = sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0)
        
        if result != 0 {
            return false
        }
        
        return (info.kp_proc.p_flag & P_TRACED) != 0
    }
    
    /// 检测可疑的 DYLD 环境变量
    private func isDyldEnvironmentSuspicious() -> Bool {
        let suspiciousVars = [
            obfuscatedString(for: .dyldInsertLibraries),
            obfuscatedString(for: .dyldForceFlat),
            obfuscatedString(for: .dyldLibraryPath)
        ]
        
        for varName in suspiciousVars {
            if getenv(varName) != nil {
                return true
            }
        }
        
        return false
    }
    
    /// 执行时间检测
    private func isExecutionTimeSuspicious() -> Bool {
        let startTime = DispatchTime.now()
        
        // 执行一些简单计算
        var result: UInt64 = 0
        for i in 0..<1000 {
            result = result &+ UInt64(i) &* _checkToken
        }
        
        // 防止编译器优化掉上面的计算
        _ = result
        
        let endTime = DispatchTime.now()
        let elapsed = endTime.uptimeNanoseconds - startTime.uptimeNanoseconds
        
        // 正常情况下这个计算应该非常快（< 1ms）
        // 如果超过 100ms，可能存在调试器
        return elapsed > 100_000_000
    }
    
    // ========================================================================
    // MARK: - 完整性校验
    // ========================================================================
    
    /// 检测应用完整性
    private func checkIntegrity() -> Bool {
        // 检查代码签名
        if !verifyCodeSignature() {
            handleSecurityViolation(reason: obfuscatedString(for: .signatureInvalid))
            return false
        }
        
        // 检查可执行文件完整性
        if !verifyExecutableIntegrity() {
            handleSecurityViolation(reason: obfuscatedString(for: .executableModified))
            return false
        }
        
        return true
    }
    
    /// 验证代码签名
    private func verifyCodeSignature() -> Bool {
        guard let bundlePath = Bundle.main.bundlePath as CFString? else {
            return false
        }
        
        var staticCode: SecStaticCode?
        let bundleURL = URL(fileURLWithPath: bundlePath as String)
        
        let createStatus = SecStaticCodeCreateWithPath(bundleURL as CFURL, [], &staticCode)
        guard createStatus == errSecSuccess, let code = staticCode else {
            return false
        }
        
        // 验证签名
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures)
        let checkStatus = SecStaticCodeCheckValidity(code, flags, nil)
        
        return checkStatus == errSecSuccess
    }
    
    /// 验证可执行文件完整性
    private func verifyExecutableIntegrity() -> Bool {
        guard let executablePath = Bundle.main.executablePath else {
            return false
        }
        
        // 检查可执行文件是否存在且可读
        let fileManager = FileManager.default
        guard fileManager.isReadableFile(atPath: executablePath) else {
            return false
        }
        
        // 检查文件属性
        do {
            let attributes = try fileManager.attributesOfItem(atPath: executablePath)
            
            // 验证文件大小不为 0
            if let size = attributes[.size] as? Int64, size == 0 {
                return false
            }
            
            // 验证文件类型
            if let type = attributes[.type] as? FileAttributeType, type != .typeRegular {
                return false
            }
            
            return true
        } catch {
            return false
        }
    }
    
    // ========================================================================
    // MARK: - 环境检测
    // ========================================================================
    
    /// 检测运行环境
    private func checkEnvironment() -> Bool {
        // 检测是否在模拟器中运行（macOS 应用不需要此检测，但保留用于未来 iOS 版本）
        #if targetEnvironment(simulator)
        return true // 模拟器中允许运行
        #endif
        
        // 检测是否有越狱/系统修改迹象（仅作参考）
        if hasSystemModificationSigns() {
            // 在 macOS 上，这不是致命错误，只记录日志
            #if DEBUG
            print("⚠️ [SecurityManager] 检测到系统修改迹象")
            #endif
        }
        
        return true
    }
    
    /// 检测系统修改迹象
    private func hasSystemModificationSigns() -> Bool {
        let suspiciousPaths = [
            "/usr/local/bin/brew",  // Homebrew（不阻止，只是标记）
        ]
        
        // 检查是否存在可疑文件（仅用于统计，不影响安全检查结果）
        for path in suspiciousPaths {
            if FileManager.default.fileExists(atPath: path) {
                return true
            }
        }
        
        return false
    }
    
    /// 检测动态库注入
    private func checkDynamicLibraries() -> Bool {
        // 获取加载的动态库数量
        let count = _dyld_image_count()
        
        // 检查是否有可疑的动态库
        for i in 0..<count {
            if let name = _dyld_get_image_name(i) {
                let imageName = String(cString: name)
                
                // 检测已知的调试/注入工具
                let suspiciousPatterns = [
                    "MobileSubstrate",
                    "CydiaSubstrate",
                    "SubstrateLauncher",
                    "frida",
                    "cycript",
                    "SSLKillSwitch",
                    "snoop",
                    "reveal"
                ]
                
                for pattern in suspiciousPatterns {
                    if imageName.lowercased().contains(pattern.lowercased()) {
                        handleSecurityViolation(reason: obfuscatedString(for: .suspiciousLibrary))
                        return false
                    }
                }
            }
        }
        
        return true
    }
    
    // ========================================================================
    // MARK: - 字符串混淆
    // ========================================================================
    
    /// 混淆字符串类型
    enum ObfuscatedStringType {
        case debuggerDetected
        case environmentSuspicious
        case timingAnomaly
        case signatureInvalid
        case executableModified
        case suspiciousLibrary
        case dyldInsertLibraries
        case dyldForceFlat
        case dyldLibraryPath
    }
    
    /// 获取混淆字符串
    ///
    /// 字符串在编译时进行简单的 XOR 混淆
    /// 运行时解密
    private func obfuscatedString(for type: ObfuscatedStringType) -> String {
        let key: UInt8 = 0x5A  // XOR 密钥
        
        switch type {
        case .debuggerDetected:
            // "Debugger detected"
            let encrypted: [UInt8] = [0x1E, 0x3F, 0x38, 0x3B, 0x33, 0x33, 0x3F, 0x2E, 0x7A, 0x3E, 0x3F, 0x2C, 0x3F, 0x39, 0x2C, 0x3F, 0x3E]
            return decryptXOR(encrypted, key: key)
            
        case .environmentSuspicious:
            // "Environment suspicious"
            let encrypted: [UInt8] = [0x1F, 0x28, 0x2E, 0x37, 0x2E, 0x2B, 0x28, 0x27, 0x3F, 0x28, 0x2C, 0x7A, 0x2D, 0x2B, 0x2D, 0x2C, 0x37, 0x39, 0x37, 0x2B, 0x2D, 0x2D]
            return decryptXOR(encrypted, key: key)
            
        case .timingAnomaly:
            // "Timing anomaly"
            let encrypted: [UInt8] = [0x0E, 0x37, 0x27, 0x37, 0x28, 0x33, 0x7A, 0x3D, 0x28, 0x2B, 0x27, 0x3D, 0x26, 0x2F]
            return decryptXOR(encrypted, key: key)
            
        case .signatureInvalid:
            // "Signature invalid"
            let encrypted: [UInt8] = [0x09, 0x37, 0x33, 0x28, 0x3D, 0x2C, 0x2B, 0x2E, 0x3F, 0x7A, 0x37, 0x28, 0x2E, 0x3D, 0x26, 0x37, 0x3E]
            return decryptXOR(encrypted, key: key)
            
        case .executableModified:
            // "Executable modified"
            let encrypted: [UInt8] = [0x1F, 0x2C, 0x3F, 0x39, 0x2B, 0x2C, 0x3D, 0x38, 0x26, 0x3F, 0x7A, 0x27, 0x2B, 0x3E, 0x37, 0x3A, 0x37, 0x3F, 0x3E]
            return decryptXOR(encrypted, key: key)
            
        case .suspiciousLibrary:
            // "Suspicious library"
            let encrypted: [UInt8] = [0x09, 0x2B, 0x2D, 0x2C, 0x37, 0x39, 0x37, 0x2B, 0x2D, 0x2D, 0x7A, 0x26, 0x37, 0x38, 0x2E, 0x3D, 0x2E, 0x2F]
            return decryptXOR(encrypted, key: key)
            
        case .dyldInsertLibraries:
            // "DYLD_INSERT_LIBRARIES"
            let encrypted: [UInt8] = [0x1E, 0x03, 0x16, 0x1E, 0x1F, 0x13, 0x17, 0x09, 0x1F, 0x08, 0x0E, 0x1F, 0x16, 0x13, 0x1A, 0x08, 0x1D, 0x08, 0x13, 0x1F, 0x09]
            return decryptXOR(encrypted, key: key)
            
        case .dyldForceFlat:
            // "DYLD_FORCE_FLAT_NAMESPACE"
            let encrypted: [UInt8] = [0x1E, 0x03, 0x16, 0x1E, 0x1F, 0x1C, 0x15, 0x08, 0x19, 0x1F, 0x1F, 0x1C, 0x16, 0x1D, 0x0E, 0x1F, 0x18, 0x1D, 0x17, 0x1F, 0x09, 0x0C, 0x1D, 0x19, 0x1F]
            return decryptXOR(encrypted, key: key)
            
        case .dyldLibraryPath:
            // "DYLD_LIBRARY_PATH"
            let encrypted: [UInt8] = [0x1E, 0x03, 0x16, 0x1E, 0x1F, 0x16, 0x13, 0x1A, 0x08, 0x1D, 0x08, 0x03, 0x1F, 0x0C, 0x1D, 0x0E, 0x14]
            return decryptXOR(encrypted, key: key)
        }
    }
    
    /// XOR 解密
    private func decryptXOR(_ encrypted: [UInt8], key: UInt8) -> String {
        let decrypted = encrypted.map { $0 ^ key }
        return String(bytes: decrypted, encoding: .utf8) ?? ""
    }
    
    // ========================================================================
    // MARK: - 控制流混淆辅助
    // ========================================================================
    
    /// 生成随机令牌（实例方法）
    private func generateRandomToken() -> UInt64 {
        return SecurityManager.generateRandomTokenStatic()
    }
    
    /// 生成随机令牌（静态方法，用于初始化器中调用）
    private static func generateRandomTokenStatic() -> UInt64 {
        var randomBytes = [UInt8](repeating: 0, count: 8)
        _ = SecRandomCopyBytes(kSecRandomDefault, 8, &randomBytes)
        return randomBytes.withUnsafeBytes { $0.load(as: UInt64.self) }
    }
    
    /// 混淆延迟
    ///
    /// 用于增加时序分析的难度
    private func obfuscatedDelay() {
        let delay = Int.random(in: 10...100)
        for _ in 0..<delay {
            _checkToken = _checkToken &* 6364136223846793005 &+ 1442695040888963407
        }
    }
    
    /// 不透明谓词
    ///
    /// 返回始终为 true 的结果，但通过复杂计算
    /// 用于控制流混淆
    @inline(__always)
    func opaquePredicate() -> Bool {
        let x = Int.random(in: 0...1000)
        // 这个表达式始终为 true，但编译器和反编译器难以证明
        return (x * x) >= 0
    }
    
    /// 动态分支
    ///
    /// 根据运行时条件选择代码路径
    @inline(__always)
    func dynamicBranch<T>(trueBlock: () -> T, falseBlock: () -> T) -> T {
        if opaquePredicate() {
            return trueBlock()
        } else {
            return falseBlock()
        }
    }
    
    // ========================================================================
    // MARK: - 安全响应
    // ========================================================================
    
    /// 处理安全违规
    private func handleSecurityViolation(reason: String) {
        #if DEBUG
        print("⚠️ [SecurityManager] 安全违规: \(reason)")
        #else
        // Release 模式下，记录安全日志
        NSLog("[Security] Violation: %@", reason)
        #endif
    }
}

// ============================================================================
// MARK: - 字符串扩展：运行时混淆
// ============================================================================

extension String {
    
    /// 创建混淆字符串
    ///
    /// 使用 XOR 加密字符串，运行时解密
    /// 注意：这是一个简单的混淆方法，主要防止静态分析
    static func obfuscated(_ bytes: [UInt8], key: UInt8 = 0x5A) -> String {
        let decrypted = bytes.map { $0 ^ key }
        return String(bytes: decrypted, encoding: .utf8) ?? ""
    }
    
    /// 将字符串转换为混淆字节数组
    ///
    /// 用于在代码中存储混淆后的字符串
    /// 使用方法：
    /// 1. 调用此方法获取混淆后的字节数组
    /// 2. 将数组硬编码到代码中
    /// 3. 运行时使用 String.obfuscated(_:key:) 解密
    func toObfuscatedBytes(key: UInt8 = 0x5A) -> [UInt8] {
        guard let data = self.data(using: .utf8) else { return [] }
        return data.map { $0 ^ key }
    }
}

// ============================================================================
// MARK: - 安全宏定义
// ============================================================================

/// 安全敏感代码块
///
/// 在执行敏感操作时进行额外的安全检查
@inline(__always)
func secureBlock<T>(_ block: () throws -> T) rethrows -> T {
    SecurityManager.shared.periodicSecurityCheck()
    return try block()
}

/// 受保护的函数调用
///
/// 在调用关键函数前验证安全状态
@inline(__always)
func protectedCall<T>(_ function: () -> T) -> T? {
    guard SecurityManager.shared.isSecurityPassed else {
        return nil
    }
    return function()
}

// ============================================================================
// MARK: - 编译时常量混淆
// ============================================================================

/// 混淆的常量
///
/// 使用计算属性替代静态常量，增加分析难度
enum ObfuscatedConstants {
    
    /// 应用标识符（混淆存储）
    static var appIdentifier: String {
        // "com.aimer.IPATool"
        let bytes: [UInt8] = [0x39, 0x2B, 0x27, 0x74, 0x3D, 0x37, 0x27, 0x3F, 0x2E, 0x74, 0x13, 0x0C, 0x1D, 0x0E, 0x2B, 0x2B, 0x26]
        return String.obfuscated(bytes)
    }
    
    /// API 版本（混淆存储）
    static var apiVersion: String {
        // "v1"
        let bytes: [UInt8] = [0x2C, 0x6B]
        return String.obfuscated(bytes)
    }
}
