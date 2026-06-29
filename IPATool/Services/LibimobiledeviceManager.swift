//
//  LibimobiledeviceManager.swift
//  IPATool
//
//  管理内置的 libimobiledevice 工具
//

import Foundation
import AppKit

/// libimobiledevice 工具管理器
///
/// 负责管理应用内置的 libimobiledevice 工具
/// 工具在首次使用时会从应用资源中提取到临时目录
class LibimobiledeviceManager {
    
    // ============================================================================
    // MARK: - 单例
    // ============================================================================
    
    static let shared = LibimobiledeviceManager()
    
    // ============================================================================
    // MARK: - 属性
    // ============================================================================
    
    /// 工具目录（解压后的临时目录）
    private var toolsDirectory: URL?
    
    /// 是否已初始化
    private var isInitialized = false
    
    /// 支持的工具列表
    enum Tool: String, CaseIterable {
        case ideviceinfo
        case idevicescreenshot
        case idevicesyslog
        case idevicecrashreport
        case ideviceinstaller
        case idevicediagnostics
        case ideviceenterrecovery
        case idevicebackup2
    }
    
    // ============================================================================
    // MARK: - 初始化
    // ============================================================================
    
    private init() {
        setupToolsDirectory()
    }
    
    /// 设置工具目录
    private func setupToolsDirectory() {
        // 使用应用支持目录存放工具
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let toolsDir = appSupport.appendingPathComponent("IPATool/Tools")
        
        do {
            try FileManager.default.createDirectory(at: toolsDir, withIntermediateDirectories: true)
            toolsDirectory = toolsDir
            
            // 检查是否需要提取工具
            extractToolsIfNeeded()
        } catch {
            print("创建工具目录失败: \(error)")
        }
    }
    
