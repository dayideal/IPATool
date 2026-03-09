//
//  AFCManager.swift
//  IPATool
//
//  AFC (Apple File Conduit) 管理器
//  使用 pymobiledevice3 实现设备文件访问
//

import Foundation
import AppKit

/// AFC 文件管理器
/// 通过 Python 脚本 (pymobiledevice3) 实现 iOS 设备文件访问
class AFCManager {
    
    // MARK: - 单例
    
    static let shared = AFCManager()
    
    // MARK: - 属性
    
    /// Python 脚本路径
    private var scriptPath: URL?
    
    /// 是否已初始化
    private var isInitialized = false
    
    /// pymobiledevice3 是否可用
    private(set) var isPymobiledevice3Available = false
    
    // MARK: - 初始化
    
    private init() {
        setupScript()
    }
    
    /// 设置脚本
    private func setupScript() {
        // 从 Bundle 中获取脚本
        if let bundlePath = Bundle.main.resourcePath {
            let scriptURL = URL(fileURLWithPath: bundlePath)
                .appendingPathComponent("Tools")
                .appendingPathComponent("afc_helper.py")
            
            if FileManager.default.fileExists(atPath: scriptURL.path) {
                scriptPath = scriptURL
                isInitialized = true
                return
            }
        }
        
        // 回退：使用开发目录中的脚本
        let projectScript = URL(fileURLWithPath: #file)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Tools")
            .appendingPathComponent("afc_helper.py")
        
        if FileManager.default.fileExists(atPath: projectScript.path) {
            scriptPath = projectScript
            isInitialized = true
        }
    }
    
    // MARK: - 公共方法
    
    /// 检查依赖是否可用
    func checkDependencies() async -> (python: Bool, pymobiledevice3: Bool) {
        // 检查 Python
        let pythonAvailable = FileManager.default.fileExists(atPath: "/usr/bin/python3")
        
        guard pythonAvailable else {
            return (false, false)
        }
        
        // 检查 pymobiledevice3
        do {
            let result = try await executeScript(command: "check")
            if let data = result.data(using: .utf8),
               let json = try? JSONDecoder().decode(AFCResponse<CheckResult>.self, from: data),
               json.success {
                isPymobiledevice3Available = true
                return (true, true)
            }
        } catch {
            // 忽略错误
        }
        
        return (true, false)
    }
    
    /// 列出目录内容
    func listDirectory(udid: String, path: String) async throws -> [AFCFile] {
        let result = try await executeScript(command: "list", args: [udid, path])
        
        guard let data = result.data(using: .utf8) else {
            throw AFCError.invalidResponse
        }
        
        let response = try JSONDecoder().decode(AFCResponse<[AFCFile]>.self, from: data)
        
        if !response.success {
            throw AFCError.operationFailed(response.error ?? "未知错误")
        }
        
        return response.data ?? []
    }
    
    /// 下载文件
    func downloadFile(udid: String, remotePath: String, localPath: URL) async throws {
        let result = try await executeScript(command: "download", args: [udid, remotePath, localPath.path])
        
        guard let data = result.data(using: .utf8) else {
            throw AFCError.invalidResponse
        }
        
        let response = try JSONDecoder().decode(AFCResponse<DownloadResult>.self, from: data)
        
        if !response.success {
            throw AFCError.operationFailed(response.error ?? "下载失败")
        }
    }
    
    /// 上传文件
    func uploadFile(udid: String, localPath: URL, remotePath: String) async throws {
        let result = try await executeScript(command: "upload", args: [udid, localPath.path, remotePath])
        
        guard let data = result.data(using: .utf8) else {
            throw AFCError.invalidResponse
        }
        
        let response = try JSONDecoder().decode(AFCResponse<UploadResult>.self, from: data)
        
        if !response.success {
            throw AFCError.operationFailed(response.error ?? "上传失败")
        }
    }
    
    /// 删除文件或目录
    func delete(udid: String, path: String) async throws {
        let result = try await executeScript(command: "delete", args: [udid, path])
        
        guard let data = result.data(using: .utf8) else {
            throw AFCError.invalidResponse
        }
        
        let response = try JSONDecoder().decode(AFCResponse<DeleteResult>.self, from: data)
        
        if !response.success {
            throw AFCError.operationFailed(response.error ?? "删除失败")
        }
    }
    
    /// 创建目录
    func makeDirectory(udid: String, path: String) async throws {
        let result = try await executeScript(command: "mkdir", args: [udid, path])
        
        guard let data = result.data(using: .utf8) else {
            throw AFCError.invalidResponse
        }
        
        let response = try JSONDecoder().decode(AFCResponse<MkdirResult>.self, from: data)
        
        if !response.success {
            throw AFCError.operationFailed(response.error ?? "创建目录失败")
        }
    }
    
    /// 获取文件信息
    func getFileInfo(udid: String, path: String) async throws -> AFCFileInfo {
        let result = try await executeScript(command: "info", args: [udid, path])
        
        guard let data = result.data(using: .utf8) else {
            throw AFCError.invalidResponse
        }
        
        let response = try JSONDecoder().decode(AFCResponse<AFCFileInfo>.self, from: data)
        
        if !response.success {
            throw AFCError.operationFailed(response.error ?? "获取信息失败")
        }
        
        guard let info = response.data else {
            throw AFCError.invalidResponse
        }
        
        return info
    }
    
    /// 获取设备存储信息
    func getDeviceStorage(udid: String) async throws -> AFCStorageInfo {
        let result = try await executeScript(command: "stat", args: [udid])
        
        guard let data = result.data(using: .utf8) else {
            throw AFCError.invalidResponse
        }
        
        let response = try JSONDecoder().decode(AFCResponse<AFCStorageInfo>.self, from: data)
        
        if !response.success {
            throw AFCError.operationFailed(response.error ?? "获取存储信息失败")
        }
        
        guard let info = response.data else {
            throw AFCError.invalidResponse
        }
        
        return info
    }
    
    /// 获取已安装应用列表（包含图标）
    func getInstalledApps(udid: String) async throws -> [DeviceInstalledApp] {
        let result = try await executeScript(command: "apps", args: [udid])
        
        guard let data = result.data(using: .utf8) else {
            throw AFCError.invalidResponse
        }
        
        let response = try JSONDecoder().decode(AFCResponse<[DeviceInstalledApp]>.self, from: data)
        
        if !response.success {
            throw AFCError.operationFailed(response.error ?? "获取应用列表失败")
        }
        
        return response.data ?? []
    }
    
    // MARK: - 私有方法
    
    /// 执行 Python 脚本
    private func executeScript(command: String, args: [String] = []) async throws -> String {
        guard let scriptPath = scriptPath else {
            throw AFCError.scriptNotFound
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                let outputPipe = Pipe()
                let errorPipe = Pipe()
                
                process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
                process.arguments = [scriptPath.path, command] + args
                process.standardOutput = outputPipe
                process.standardError = errorPipe
                
                // 设置环境变量
                var env = ProcessInfo.processInfo.environment
                // 添加用户 Python 包路径
                let userSitePackages = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent("Library/Python/3.9/lib/python/site-packages").path
                if let existingPath = env["PYTHONPATH"] {
                    env["PYTHONPATH"] = "\(userSitePackages):\(existingPath)"
                } else {
                    env["PYTHONPATH"] = userSitePackages
                }
                process.environment = env
                
                do {
                    try process.run()
                    process.waitUntilExit()
                    
                    let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: outputData, encoding: .utf8) ?? ""
                    
                    if process.terminationStatus != 0 {
                        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
                        let errorOutput = String(data: errorData, encoding: .utf8) ?? ""
                        continuation.resume(throwing: AFCError.executionFailed(errorOutput.isEmpty ? output : errorOutput))
                    } else {
                        continuation.resume(returning: output)
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

// MARK: - 数据模型

/// AFC 响应结构
struct AFCResponse<T: Decodable>: Decodable {
    let success: Bool
    let error: String?
    let data: T?
}

/// AFC 文件信息
struct AFCFile: Decodable, Identifiable {
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modificationDate: String
    
    var id: String { path }
    
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    
    var formattedDate: String {
        // 解析 ISO 8601 日期
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        
        if let date = formatter.date(from: modificationDate) {
            let displayFormatter = DateFormatter()
            displayFormatter.dateStyle = .short
            displayFormatter.timeStyle = .short
            return displayFormatter.string(from: date)
        }
        
        // 尝试不带小数秒
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: modificationDate) {
            let displayFormatter = DateFormatter()
            displayFormatter.dateStyle = .short
            displayFormatter.timeStyle = .short
            return displayFormatter.string(from: date)
        }
        
        return modificationDate
    }
    
    var iconName: String {
        if isDirectory {
            return "folder.fill"
        }
        
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "jpg", "jpeg", "png", "gif", "heic", "heif":
            return "photo"
        case "mp4", "mov", "m4v", "avi":
            return "video"
        case "mp3", "m4a", "wav", "aac":
            return "music.note"
        case "pdf":
            return "doc.text"
        case "zip", "rar", "7z":
            return "doc.zipper"
        case "txt", "md", "json", "xml":
            return "doc.plaintext"
        default:
            return "doc"
        }
    }
}

/// 文件详细信息
struct AFCFileInfo: Decodable {
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modificationDate: String
    let raw: [String: String]?
}

/// 存储信息
struct AFCStorageInfo: Decodable {
    let totalBytes: Int64
    let freeBytes: Int64
    let usedBytes: Int64
    let model: String?
    
    var formattedTotal: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }
    
    var formattedFree: String {
        ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file)
    }
    
    var formattedUsed: String {
        ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
    }
    
    var usagePercentage: Double {
        guard totalBytes > 0 else { return 0 }
        return Double(usedBytes) / Double(totalBytes)
    }
}

/// 检查结果
struct CheckResult: Decodable {
    let version: String?
    let pymobiledevice3: String?
}

/// 下载结果
struct DownloadResult: Decodable {
    let downloaded: String?
    let size: Int64?
}

/// 上传结果
struct UploadResult: Decodable {
    let uploaded: String?
    let size: Int64?
}

/// 删除结果
struct DeleteResult: Decodable {
    let deleted: String?
}

/// 创建目录结果
struct MkdirResult: Decodable {
    let created: String?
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

// MARK: - 错误类型

enum AFCError: LocalizedError {
    case scriptNotFound
    case invalidResponse
    case operationFailed(String)
    case executionFailed(String)
    case dependencyMissing(String)
    
    var errorDescription: String? {
        switch self {
        case .scriptNotFound:
            return "AFC 脚本未找到"
        case .invalidResponse:
            return "无效的响应数据"
        case .operationFailed(let message):
            return message
        case .executionFailed(let message):
            return "执行失败: \(message)"
        case .dependencyMissing(let name):
            return "缺少依赖: \(name)"
        }
    }
}