    /// 如果需要则提取工具
    private func extractToolsIfNeeded() {
        guard let toolsDir = toolsDirectory else { return }
        
        // 检查版本标记文件
        let versionFile = toolsDir.appendingPathComponent(".version")
        let currentVersion = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1.0"
        
        // 检查是否已提取且版本匹配
        if let existingVersion = try? String(contentsOf: versionFile, encoding: .utf8),
           existingVersion == currentVersion,
           FileManager.default.fileExists(atPath: toolsDir.appendingPathComponent("ideviceinfo").path) {
            isInitialized = true
            return
        }
        
        // 从 Bundle 中复制工具
        guard let bundleToolsPath = Bundle.main.resourcePath.map({ URL(fileURLWithPath: $0).appendingPathComponent("Tools") }) else {
            print("未找到 Bundle 中的 Tools 目录")
            return
        }
        
        if !FileManager.default.fileExists(atPath: bundleToolsPath.path) {
            print("Bundle 中不存在 Tools 目录: \(bundleToolsPath.path)")
            return
        }
        
        do {
            // 删除旧工具
            let contents = try FileManager.default.contentsOfDirectory(at: toolsDir, includingPropertiesForKeys: nil)
            for item in contents {
                try FileManager.default.removeItem(at: item)
            }
            
            // 复制新工具
            let toolContents = try FileManager.default.contentsOfDirectory(at: bundleToolsPath, includingPropertiesForKeys: nil)
            for item in toolContents {
                let destPath = toolsDir.appendingPathComponent(item.lastPathComponent)
                try FileManager.default.copyItem(at: item, to: destPath)
            }
            
            // 设置可执行权限
            for tool in Tool.allCases {
                let toolPath = toolsDir.appendingPathComponent(tool.rawValue)
                try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: toolPath.path)
            }
            
            // 写入版本文件
            try currentVersion.write(to: versionFile, atomically: true, encoding: .utf8)
            
            isInitialized = true
            print("工具提取成功")
        } catch {
            print("提取工具失败: \(error)")
        }
    }
    
    // ============================================================================
    // MARK: - 公共方法
    // ============================================================================
    
    /// 获取工具路径
    func getToolPath(_ tool: Tool) -> String? {
        // 优先使用内置工具
        if let toolsDir = toolsDirectory {
            let path = toolsDir.appendingPathComponent(tool.rawValue).path
            if FileManager.default.fileExists(atPath: path) {
                return path
            }
        }
        
        // 回退到系统安装的工具
        let possiblePaths = [
            "/opt/homebrew/bin/\(tool.rawValue)",
            "/usr/local/bin/\(tool.rawValue)"
        ]
        
        for path in possiblePaths {
            if FileManager.default.fileExists(atPath: path) {
                return path
            }
        }
        
        return nil
    }
    
    /// 检查工具是否可用
    func isToolAvailable(_ tool: Tool) -> Bool {
        return getToolPath(tool) != nil
    }
    
    /// 检查所有工具是否可用
    var allToolsAvailable: Bool {
        return Tool.allCases.allContaining { isToolAvailable($0) }
    }
    
    /// 执行工具命令
    func execute(_ tool: Tool, arguments: [String], environment: [String: String]? = nil) async throws -> (output: String, exitCode: Int32) {
        guard let toolPath = getToolPath(tool) else {
            throw LibimobiledeviceError.toolNotFound(tool.rawValue)
        }
        
        // 在闭包外捕获所需的值，避免 Sendable 警告
        let toolsDir = self.toolsDirectory
        
        // 用于收集输出的线程安全类（使用 NSLock 避免 DispatchSemaphore 的 QoS 问题）
        final class OutputCollector: @unchecked Sendable {
            private var data = Data()
            private let lock = NSLock()
            
            func append(_ newData: Data) {
                lock.lock()
                defer { lock.unlock() }
                data.append(newData)
            }
            
            func getData() -> Data {
                lock.lock()
                defer { lock.unlock() }
                return data
            }
        }
        
        let outputCollector = OutputCollector()
        let errorCollector = OutputCollector()
        
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                let outputPipe = Pipe()
                let errorPipe = Pipe()
                
                process.executableURL = URL(fileURLWithPath: toolPath)
                process.arguments = arguments
                process.standardOutput = outputPipe
                process.standardError = errorPipe
                
                // 使用 readabilityHandler 异步收集输出（避免 readDataToEndOfFile 阻塞）
                outputPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if !data.isEmpty {
                        outputCollector.append(data)
                    }
                }
                
                errorPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if !data.isEmpty {
                        errorCollector.append(data)
                    }
                }
                
                // 设置环境变量，添加库路径
                var env = ProcessInfo.processInfo.environment
                if let toolsDir = toolsDir {
                    let libPath = toolsDir.appendingPathComponent("lib").path
                    env["DYLD_LIBRARY_PATH"] = libPath
                }
                if let extraEnv = environment {
                    env.merge(extraEnv) { _, new in new }
                }
                process.environment = env
                
                // 设置进程终止回调
                process.terminationHandler = { proc in
                    // 等待一小段时间让 readabilityHandler 收集完剩余数据
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
                        // 停止读取
                        outputPipe.fileHandleForReading.readabilityHandler = nil
                        errorPipe.fileHandleForReading.readabilityHandler = nil
                        
                        let outputData = outputCollector.getData()
                        let errorData = errorCollector.getData()
                        
                        var output = String(data: outputData, encoding: .utf8) ?? ""
                        if let errorOutput = String(data: errorData, encoding: .utf8), !errorOutput.isEmpty {
                            output += "\n" + errorOutput
                        }
                        
                        continuation.resume(returning: (output.trimmingCharacters(in: .whitespacesAndNewlines), proc.terminationStatus))
                    }
                }
                
                do {
                    try process.run()
                    // 不再使用 waitUntilExit，而是依赖 terminationHandler
                } catch {
                    outputPipe.fileHandleForReading.readabilityHandler = nil
                    errorPipe.fileHandleForReading.readabilityHandler = nil
                    continuation.resume(throwing: error)
                }
            }
        }
    }
    
    /// 转义 AppleScript 字符串中的特殊字符
    private func escapeForAppleScript(_ string: String) -> String {
        // 在 AppleScript 中，反斜杠和引号需要转义
        return string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
    
    /// 在终端中运行工具（用于需要交互的命令）
    func executeInTerminal(_ tool: Tool, arguments: [String], deviceUDID: String? = nil) throws {
        guard let toolPath = getToolPath(tool) else {
            throw LibimobiledeviceError.toolNotFound(tool.rawValue)
        }
        
        var args = arguments
        if let udid = deviceUDID {
            args.insert(contentsOf: ["-u", udid], at: 0)
        }
        
        // 构建 shell 命令，对包含空格的路径用单引号包裹
        let quotedToolPath = toolPath.contains(" ") ? "'\(toolPath)'" : toolPath
        let quotedArgs = args.map { arg -> String in
            if arg.contains(" ") || arg.contains("\"") {
                return "'\(arg.replacingOccurrences(of: "'", with: "'\\''"))'"
            }
            return arg
        }
        let command = ([quotedToolPath] + quotedArgs).joined(separator: " ")
        
        // 设置环境变量
        var envSetup = ""
        if let toolsDir = toolsDirectory {
            let libPath = toolsDir.appendingPathComponent("lib").path
            let quotedLibPath = libPath.contains(" ") ? "'\(libPath)'" : libPath
            envSetup = "export DYLD_LIBRARY_PATH=\(quotedLibPath); "
        }
        
        // 构建完整的 shell 命令
        let fullCommand = envSetup + command
        
        // 转义 AppleScript 中的特殊字符
        let escapedCommand = escapeForAppleScript(fullCommand)
        
        let script = """
        tell application "Terminal"
            activate
            do script "\(escapedCommand)"
        end tell
        """
        
        let appleScript = NSAppleScript(source: script)
        var error: NSDictionary?
        appleScript?.executeAndReturnError(&error)
        
        if let error = error {
            throw LibimobiledeviceError.scriptError(error.description)
        }
    }
    
    // ============================================================================
    // MARK: - 便捷方法
    // ============================================================================
    
    /// 获取设备信息
    func getDeviceInfo(udid: String) async throws -> String {
        let result = try await execute(.ideviceinfo, arguments: ["-u", udid])
        if result.exitCode != 0 {
            throw LibimobiledeviceError.executionFailed(result.output)
        }
        return result.output
    }
    
    /// 获取已连接的设备列表
    /// 返回当前连接的设备数组
    func listConnectedDevices() async throws -> [ConnectedDevice] {
        // ideviceinfo 不带参数会获取第一个连接的设备的信息
        let result = try await execute(.ideviceinfo, arguments: [])
        
        // 如果没有设备连接，ideviceinfo 返回非0状态码
        if result.exitCode != 0 {
            return []
        }
        
        // 直接从输出中解析设备信息
        let device = parseSimpleDeviceInfo(udid: "", output: result.output)
        
        // 如果解析成功且有 UDID
        if !device.udid.isEmpty {
            return [device]
        }
        
        return []
    }
    
    /// 获取单个设备的详细信息
    func getDeviceDetails(udid: String) async throws -> ConnectedDevice {
        let result = try await execute(.ideviceinfo, arguments: ["-u", udid])
        
        if result.exitCode != 0 {
            throw LibimobiledeviceError.executionFailed(result.output)
        }
        
        // 直接解析 key: value 格式
        return parseSimpleDeviceInfo(udid: udid, output: result.output)
    }
    
    /// 简单解析设备信息（非 plist 格式）
    private func parseSimpleDeviceInfo(udid inputUdid: String, output: String) -> ConnectedDevice {
        var udid = inputUdid
        var name = "未知设备"
        var model: String? = nil
        var productType: String? = nil
        
        for line in output.components(separatedBy: .newlines) {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let value = parts[1].trimmingCharacters(in: .whitespaces)
            
            switch key {
            case "UniqueDeviceID":
                // 如果传入的 UDID 为空，则从输出中提取
                if udid.isEmpty {
                    udid = value
                }
            case "DeviceName":
                name = value
            case "ModelNumber":
                model = value
            case "ProductType":
                productType = value
            default:
                break
            }
        }
        
        return ConnectedDevice(udid: udid, name: name, model: model, productType: productType)
    }
    
    /// 截图
    func takeScreenshot(udid: String, outputPath: URL) async throws {
        let result = try await execute(.idevicescreenshot, arguments: ["-u", udid, outputPath.path])
        if result.exitCode != 0 {
            throw LibimobiledeviceError.executionFailed(result.output)
        }
    }
    
    /// 获取崩溃日志
    func getCrashLogs(udid: String, outputDirectory: URL) async throws {
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let result = try await execute(.idevicecrashreport, arguments: ["-u", udid, outputDirectory.path])
        if result.exitCode != 0 {
            throw LibimobiledeviceError.executionFailed(result.output)
        }
    }
    
    /// 重启设备
    func restartDevice(udid: String) async throws {
        let result = try await execute(.idevicediagnostics, arguments: ["restart", "-u", udid])
        if result.exitCode != 0 {
            throw LibimobiledeviceError.executionFailed(result.output)
        }
    }
    
    /// 进入恢复模式
    func enterRecoveryMode(udid: String) async throws {
        let result = try await execute(.ideviceenterrecovery, arguments: [udid])
        if result.exitCode != 0 {
            throw LibimobiledeviceError.executionFailed(result.output)
        }
    }
    
    /// 备份设备
    func backupDevice(udid: String, outputDirectory: URL, onProgress: @escaping (String) -> Void) async throws -> Process {
        guard let toolPath = getToolPath(.idevicebackup2) else {
            throw LibimobiledeviceError.toolNotFound(Tool.idevicebackup2.rawValue)
        }
        
        // 确保目录存在
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        
        let process = Process()
        let outputPipe = Pipe()
        
        process.executableURL = URL(fileURLWithPath: toolPath)
        process.arguments = ["backup", "--full", "-u", udid, outputDirectory.path]
        process.standardOutput = outputPipe
        process.standardError = outputPipe
        
        // 设置环境变量
        var env = ProcessInfo.processInfo.environment
        if let toolsDir = toolsDirectory {
            let libPath = toolsDir.appendingPathComponent("lib").path
            env["DYLD_LIBRARY_PATH"] = libPath
        }
        process.environment = env
        
        // 异步读取输出
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty, let output = String(data: data, encoding: .utf8) {
                DispatchQueue.main.async {
                    onProgress(output)
                }
            }
        }
        
        try process.run()
        
        return process
    }
    
    /// 恢复设备
    func restoreDevice(udid: String, backupDirectory: URL, onProgress: @escaping (String) -> Void) async throws -> Process {
        guard let toolPath = getToolPath(.idevicebackup2) else {
            throw LibimobiledeviceError.toolNotFound(Tool.idevicebackup2.rawValue)
        }
        
        let process = Process()
        let outputPipe = Pipe()
        
        process.executableURL = URL(fileURLWithPath: toolPath)
        process.arguments = ["restore", "-u", udid, backupDirectory.path]
        process.standardOutput = outputPipe
        process.standardError = outputPipe
        
        // 设置环境变量
        var env = ProcessInfo.processInfo.environment
        if let toolsDir = toolsDirectory {
            let libPath = toolsDir.appendingPathComponent("lib").path
            env["DYLD_LIBRARY_PATH"] = libPath
        }
        process.environment = env
        
        // 异步读取输出
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty, let output = String(data: data, encoding: .utf8) {
                DispatchQueue.main.async {
                    onProgress(output)
                }
            }
        }
        
        try process.run()
        
        return process
    }
    
    /// 打开系统日志（在终端）
    func openSyslog(udid: String) throws {
        try executeInTerminal(.idevicesyslog, arguments: [], deviceUDID: udid)
    }
    
    /// 获取已安装应用列表（在终端）
    func openAppList(udid: String) throws {
        try executeInTerminal(.ideviceinstaller, arguments: ["-l"], deviceUDID: udid)
    }
    
    /// 获取已安装应用列表数据
    func getInstalledApps(udid: String) async throws -> [InstalledApp] {
        let result = try await execute(.ideviceinstaller, arguments: ["-u", udid, "-l", "-o", "list_user"])
        if result.exitCode != 0 {
            throw LibimobiledeviceError.executionFailed(result.output)
        }
        
        var apps: [InstalledApp] = []
        let lines = result.output.components(separatedBy: "\n")
        
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            // 格式: CFBundleIdentifier, CFBundleVersion, CFBundleDisplayName
            // 例如: com.example.app, "1.0", "Example App"
            if !trimmed.isEmpty && !trimmed.hasPrefix("CFBundle") && !trimmed.hasPrefix("Total:") {
                let components = trimmed.components(separatedBy: ", ")
                if components.count >= 3 {
                    let bundleId = components[0].trimmingCharacters(in: .whitespaces).trimmingQuotes()
                    let version = components[1].trimmingCharacters(in: .whitespaces).trimmingQuotes()
                    let displayName = components[2...].joined(separator: ", ").trimmingCharacters(in: .whitespaces).trimmingQuotes()
                    apps.append(InstalledApp(bundleId: bundleId, version: version, displayName: displayName))
                } else if components.count == 2 {
                    let bundleId = components[0].trimmingCharacters(in: .whitespaces).trimmingQuotes()
                    let version = components[1].trimmingCharacters(in: .whitespaces).trimmingQuotes()
                    apps.append(InstalledApp(bundleId: bundleId, version: version, displayName: bundleId))
                } else if components.count == 1 && !trimmed.isEmpty {
                    let bundleId = trimmed.trimmingQuotes()
                    apps.append(InstalledApp(bundleId: bundleId, version: "N/A", displayName: bundleId))
                }
            }
        }
        
        return apps.sorted { $0.displayName.lowercased() < $1.displayName.lowercased() }
    }
    
    /// 获取系统日志流
    func startSyslog(udid: String, onOutput: @escaping (String) -> Void) async throws -> Process {
        guard let toolPath = getToolPath(.idevicesyslog) else {
            throw LibimobiledeviceError.toolNotFound(Tool.idevicesyslog.rawValue)
        }
        
        let process = Process()
        let outputPipe = Pipe()
        
        process.executableURL = URL(fileURLWithPath: toolPath)
        process.arguments = ["-u", udid]
        process.standardOutput = outputPipe
        process.standardError = outputPipe
        
        // 设置环境变量
        var env = ProcessInfo.processInfo.environment
        if let toolsDir = toolsDirectory {
            let libPath = toolsDir.appendingPathComponent("lib").path
            env["DYLD_LIBRARY_PATH"] = libPath
        }
        process.environment = env
        
        // 异步读取输出
        outputPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if !data.isEmpty, let output = String(data: data, encoding: .utf8) {
                DispatchQueue.main.async {
                    onOutput(output)
                }
            }
        }
        
        try process.run()
        
        return process
    }
    
    /// 卸载应用
    func uninstallApp(udid: String, bundleId: String) async throws {
        let result = try await execute(.ideviceinstaller, arguments: ["-u", udid, "-U", bundleId])
        if result.exitCode != 0 {
            throw LibimobiledeviceError.executionFailed(result.output)
        }
    }
    
    /// 获取带图标的已安装应用列表（通过 pymobiledevice3）
    func getInstalledAppsWithIcons(udid: String) async throws -> [DeviceInstalledApp] {
        // 获取 Python 脚本路径
        guard let scriptPath = getAFCHelperScriptPath() else {
            throw LibimobiledeviceError.toolNotFound("afc_helper.py")
        }
        
        let result = try await executePythonScript(scriptPath: scriptPath, command: "apps", args: [udid])
        
        guard let data = result.data(using: .utf8) else {
            throw LibimobiledeviceError.executionFailed("无效的响应数据")
        }
        
        // 解析 JSON 响应
        struct Response: Decodable {
            let success: Bool
            let error: String?
            let data: [DeviceInstalledApp]?
        }
        
        let response = try JSONDecoder().decode(Response.self, from: data)
        
        if !response.success {
            throw LibimobiledeviceError.executionFailed(response.error ?? "获取应用列表失败")
        }
        
        return response.data ?? []
    }
    
    /// 获取 afc_helper.py 脚本路径
    private func getAFCHelperScriptPath() -> URL? {
        print("[getAFCHelperScriptPath] 开始查找脚本...")
        print("[getAFCHelperScriptPath] toolsDirectory: \(toolsDirectory?.path ?? "nil")")
        
        // 1. 从已提取的工具目录中获取脚本（Application Support）
        if let toolsDir = toolsDirectory {
            let scriptURL = toolsDir.appendingPathComponent("afc_helper.py")
            print("[getAFCHelperScriptPath] 检查 Application Support: \(scriptURL.path)")
            print("[getAFCHelperScriptPath] 文件存在: \(FileManager.default.fileExists(atPath: scriptURL.path))")
            if FileManager.default.fileExists(atPath: scriptURL.path) {
                print("[getAFCHelperScriptPath] ✓ 使用 Application Support 中的脚本")
                return scriptURL
            }
        }
        
        // 2. 从 Bundle 中获取脚本
        if let bundlePath = Bundle.main.resourcePath {
            let scriptURL = URL(fileURLWithPath: bundlePath)
                .appendingPathComponent("Tools")
                .appendingPathComponent("afc_helper.py")
            
            print("[getAFCHelperScriptPath] 检查 Bundle: \(scriptURL.path)")
            print("[getAFCHelperScriptPath] 文件存在: \(FileManager.default.fileExists(atPath: scriptURL.path))")
            if FileManager.default.fileExists(atPath: scriptURL.path) {
                print("[getAFCHelperScriptPath] ✓ 使用 Bundle 中的脚本")
                return scriptURL
            }
        }
        
        // 3. 回退：使用开发目录中的脚本（用于开发调试）
        let projectScript = URL(fileURLWithPath: #file)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tools")
            .appendingPathComponent("afc_helper.py")
        
        print("[getAFCHelperScriptPath] 检查开发目录: \(projectScript.path)")
        print("[getAFCHelperScriptPath] 文件存在: \(FileManager.default.fileExists(atPath: projectScript.path))")
        if FileManager.default.fileExists(atPath: projectScript.path) {
            print("[getAFCHelperScriptPath] ✓ 使用开发目录中的脚本")
            return projectScript
        }
        
        print("[getAFCHelperScriptPath] ✗ 未找到 afc_helper.py 脚本")
        return nil
    }
    
    /// 执行 Python 脚本（带超时）
    private func executePythonScript(scriptPath: URL, command: String, args: [String], timeout: TimeInterval = 120) async throws -> String {
        NSLog("[executePythonScript] 开始执行: %@ %@ %@", scriptPath.lastPathComponent, command, args.joined(separator: " "))
        print("[executePythonScript] 开始执行: \(scriptPath.lastPathComponent) \(command) \(args.joined(separator: " "))")
        
        // 使用 class + NSLock 来同步管理状态（NSLock 比 DispatchSemaphore 更适合避免 QoS 优先级反转）
        final class ResumeState: @unchecked Sendable {
            private var hasResumed = false
            private let lock = NSLock()
            
            func tryResume() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if hasResumed {
                    return false
                }
                hasResumed = true
                return true
            }
            
            func isResumed() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                return hasResumed
            }
        }
        
        // 用于收集输出的线程安全类（使用 NSLock 避免 QoS 问题）
        final class OutputCollector: @unchecked Sendable {
            private var data = Data()
            private let lock = NSLock()
            
            func append(_ newData: Data) {
                lock.lock()
                defer { lock.unlock() }
                data.append(newData)
            }
            
            func getData() -> Data {
                lock.lock()
                defer { lock.unlock() }
                return data
            }
        }
        
        let state = ResumeState()
        let outputCollector = OutputCollector()
        let stderrCollector = OutputCollector()
        
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                NSLog("[executePythonScript] 进入后台线程")
                print("[executePythonScript] 进入后台线程")
                
                let process = Process()
                let outputPipe = Pipe()
                let errorPipe = Pipe()
                
                // 尝试找到可用的 python3
                let possiblePythonPaths = [
                    "/opt/homebrew/bin/python3",
                    "/usr/local/bin/python3",
                    "/usr/bin/python3"
                ]
                var python3Path = "/usr/bin/python3"
                for path in possiblePythonPaths {
                    if FileManager.default.fileExists(atPath: path) {
                        python3Path = path
                        break
                    }
                }
                
                NSLog("[executePythonScript] 使用 Python: %@", python3Path)
                NSLog("[executePythonScript] 脚本路径: %@", scriptPath.path)
                print("[executePythonScript] 使用 Python: \(python3Path)")
                print("[executePythonScript] 脚本路径: \(scriptPath.path)")
                
                process.executableURL = URL(fileURLWithPath: python3Path)
                process.arguments = [scriptPath.path, command] + args
                process.standardOutput = outputPipe
                process.standardError = errorPipe
                
                // 使用 readabilityHandler 来异步收集输出（避免 readDataToEndOfFile 阻塞）
                outputPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if !data.isEmpty {
                        outputCollector.append(data)
                    }
                }
                
                // 设置 stderr 实时读取（用于显示调试信息）
                errorPipe.fileHandleForReading.readabilityHandler = { handle in
                    let data = handle.availableData
                    if !data.isEmpty {
                        stderrCollector.append(data)
                        if let output = String(data: data, encoding: .utf8) {
                            NSLog("[Python stderr] %@", output.trimmingCharacters(in: .whitespacesAndNewlines))
                            print("[Python stderr] \(output.trimmingCharacters(in: .whitespacesAndNewlines))")
                        }
                    }
                }
                
                // 设置环境变量
                var env = ProcessInfo.processInfo.environment
                
                // 获取用户主目录
                let homeDir = FileManager.default.homeDirectoryForCurrentUser
                
                // 添加多个可能的 Python 包路径
                var pythonPaths: [String] = []
                
                // 添加用户 site-packages (多个 Python 版本)
                for version in ["3.9", "3.10", "3.11", "3.12", "3.13"] {
                    let userSitePackages = homeDir
                        .appendingPathComponent("Library/Python/\(version)/lib/python/site-packages").path
                    if FileManager.default.fileExists(atPath: userSitePackages) {
                        pythonPaths.append(userSitePackages)
                    }
                }
                
                // 添加 Homebrew site-packages
                let homebrewPaths = [
                    "/opt/homebrew/lib/python3.11/site-packages",
                    "/opt/homebrew/lib/python3.12/site-packages",
                    "/opt/homebrew/lib/python3.13/site-packages",
                    "/usr/local/lib/python3.11/site-packages",
                    "/usr/local/lib/python3.12/site-packages"
                ]
                for path in homebrewPaths {
                    if FileManager.default.fileExists(atPath: path) {
                        pythonPaths.append(path)
                    }
                }
                
                if !pythonPaths.isEmpty {
                    let pythonPath = pythonPaths.joined(separator: ":")
                    if let existingPath = env["PYTHONPATH"] {
                        env["PYTHONPATH"] = "\(pythonPath):\(existingPath)"
                    } else {
                        env["PYTHONPATH"] = pythonPath
                    }
                    NSLog("[executePythonScript] PYTHONPATH: %@", pythonPath)
                }
                
                process.environment = env
                
                // 设置超时定时器
                let timeoutTimer = DispatchSource.makeTimerSource(queue: DispatchQueue.global())
                timeoutTimer.schedule(deadline: .now() + timeout)
                timeoutTimer.setEventHandler {
                    if state.tryResume() {
                        if process.isRunning {
                            NSLog("[executePythonScript] 超时，终止进程")
                            print("[executePythonScript] 超时，终止进程")
                            process.terminate()
                        }
                        // 清理 handlers
                        outputPipe.fileHandleForReading.readabilityHandler = nil
                        errorPipe.fileHandleForReading.readabilityHandler = nil
                        continuation.resume(throwing: LibimobiledeviceError.executionFailed("Python 脚本执行超时（\(Int(timeout))秒）"))
                    }
                }
                timeoutTimer.resume()
                
                // 设置进程终止回调
                process.terminationHandler = { proc in
                    timeoutTimer.cancel()
                    
                    // 等待一小段时间让 readabilityHandler 收集完剩余数据
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) {
                        // 停止读取
                        outputPipe.fileHandleForReading.readabilityHandler = nil
                        errorPipe.fileHandleForReading.readabilityHandler = nil
                        
                        // 同步检查是否已经恢复（超时）
                        if state.isResumed() {
                            NSLog("[executePythonScript] 进程退出但已被超时处理")
                            print("[executePythonScript] 进程退出但已被超时处理")
                            return
                        }
                        
                        NSLog("[executePythonScript] 进程已退出，退出码: %d", proc.terminationStatus)
                        print("[executePythonScript] 进程已退出，退出码: \(proc.terminationStatus)")
                        
                        let outputData = outputCollector.getData()
                        let output = String(data: outputData, encoding: .utf8) ?? ""
                        
                        NSLog("[executePythonScript] 输出长度: %d 字符", output.count)
                        print("[executePythonScript] 输出长度: \(output.count) 字符")
                        
                        // 打印前500字符用于调试
                        if output.count > 0 {
                            let preview = String(output.prefix(500))
                            NSLog("[executePythonScript] 输出预览: %@", preview)
                            print("[executePythonScript] 输出预览: \(preview)")
                        }
                        
                        if state.tryResume() {
                            if proc.terminationStatus != 0 {
                                let stderrData = stderrCollector.getData()
                                let errorOutput = String(data: stderrData, encoding: .utf8) ?? ""
                                NSLog("[executePythonScript] 脚本执行失败: %@", errorOutput)
                                print("[executePythonScript] 脚本执行失败: \(errorOutput)")
                                continuation.resume(throwing: LibimobiledeviceError.executionFailed(errorOutput.isEmpty ? output : errorOutput))
                            } else {
                                NSLog("[executePythonScript] 脚本执行成功，准备 resume continuation")
                                print("[executePythonScript] 脚本执行成功，准备 resume continuation")
                                continuation.resume(returning: output)
                                NSLog("[executePythonScript] continuation 已 resume")
                                print("[executePythonScript] continuation 已 resume")
                            }
                        }
                    }
                }
                
                do {
                    NSLog("[executePythonScript] 准备启动进程...")
                    print("[executePythonScript] 准备启动进程...")
                    try process.run()
                    NSLog("[executePythonScript] 进程已启动 (PID: %d)", process.processIdentifier)
                    print("[executePythonScript] 进程已启动 (PID: \(process.processIdentifier))")
                    // 不再使用 waitUntilExit，而是依赖 terminationHandler
                } catch {
                    timeoutTimer.cancel()
                    outputPipe.fileHandleForReading.readabilityHandler = nil
                    errorPipe.fileHandleForReading.readabilityHandler = nil
                    
                    if state.tryResume() {
                        NSLog("[executePythonScript] 执行出错: %@", error.localizedDescription)
                        print("[executePythonScript] 执行出错: \(error)")
                        continuation.resume(throwing: error)
                    }
                }
            }
        }
    }
}

/// 已连接设备信息
struct ConnectedDevice: Identifiable, Hashable {
    var id: String { udid }
    
    /// 设备 UDID
    let udid: String
    
    /// 设备名称（例如: "iPhone"）
    let name: String
    
    /// 设备型号（例如: "MQ6Y3CH/A"）
    let model: String?
    
    /// 产品类型（例如: "iPhone14,2"）
    let productType: String?
    
    /// 显示友好的设备描述
    var displayName: String {
        if let productType = productType {
            let friendlyName = Self.deviceTypeToFriendlyName(productType)
            return "\(name) (\(friendlyName))"
        }
        return name
    }
    
    /// 将产品类型转换为友好名称
    private static func deviceTypeToFriendlyName(_ productType: String) -> String {
        // 简化的设备类型映射
        let mapping: [String: String] = [
            "iPhone14,2": "iPhone 13 Pro",
            "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,4": "iPhone 13 mini",
            "iPhone14,5": "iPhone 13",
            "iPhone15,2": "iPhone 14 Pro",
            "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 14",
            "iPhone15,5": "iPhone 14 Plus",
            "iPhone16,1": "iPhone 15 Pro",
            "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro",
            "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus",
            "iPad13,4": "iPad Pro 11\" (3rd gen)",
            "iPad13,5": "iPad Pro 11\" (3rd gen)",
            "iPad13,8": "iPad Pro 12.9\" (5th gen)",
            "iPad13,9": "iPad Pro 12.9\" (5th gen)",
            "iPad14,1": "iPad mini (6th gen)",
            "iPad14,2": "iPad mini (6th gen)"
        ]
        return mapping[productType] ?? productType
    }
}

/// 已安装应用信息
struct InstalledApp: Identifiable, Hashable {
    let id = UUID()
    let bundleId: String
    let version: String
    let displayName: String  // 原始显示名称（从设备获取）
    var iconURL: URL?
    var appStoreName: String?  // 从 App Store 获取的名称
    var appStoreSeller: String?  // 从 App Store 获取的开发商
    var trackId: Int?  // App Store Track ID
    var localIconData: Data?  // 从设备直接获取的图标数据（Base64 解码后）
    
    /// 优先返回 App Store 名称，如果没有则返回原始显示名称
    var bestDisplayName: String {
        if let appStoreName = appStoreName, !appStoreName.isEmpty {
            return appStoreName
        }
        return displayName
    }
    
    /// 获取本地图标（如果有）
    var localIconImage: NSImage? {
        guard let data = localIconData else { return nil }
        return NSImage(data: data)
    }
    
    // 手动实现 Hashable，包含 iconURL 以便在图标更新时触发视图刷新
    func hash(into hasher: inout Hasher) {
        hasher.combine(bundleId)
        hasher.combine(iconURL)
        hasher.combine(appStoreName)
        hasher.combine(appStoreSeller)
        hasher.combine(localIconData)
    }
    
    static func == (lhs: InstalledApp, rhs: InstalledApp) -> Bool {
        lhs.bundleId == rhs.bundleId &&
        lhs.iconURL == rhs.iconURL &&
        lhs.appStoreName == rhs.appStoreName &&
        lhs.appStoreSeller == rhs.appStoreSeller &&
        lhs.localIconData == rhs.localIconData
    }
}

/// 设备上已安装的应用信息（从 pymobiledevice3 获取）
struct DeviceInstalledApp: Decodable, Identifiable {
    let bundleId: String
    let displayName: String
    let version: String
    let iconBase64: String?
    
    var id: String { bundleId }
    
    /// 将 base64 图标数据转换为 NSImage
    var iconImage: NSImage? {
        guard let base64String = iconBase64,
              let imageData = Data(base64Encoded: base64String),
              let image = NSImage(data: imageData) else {
            return nil
        }
        return image
    }
}

// ============================================================================
// MARK: - 错误类型
// ============================================================================

enum LibimobiledeviceError: LocalizedError {
    case toolNotFound(String)
    case executionFailed(String)
    case scriptError(String)
    
    var errorDescription: String? {
        switch self {
        case .toolNotFound(let name):
            return "工具未找到: \(name)"
        case .executionFailed(let output):
            return "执行失败: \(output)"
        case .scriptError(let error):
            return "脚本执行错误: \(error)"
        }
    }
}

// ============================================================================
// MARK: - 扩展
// ============================================================================

extension Array {
    func allContaining(_ predicate: (Element) -> Bool) -> Bool {
        return self.allSatisfy(predicate)
    }
}

extension String {
    /// 去除字符串两端的双引号
    func trimmingQuotes() -> String {
        var result = self
        // 去除开头的双引号
        if result.hasPrefix("\"") {
            result.removeFirst()
        }
        // 去除结尾的双引号
        if result.hasSuffix("\"") {
            result.removeLast()
        }
        return result
    }
}
