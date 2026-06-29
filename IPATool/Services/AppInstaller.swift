//
//  AppInstaller.swift
//  IPATool
//
//  应用安装服务
//  ============
//  这个文件负责将 IPA 文件安装到 iOS 设备上
//  
//  支持的安装方式：
//  1. devicectl - Xcode 的 CoreDevice 命令行工具（首选，需要 Xcode）
//  2. ideviceinstaller - libimobiledevice 工具集中的安装器
//  3. cfgutil - Apple Configurator 2 的命令行工具
//  4. Sideloadly - 第三方侧载工具
//
//  主要功能：
//  1. 设备管理 - 检测和监控连接的 iOS 设备
//  2. 应用安装 - 将 IPA 安装到设备
//  3. 安装进度追踪 - 显示安装进度
//
//  技术要点：
//  - 使用 Process 类执行命令行工具
//  - 优先使用 devicectl（Xcode 15+）
//  - 支持 libimobiledevice 作为备选
//  - 使用 Timer 定期刷新设备列表
//
//  前置要求：
//  - macOS 13.0 或更高版本
//  - 需要安装 Xcode 或 libimobiledevice
//

import Foundation
import AppKit

// ============================================================================
// MARK: - AppInstaller 主类
// ============================================================================

/// 应用安装服务类
///
/// 管理 iOS 设备连接和应用安装
/// 使用单例模式确保全局共享设备状态
class AppInstaller: ObservableObject {
    
    // ========================================================================
    // MARK: - 单例
    // ========================================================================
    
    /// 共享实例
    static let shared = AppInstaller()
    
    // ========================================================================
    // MARK: - devicectl 路径
    // ========================================================================
    
    /// devicectl 可执行文件路径（Xcode 的 CoreDevice 框架）
    private static let devicectlPath = "/Library/Developer/PrivateFrameworks/CoreDevice.framework/Versions/A/Resources/bin/devicectl"
    
    // ========================================================================
    // MARK: - 发布的属性（用于 UI 绑定）
    // ========================================================================
    
    /// 已连接的设备列表
    @Published var connectedDevices: [iOSDevice] = []
    
    /// 是否正在扫描设备
    @Published var isScanning: Bool = false
    
    /// 安装进度 (0.0 ~ 1.0)
    @Published var installProgress: Double = 0
    
    /// 当前安装状态
    @Published var installStatus: InstallStatus = .idle
    
    /// 提示信息
    @Published var hint: Hint?
    
    /// 当前正在安装的进程
    var installingProcess: Process?
    
    // ========================================================================
    // MARK: - 私有属性
    // ========================================================================
    
    /// 设备监控定时器
    private var deviceMonitorTimer: Timer?
    
    // ========================================================================
    // MARK: - 初始化和清理
    // ========================================================================
    
    /// 私有初始化方法
    private init() {
        startDeviceMonitoring()
    }
    
    /// 析构方法
    deinit {
        stopDeviceMonitoring()
    }
    
    // ========================================================================
    // MARK: - 设备管理 (Device Management)
    // ========================================================================
    
    /// 开始监控设备连接
    func startDeviceMonitoring() {
        // 立即刷新一次
        refreshDevices()
        
        // 定期刷新设备列表（每 5 秒）
        deviceMonitorTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.refreshDevices()
        }
    }
    
    /// 停止设备监控
    func stopDeviceMonitoring() {
        deviceMonitorTimer?.invalidate()
        deviceMonitorTimer = nil
    }
    
    /// 刷新设备列表
    func refreshDevices() {
        isScanning = true
        
        Task {
            let devices = await loadDevices()
            
            await MainActor.run {
                self.connectedDevices = devices
                self.isScanning = false
            }
        }
    }
    
    /// 加载设备列表
    /// 优先使用 devicectl，fallback 到 libimobiledevice
    private func loadDevices() async -> [iOSDevice] {
        // 方法1: 使用 devicectl (Xcode)
        if let devices = await scanWithDevicectl() {
            return devices
        }
        
        // 方法2: 使用 idevice_id (libimobiledevice，系统安装)
        if let devices = await scanWithIdevice() {
            return devices
        }
        
        // 方法3: 使用内置 ideviceinfo (LibimobiledeviceManager)
        if let devices = await scanWithBuiltinIdeviceinfo() {
            return devices
        }
        
        // 方法4: 使用 system_profiler (仅用于检测设备存在，不推荐用于获取 UDID)
        // 注意：system_profiler 获取的是序列号，不是 UDID，因此这个方法不再使用
        // if let devices = await scanWithSystemProfiler() {
        //     return devices
        // }
        
        return []
    }
    
    /// 使用 devicectl 扫描设备
    private func scanWithDevicectl() async -> [iOSDevice]? {
        guard FileManager.default.fileExists(atPath: Self.devicectlPath) else {
            return nil
        }
        
        do {
            let result = try await runDevicectl(["list", "devices"])
            
            // 解析 JSON 结果
            guard let resultDict = result["result"] as? [String: Any],
                  let devicesArray = resultDict["devices"] as? [[String: Any]] else {
                return nil
            }
            
            var devices: [iOSDevice] = []
            
            // 获取 libimobiledevice 格式的 UDID 列表及其关联的设备信息
            // 这里获取的是所有 USB 连接设备的 UDID
            let libimobiledeviceDeviceInfos = await getLibimobiledeviceDeviceInfos()
            
            for deviceData in devicesArray {
                if var device = parseDevicectlDevice(deviceData) {
                    // 尝试匹配 libimobiledevice UDID
                    // 由于 devicectl 返回的是 CoreDevice UUID，我们需要通过设备名称来匹配
                    // libimobiledevice 只能检测 USB 连接的设备
                    if device.connectionType == .usb {
                        // 尝试通过设备名称匹配
                        if let matchedInfo = libimobiledeviceDeviceInfos.first(where: { $0.name == device.name }) {
                            device.libimobiledeviceUDID = matchedInfo.udid
                            print("[AppInstaller]   ==> 通过设备名称匹配到 libimobiledevice UDID: \(matchedInfo.udid)")
                        } else if let matchedInfo = libimobiledeviceDeviceInfos.first(where: { $0.serialNumber == device.serialNumber && !device.serialNumber.isEmpty }) {
                            // 尝试通过序列号匹配
                            device.libimobiledeviceUDID = matchedInfo.udid
                            print("[AppInstaller]   ==> 通过序列号匹配到 libimobiledevice UDID: \(matchedInfo.udid)")
                        } else if libimobiledeviceDeviceInfos.count == 1 {
                            // 如果只有一个 libimobiledevice 设备，且当前 devicectl 设备是 USB 连接，直接匹配
                            device.libimobiledeviceUDID = libimobiledeviceDeviceInfos[0].udid
                            print("[AppInstaller]   ==> 唯一 USB 设备，直接匹配 libimobiledevice UDID: \(libimobiledeviceDeviceInfos[0].udid)")
                        } else {
                            print("[AppInstaller]   ==> 无法匹配 libimobiledevice UDID，使用 CoreDevice UUID 作为后备")
                        }
                    } else {
                        // WiFi 连接的设备无法使用 libimobiledevice
                        print("[AppInstaller]   ==> WiFi 设备，libimobiledevice 不支持")
                    }
                    devices.append(device)
                }
            }
            
            // 按最后连接时间排序
            devices.sort { $0.lastConnectionDate > $1.lastConnectionDate }
            
            return devices.isEmpty ? nil : devices
            
        } catch {
            print("[AppInstaller] devicectl 扫描失败: \(error)")
            return nil
        }
    }
    
    /// libimobiledevice 设备信息结构体
    /// 用于临时存储从 libimobiledevice 获取的设备信息，以便与 devicectl 设备进行匹配
    private struct LibimobiledeviceDeviceInfo {
        let udid: String
        let name: String
        let serialNumber: String
    }
    
    /// 获取 libimobiledevice 格式的 UDID 列表及其关联的设备信息
    /// 返回包含 UDID、设备名称和序列号的信息数组，用于与 devicectl 设备进行匹配
    private func getLibimobiledeviceDeviceInfos() async -> [LibimobiledeviceDeviceInfo] {
        var results: [LibimobiledeviceDeviceInfo] = []
        
        // 首先获取所有 UDID 列表
        let udids = await getLibimobiledeviceUDIDs()
        
        // 然后为每个 UDID 获取设备名称和序列号
        for udid in udids {
            let name = await getLibimobiledeviceDeviceName(udid: udid)
            let serialNumber = await getLibimobiledeviceSerialNumber(udid: udid)
            results.append(LibimobiledeviceDeviceInfo(udid: udid, name: name, serialNumber: serialNumber))
            print("[AppInstaller] libimobiledevice 设备: UDID=\(udid), name=\(name), serial=\(serialNumber)")
        }
        
        return results
    }
    
    /// 获取指定 UDID 设备的名称
    private func getLibimobiledeviceDeviceName(udid: String) async -> String {
        let libManager = LibimobiledeviceManager.shared
        
        // 优先使用内置工具
        if libManager.isToolAvailable(.ideviceinfo) {
            do {
                let result = try await libManager.execute(.ideviceinfo, arguments: ["-u", udid, "-k", "DeviceName"])
                if result.exitCode == 0 && !result.output.isEmpty {
                    return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } catch {
                // 继续尝试其他方法
            }
        }
        
        // 尝试系统安装的工具
        let possiblePaths = [
            "/usr/local/bin/ideviceinfo",
            "/opt/homebrew/bin/ideviceinfo"
        ]
        
        for path in possiblePaths {
            if FileManager.default.fileExists(atPath: path) {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = ["-u", udid, "-k", "DeviceName"]
                
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                
                do {
                    try process.run()
                    process.waitUntilExit()
                    
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    if let output = String(data: data, encoding: .utf8) {
                        let name = output.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty {
                            return name
                        }
                    }
                } catch {
                    continue
                }
            }
        }
        
        return ""
    }
    
    /// 获取指定 UDID 设备的序列号
    private func getLibimobiledeviceSerialNumber(udid: String) async -> String {
        let libManager = LibimobiledeviceManager.shared
        
        // 优先使用内置工具
        if libManager.isToolAvailable(.ideviceinfo) {
            do {
                let result = try await libManager.execute(.ideviceinfo, arguments: ["-u", udid, "-k", "SerialNumber"])
                if result.exitCode == 0 && !result.output.isEmpty {
                    return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } catch {
                // 继续尝试其他方法
            }
        }
        
        // 尝试系统安装的工具
        let possiblePaths = [
            "/usr/local/bin/ideviceinfo",
            "/opt/homebrew/bin/ideviceinfo"
        ]
        
        for path in possiblePaths {
            if FileManager.default.fileExists(atPath: path) {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = ["-u", udid, "-k", "SerialNumber"]
                
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                
                do {
                    try process.run()
                    process.waitUntilExit()
                    
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    if let output = String(data: data, encoding: .utf8) {
                        let serial = output.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !serial.isEmpty {
                            return serial
                        }
                    }
                } catch {
                    continue
                }
            }
        }
        
        return ""
    }
    
    /// 获取 libimobiledevice 格式的 UDID 列表
    private func getLibimobiledeviceUDIDs() async -> [String] {
        let libManager = LibimobiledeviceManager.shared
        
        // 优先使用内置工具
        if libManager.isToolAvailable(.ideviceinfo) {
            do {
                let result = try await libManager.execute(.ideviceinfo, arguments: ["-k", "UniqueDeviceID"])
                if result.exitCode == 0 && !result.output.isEmpty {
                    let udid = result.output.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !udid.isEmpty {
                        return [udid]
                    }
                }
            } catch {
                print("[AppInstaller] 获取 libimobiledevice UDID 失败: \(error)")
            }
        }
        
        // 尝试系统安装的 idevice_id
        let possiblePaths = [
            "/usr/local/bin/idevice_id",
            "/opt/homebrew/bin/idevice_id"
        ]
        
        for path in possiblePaths {
            if FileManager.default.fileExists(atPath: path) {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = ["-l"]
                
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                
                do {
                    try process.run()
                    process.waitUntilExit()
                    
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    if let output = String(data: data, encoding: .utf8) {
                        let udids = output.components(separatedBy: .newlines).filter { !$0.isEmpty }
                        if !udids.isEmpty {
                            return udids
                        }
                    }
                } catch {
                    continue
                }
            }
        }
        
        return []
    }
    
    /// 解析 devicectl 设备数据
    /// 从 devicectl 的 JSON 输出中提取尽可能多的设备信息
    private func parseDevicectlDevice(_ data: [String: Any]) -> iOSDevice? {
        let connectionProperties = data["connectionProperties"] as? [String: Any] ?? [:]
        let deviceProperties = data["deviceProperties"] as? [String: Any] ?? [:]
        let hardwareProperties = data["hardwareProperties"] as? [String: Any] ?? [:]
        
        // 检查设备连接状态
        let tunnelState = connectionProperties["tunnelState"] as? String ?? ""
        let transportType = connectionProperties["transportType"] as? String ?? ""
        let pairingState = connectionProperties["pairingState"] as? String ?? ""
        
        // 调试日志：打印设备连接信息
        let deviceName = deviceProperties["name"] as? String ?? "Unknown"
        print("[AppInstaller] 设备: \(deviceName)")
        print("[AppInstaller]   tunnelState: '\(tunnelState)'")
        print("[AppInstaller]   transportType: '\(transportType)'")
        print("[AppInstaller]   pairingState: '\(pairingState)'")
        
        // 严格的在线检测：
        // 只要有有效的传输类型（wired/localNetwork），就认为设备在线
        // transportType 为空表示设备未连接
        let validTransportTypes = ["localNetwork", "wired", "usb", "wifi"]
        let hasValidTransport = validTransportTypes.contains { transportType.lowercased().contains($0.lowercased()) }
        
        // 设备离线的条件：没有有效的传输类型
        let isOffline = !hasValidTransport
        
        print("[AppInstaller]   hasValidTransport: \(hasValidTransport), isOffline: \(isOffline)")
        
        // 只显示当前实际在线连接的设备
        guard !isOffline,
              let lastConnectionDateStr = connectionProperties["lastConnectionDate"] as? String,
              let udid = data["identifier"] as? String,
              let name = deviceProperties["name"] as? String,
              let model = hardwareProperties["marketingName"] as? String,
              let deviceTypeStr = hardwareProperties["deviceType"] as? String,
              let osVersion = deviceProperties["osVersionNumber"] as? String else {
            print("[AppInstaller]   => 设备离线或缺少必要信息，跳过")
            return nil
        }
        
        // 只支持 iPhone 和 iPad
        guard deviceTypeStr == "iPhone" || deviceTypeStr == "iPad" else {
            return nil
        }
        
        // 解析日期
        let dateFormatter = ISO8601DateFormatter()
        let lastConnectionDate = dateFormatter.date(from: lastConnectionDateStr) ?? Date()
        
        // 提取更多设备信息
        let modelIdentifier = hardwareProperties["productType"] as? String ?? ""
        let buildVersion = deviceProperties["osBuildUpdate"] as? String ?? ""
        let cpuArchitecture = hardwareProperties["cpuType"] as? [String: Any]
        let cpuName = cpuArchitecture?["name"] as? String ?? ""
        let screenWidth = hardwareProperties["screenWidth"] as? Int ?? 0
        let screenHeight = hardwareProperties["screenHeight"] as? Int ?? 0
        let screenResolution = screenWidth > 0 ? "\(screenWidth) × \(screenHeight)" : ""
        
        // 存储信息
        let storageCapacity = hardwareProperties["internalStorageCapacity"] as? Int64 ?? 0
        
        // 连接类型判断：
        // devicectl 返回的 transportType 可能值：
        // - "wired" = USB 有线连接
        // - "localNetwork" = WiFi 无线连接
        // - 其他可能值需要通过实际测试确认
        let connectionType: iOSDevice.ConnectionType
        let lowerTransportType = transportType.lowercased()
        
        // USB 连接的识别条件（更宽松）
        let isUSBConnection = lowerTransportType == "wired" || 
                              lowerTransportType.contains("usb") ||
                              lowerTransportType.contains("wire") ||
                              lowerTransportType.isEmpty  // 如果 transportType 为空，可能需要通过其他方式判断
        
        // WiFi 连接的识别条件
        let isWiFiConnection = lowerTransportType == "localnetwork" || 
                               lowerTransportType.contains("wifi") ||
                               lowerTransportType.contains("network") ||
                               lowerTransportType.contains("wireless")
        
        // 检查是否有 USB 相关属性（备用检测方式）
        let usbSerialNumber = connectionProperties["usbSerialNumber"] as? String
        let hasUSBSerial = usbSerialNumber != nil && !usbSerialNumber!.isEmpty
        
        if isUSBConnection || hasUSBSerial {
            connectionType = .usb
        } else if isWiFiConnection {
            connectionType = .wifi
        } else {
            // 如果无法确定，通过检查 tunnel 状态来判断
            // tunnelState 为 "connected" 且没有 USB 序列号通常意味着 WiFi
            if tunnelState == "connected" && !hasUSBSerial {
                connectionType = .wifi
            } else {
                // 默认按 USB 处理
                connectionType = .usb
            }
        }
        
        print("[AppInstaller]   => 连接类型: \(connectionType.rawValue) (transportType: '\(transportType)', hasUSBSerial: \(hasUSBSerial), tunnelState: '\(tunnelState)')")
        
        // 配对状态（使用前面已获取的 pairingState，如果为空则默认 "paired"）
        let pairingStateValue = pairingState.isEmpty ? "paired" : pairingState
        
        // 设备颜色
        let deviceColor = hardwareProperties["deviceEnclosureColor"] as? String ?? ""
        
        // 序列号和 ECID
        let serialNumber = hardwareProperties["serialNumber"] as? String ?? ""
        let ecid = hardwareProperties["ecid"] as? String ?? (hardwareProperties["ecid"] as? Int64).map { String($0) } ?? ""
        
        // 开发者模式
        let developerModeEnabled = deviceProperties["developerModeStatus"] as? String == "enabled"
        
        // 密码锁
        let passcodeEnabled = deviceProperties["isPasscodeEnabled"] as? Bool ?? false
        
        // WiFi 和蓝牙地址
        let wifiAddress = hardwareProperties["wifiAddress"] as? String ?? ""
        let bluetoothAddress = hardwareProperties["bluetoothAddress"] as? String ?? ""
        
        return iOSDevice(
            udid: udid,
            name: name,
            model: model,
            modelIdentifier: modelIdentifier,
            deviceType: deviceTypeStr,
            iosVersion: osVersion,
            buildVersion: buildVersion,
            cpuArchitecture: cpuName,
            screenResolution: screenResolution,
            storageCapacity: storageCapacity,
            developerModeEnabled: developerModeEnabled,
            passcodeEnabled: passcodeEnabled,
            wifiAddress: wifiAddress,
            bluetoothAddress: bluetoothAddress,
            connectionType: connectionType,
            pairingState: pairingStateValue,
            lastConnectionDate: lastConnectionDate,
            deviceColor: deviceColor,
            deviceEnclosureColor: deviceColor,
            serialNumber: serialNumber,
            ecid: ecid
        )
    }
    
    /// 运行 devicectl 命令并返回 JSON 结果
    private func runDevicectl(_ args: [String], process: Process = Process()) async throws -> [String: Any] {
        let tempDir = FileManager.default.temporaryDirectory
        let filename = UUID().uuidString
        let tempJsonFile = tempDir.appendingPathComponent(filename).appendingPathExtension("json")
        
        defer {
            try? FileManager.default.removeItem(at: tempJsonFile)
        }
        
        let arguments = args + ["-j", tempJsonFile.path, "-q"]
        
        return try await withCheckedThrowingContinuation { continuation in
            process.executableURL = URL(fileURLWithPath: Self.devicectlPath)
            process.arguments = arguments
            
            do {
                try process.run()
                process.waitUntilExit()
                
                guard process.terminationReason == .exit else {
                    continuation.resume(returning: [:])
                    return
                }
                
                guard let jsonData = try? Data(contentsOf: tempJsonFile),
                      let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
                    continuation.resume(returning: [:])
                    return
                }
                
                continuation.resume(returning: json)
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
    
    /// 使用 idevice_id 扫描设备
    private func scanWithIdevice() async -> [iOSDevice]? {
        let process = Process()
        
        // 尝试多个可能的路径
        let possiblePaths = [
            "/usr/local/bin/idevice_id",
            "/opt/homebrew/bin/idevice_id"
        ]
        
        var executablePath: String?
        for path in possiblePaths {
            if FileManager.default.fileExists(atPath: path) {
                executablePath = path
                break
            }
        }
        
        guard let path = executablePath else {
            return nil
        }
        
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-l"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let output = String(data: data, encoding: .utf8) else { return nil }
            
            let udids = output.components(separatedBy: .newlines).filter { !$0.isEmpty }
            
            var devices: [iOSDevice] = []
            for udid in udids {
                if let device = await getDeviceInfo(udid: udid) {
                    devices.append(device)
                }
            }
            
            return devices.isEmpty ? nil : devices
        } catch {
            return nil
        }
    }
    
    /// 使用内置的 ideviceinfo 扫描设备
    /// 这个方法使用 LibimobiledeviceManager 管理的内置工具
    private func scanWithBuiltinIdeviceinfo() async -> [iOSDevice]? {
        let libManager = LibimobiledeviceManager.shared
        
        // 检查内置 ideviceinfo 是否可用
        guard libManager.isToolAvailable(.ideviceinfo) else {
            return nil
        }
        
        do {
            // 不指定 UDID 时，ideviceinfo 会返回默认连接设备的信息
            // 我们可以从输出中解析 UniqueDeviceID
            let result = try await libManager.execute(.ideviceinfo, arguments: [])
            
            if result.exitCode != 0 || result.output.isEmpty {
                return nil
            }
            
            // 解析输出获取 UDID
            var udid: String?
            var name = "iOS Device"
            var model = "Unknown"
            var modelIdentifier = ""
            var iosVersion = "Unknown"
            var buildVersion = ""
            var deviceType = "iPhone"
            var cpuArchitecture = ""
            var wifiAddress = ""
            var bluetoothAddress = ""
            var serialNumber = ""
            
            let lines = result.output.components(separatedBy: "\n")
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if let colonIndex = trimmed.firstIndex(of: ":") {
                    let key = String(trimmed[..<colonIndex]).trimmingCharacters(in: .whitespaces)
                    let value = String(trimmed[trimmed.index(after: colonIndex)...]).trimmingCharacters(in: .whitespaces)
                    
                    switch key {
                    case "UniqueDeviceID":
                        udid = value
                    case "DeviceName":
                        name = value
                    case "ProductType":
                        modelIdentifier = value
                        model = iOSDevice.modelName(for: value)
                        deviceType = value.hasPrefix("iPad") ? "iPad" : "iPhone"
                    case "ProductVersion":
                        iosVersion = value
                    case "BuildVersion":
                        buildVersion = value
                    case "CPUArchitecture":
                        cpuArchitecture = value
                    case "WiFiAddress":
                        wifiAddress = value
                    case "BluetoothAddress":
                        bluetoothAddress = value
                    case "SerialNumber":
                        serialNumber = value
                    default:
                        break
                    }
                }
            }
            
            guard let deviceUDID = udid, !deviceUDID.isEmpty else {
                return nil
            }
            
            let device = iOSDevice(
                udid: deviceUDID,
                name: name,
                model: model,
                modelIdentifier: modelIdentifier,
                deviceType: deviceType,
                iosVersion: iosVersion,
                buildVersion: buildVersion,
                cpuArchitecture: cpuArchitecture,
                wifiAddress: wifiAddress,
                bluetoothAddress: bluetoothAddress,
                connectionType: .usb,
                lastConnectionDate: Date(),
                serialNumber: serialNumber
            )
            
            return [device]
        } catch {
            print("[AppInstaller] 内置 ideviceinfo 扫描失败: \(error)")
            return nil
        }
    }
    
    /// 使用 system_profiler 扫描设备
    /// 注意：此方法获取的是序列号，不是 UDID，不应用于 libimobiledevice 工具
    private func scanWithSystemProfiler() async -> [iOSDevice]? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPUSBDataType", "-json"]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let usbData = json["SPUSBDataType"] as? [[String: Any]] else {
                return nil
            }
            
            var devices: [iOSDevice] = []
            findIOSDevices(in: usbData, devices: &devices)
            
            return devices.isEmpty ? nil : devices
        } catch {
            return nil
        }
    }
    
    /// 递归查找 iOS 设备
    private func findIOSDevices(in items: [[String: Any]], devices: inout [iOSDevice]) {
        for item in items {
            if let name = item["_name"] as? String,
               (name.contains("iPhone") || name.contains("iPad") || name.contains("iPod")) {
                
                let device = iOSDevice(
                    udid: item["serial_num"] as? String ?? "unknown",
                    name: name,
                    model: name,
                    iosVersion: "Unknown",
                    connectionType: .usb,
                    lastConnectionDate: Date()
                )
                devices.append(device)
            }
            
            if let children = item["_items"] as? [[String: Any]] {
                findIOSDevices(in: children, devices: &devices)
            }
        }
    }
    
    /// 获取设备详细信息（使用 ideviceinfo）
    /// 增强版：获取所有可用的设备信息
    private func getDeviceInfo(udid: String) async -> iOSDevice? {
        let possiblePaths = [
            "/usr/local/bin/ideviceinfo",
            "/opt/homebrew/bin/ideviceinfo"
        ]
        
        var executablePath: String?
        for path in possiblePaths {
            if FileManager.default.fileExists(atPath: path) {
                executablePath = path
                break
            }
        }
        
        guard let path = executablePath else {
            return nil
        }
        
        // ================================================================
        // 基本信息
        // ================================================================
        var name = "iOS Device"
        var model = "Unknown"
        var modelIdentifier = ""
        var iosVersion = "Unknown"
        var buildVersion = ""
        var deviceType = "iPhone"
        var serialNumber = ""
        var deviceClass = ""
        var modelNumber = ""
        var regulatoryModelNumber = ""
        
        // 获取设备名称
        if let output = runIdeviceinfo(path: path, udid: udid, key: "DeviceName") {
            name = output
        }
        
        // 获取设备型号
        if let output = runIdeviceinfo(path: path, udid: udid, key: "ProductType") {
            modelIdentifier = output
            model = iOSDevice.modelName(for: output)
            deviceType = output.hasPrefix("iPad") ? "iPad" : "iPhone"
        }
        
        // 获取 iOS 版本
        if let output = runIdeviceinfo(path: path, udid: udid, key: "ProductVersion") {
            iosVersion = output
        }
        
        // 获取构建版本
        if let output = runIdeviceinfo(path: path, udid: udid, key: "BuildVersion") {
            buildVersion = output
        }
        
        // 获取序列号
        if let output = runIdeviceinfo(path: path, udid: udid, key: "SerialNumber") {
            serialNumber = output
        }
        
        // 设备类别
        if let output = runIdeviceinfo(path: path, udid: udid, key: "DeviceClass") {
            deviceClass = output
        }
        
        // 型号编号
        if let output = runIdeviceinfo(path: path, udid: udid, key: "ModelNumber") {
            modelNumber = output
        }
        
        // 监管型号编号
        if let output = runIdeviceinfo(path: path, udid: udid, key: "RegulatoryModelNumber") {
            regulatoryModelNumber = output
        }
        
        // ================================================================
        // 硬件信息
        // ================================================================
        let cpuArchitecture = runIdeviceinfo(path: path, udid: udid, key: "CPUArchitecture") ?? ""
        let hardwareModel = runIdeviceinfo(path: path, udid: udid, key: "HardwareModel") ?? ""
        let hardwarePlatform = runIdeviceinfo(path: path, udid: udid, key: "HardwarePlatform") ?? ""
        let chipID = runIdeviceinfo(path: path, udid: udid, key: "ChipID") ?? ""
        let boardID = runIdeviceinfo(path: path, udid: udid, key: "BoardId") ?? ""
        let ecid = runIdeviceinfo(path: path, udid: udid, key: "UniqueChipID") ?? ""
        let dieID = runIdeviceinfo(path: path, udid: udid, key: "DieID") ?? ""
        let chipSerialNumber = runIdeviceinfo(path: path, udid: udid, key: "ChipSerialNo") ?? ""
        let mainLogicBoardSerialNumber = runIdeviceinfo(path: path, udid: udid, key: "MLBSerialNumber") ?? ""
        
        // ================================================================
        // 系统信息
        // ================================================================
        let basebandVersion = runIdeviceinfo(path: path, udid: udid, key: "BasebandVersion") ?? ""
        let firmwareVersion = runIdeviceinfo(path: path, udid: udid, key: "FirmwareVersion") ?? ""
        let activationState = runIdeviceinfo(path: path, udid: udid, key: "ActivationState") ?? ""
        
        // ================================================================
        // 账户和运营商信息
        // ================================================================
        let phoneNumber = runIdeviceinfo(path: path, udid: udid, key: "PhoneNumber") ?? ""
        let carrier = runIdeviceinfo(path: path, udid: udid, key: "CarrierBundleInfoArray") ?? ""
        
        // ================================================================
        // 安全和设备状态
        // ================================================================
        let developerModeStatus = runIdeviceinfo(path: path, udid: udid, key: "DeveloperStatus")
        let developerModeEnabled = developerModeStatus == "Development"
        let passcodeEnabled = runIdeviceinfo(path: path, udid: udid, key: "PasswordProtected") == "true"
        let passwordLocked = runIdeviceinfo(path: path, udid: udid, key: "PasswordLocked") == "true"
        
        // ================================================================
        // 网络信息
        // ================================================================
        let wifiAddress = runIdeviceinfo(path: path, udid: udid, key: "WiFiAddress") ?? ""
        let bluetoothAddress = runIdeviceinfo(path: path, udid: udid, key: "BluetoothAddress") ?? ""
        let ethernetAddress = runIdeviceinfo(path: path, udid: udid, key: "EthernetAddress") ?? ""
        
        // ================================================================
        // SIM 和 IMEI 信息
        // ================================================================
        let imei1 = runIdeviceinfo(path: path, udid: udid, key: "InternationalMobileEquipmentIdentity") ?? ""
        let imei2 = runIdeviceinfo(path: path, udid: udid, key: "InternationalMobileEquipmentIdentity2") ?? ""
        let iccid1 = runIdeviceinfo(path: path, udid: udid, key: "IntegratedCircuitCardIdentity") ?? ""
        let iccid2 = runIdeviceinfo(path: path, udid: udid, key: "IntegratedCircuitCardIdentity2") ?? ""
        let mcc = runIdeviceinfo(path: path, udid: udid, key: "MobileSubscriberCountryCode") ?? ""
        let mnc = runIdeviceinfo(path: path, udid: udid, key: "MobileSubscriberNetworkCode") ?? ""
        let simStatus = runIdeviceinfo(path: path, udid: udid, key: "SIMStatus") ?? ""
        
        // ================================================================
        // 设备颜色和外观
        // ================================================================
        let deviceColor = runIdeviceinfo(path: path, udid: udid, key: "DeviceColor") ?? ""
        let deviceEnclosureColor = runIdeviceinfo(path: path, udid: udid, key: "DeviceEnclosureColor") ?? ""
        
        // ================================================================
        // 区域和语言
        // ================================================================
        let region = runIdeviceinfo(path: path, udid: udid, key: "RegionInfo") ?? ""
        let language = runIdeviceinfo(path: path, udid: udid, key: "DeviceLanguage") ?? ""
        let timeZone = runIdeviceinfo(path: path, udid: udid, key: "TimeZone") ?? ""
        
        // ================================================================
        // 存储信息 (com.apple.disk_usage domain)
        // ================================================================
        var storageCapacity: Int64 = 0
        var storageAvailable: Int64 = 0
        var storagePhotos: Int64 = 0
        var storageAudio: Int64 = 0
        let storageVideo: Int64 = 0
        var storageApps: Int64 = 0
        let storageDocuments: Int64 = 0
        
        if let capacityStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.disk_usage", key: "TotalDiskCapacity"),
           let capacity = Int64(capacityStr) {
            storageCapacity = capacity
        }
        if let availableStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.disk_usage", key: "AmountDataAvailable"),
           let available = Int64(availableStr) {
            storageAvailable = available
        }
        if let photosStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.disk_usage", key: "CameraUsage"),
           let photos = Int64(photosStr) {
            storagePhotos = photos
        }
        if let audioStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.disk_usage", key: "MobileApplicationUsage"),
           let audio = Int64(audioStr) {
            storageApps = audio
        }
        if let mediaStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.disk_usage", key: "MediaCacheUsage"),
           let media = Int64(mediaStr) {
            storageAudio = media
        }
        
        // ================================================================
        // 电池信息 (com.apple.mobile.battery domain)
        // ================================================================
        var batteryLevel: Int = -1
        var batteryState = ""
        var batteryCycleCount: Int = -1
        var batteryCurrentCapacity: Int = -1
        var batteryDesignCapacity: Int = -1
        var batteryTemperature: Double = -999
        var batteryHealth: Int = -1
        var batteryVoltage: Int = 0
        var batteryInstantAmperage: Int = 0
        
        if let levelStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "BatteryCurrentCapacity"),
           let level = Int(levelStr) {
            batteryLevel = level
        }
        
        // 检查充电状态
        let isCharging = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "BatteryIsCharging") == "true"
        let externalConnected = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "ExternalConnected") == "true"
        let fullyCharged = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "FullyCharged") == "true"
        
        if fullyCharged {
            batteryState = "Full"
        } else if isCharging {
            batteryState = "Charging"
        } else if externalConnected {
            batteryState = "Connected"
        } else {
            batteryState = "Unplugged"
        }
        
        if let cycleStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "CycleCount"),
           let cycle = Int(cycleStr) {
            batteryCycleCount = cycle
        }
        if let currentCapStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "NominalChargeCapacity"),
           let currentCap = Int(currentCapStr) {
            batteryCurrentCapacity = currentCap
        }
        if let designCapStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "DesignCapacity"),
           let designCap = Int(designCapStr) {
            batteryDesignCapacity = designCap
        }
        if let tempStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "Temperature"),
           let temp = Double(tempStr) {
            batteryTemperature = temp / 100.0  // 转换为摄氏度
        }
        if let voltageStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "Voltage"),
           let voltage = Int(voltageStr) {
            batteryVoltage = voltage
        }
        if let amperageStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "InstantAmperage"),
           let amperage = Int(amperageStr) {
            batteryInstantAmperage = amperage
        }
        
        // 计算电池健康度
        if batteryDesignCapacity > 0 && batteryCurrentCapacity > 0 {
            batteryHealth = Int(Double(batteryCurrentCapacity) / Double(batteryDesignCapacity) * 100)
        }
        
        // ================================================================
        // 充电器信息 (com.apple.mobile.battery domain)
        // ================================================================
        var chargerDescription = ""
        var chargerWattage: Double = 0
        let chargerVoltage: Int = 0
        let chargerCurrent: Int = 0
        
        if let desc = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "AdapterDetails") {
            chargerDescription = desc
        }
        if let wattageStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.battery", key: "AdapterWatts"),
           let wattage = Double(wattageStr) {
            chargerWattage = wattage
        }
        
        // ================================================================
        // 安全信息 (com.apple.mobile.backup domain)
        // ================================================================
        var iCloudBackupEnabled = false
        var findMyiPhoneEnabled = false
        
        if let backupStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.mobile.backup", key: "CloudBackupEnabled") {
            iCloudBackupEnabled = backupStr == "true"
        }
        
        // 查找我的 iPhone 状态 (从 fmip_protected 属性获取)
        if let fmipStr = runIdeviceinfo(path: path, udid: udid, key: "fmip_protected") {
            findMyiPhoneEnabled = fmipStr == "true" || fmipStr == "1"
        }
        
        // ================================================================
        // MDM 和组织监管信息
        // ================================================================
        var supervisedByOrganization = false
        
        if let supervisedStr = runIdeviceinfo(path: path, udid: udid, key: "IsSupervised") {
            supervisedByOrganization = supervisedStr == "true"
        }
        
        // ================================================================
        // 辅助功能信息 (com.apple.Accessibility domain)
        // ================================================================
        var voiceOverEnabled = false
        var zoomEnabled = false
        var invertColorsEnabled = false
        var assistiveTouchEnabled = false
        
        if let voStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.Accessibility", key: "VoiceOverEnabled") {
            voiceOverEnabled = voStr == "true"
        }
        if let zoomStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.Accessibility", key: "ZoomEnabled") {
            zoomEnabled = zoomStr == "true"
        }
        if let invertStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.Accessibility", key: "InvertColorsEnabled") {
            invertColorsEnabled = invertStr == "true"
        }
        if let atStr = runIdeviceinfoWithDomain(path: path, udid: udid, domain: "com.apple.Accessibility", key: "AssistiveTouchEnabled") {
            assistiveTouchEnabled = atStr == "true"
        }
        
        // ================================================================
        // 计算已使用存储空间
        // ================================================================
        let storageUsed = storageCapacity > 0 ? storageCapacity - storageAvailable : 0
        let storageOther = storageUsed - storagePhotos - storageAudio - storageVideo - storageApps - storageDocuments
        
        return iOSDevice(
            udid: udid,
            name: name,
            model: model,
            modelIdentifier: modelIdentifier,
            deviceType: deviceType,
            deviceClass: deviceClass,
            modelNumber: modelNumber,
            regulatoryModelNumber: regulatoryModelNumber,
            phoneNumber: phoneNumber,
            carrier: carrier,
            iosVersion: iosVersion,
            buildVersion: buildVersion,
            firmwareVersion: firmwareVersion,
            basebandVersion: basebandVersion,
            activationState: activationState,
            cpuArchitecture: cpuArchitecture,
            hardwareModel: hardwareModel,
            hardwarePlatform: hardwarePlatform,
            chipID: chipID,
            chipSerialNumber: chipSerialNumber,
            mainLogicBoardSerialNumber: mainLogicBoardSerialNumber,
            boardID: boardID,
            dieID: dieID,
            uniqueChipID: ecid,
            storageCapacity: storageCapacity,
            storageAvailable: storageAvailable,
            storageUsed: storageUsed,
            storagePhotos: storagePhotos,
            storageAudio: storageAudio,
            storageVideo: storageVideo,
            storageApps: storageApps,
            storageDocuments: storageDocuments,
            storageOther: storageOther > 0 ? storageOther : 0,
            batteryLevel: batteryLevel,
            batteryState: batteryState,
            batteryCurrentCapacity: batteryCurrentCapacity,
            batteryDesignCapacity: batteryDesignCapacity,
            batteryCycleCount: batteryCycleCount,
            batteryTemperature: batteryTemperature,
            batteryInstantAmperage: batteryInstantAmperage,
            batteryVoltage: batteryVoltage,
            batteryHealth: batteryHealth,
            chargerDescription: chargerDescription,
            chargerWattage: chargerWattage,
            chargerVoltage: chargerVoltage,
            chargerCurrent: chargerCurrent,
            developerModeEnabled: developerModeEnabled,
            passcodeEnabled: passcodeEnabled,
            passwordLocked: passwordLocked,
            iCloudBackupEnabled: iCloudBackupEnabled,
            findMyiPhoneEnabled: findMyiPhoneEnabled,
            supervisedByOrganization: supervisedByOrganization,
            imei1: imei1,
            imei2: imei2,
            iccid1: iccid1,
            iccid2: iccid2,
            mcc: mcc,
            mnc: mnc,
            simStatus: simStatus,
            wifiAddress: wifiAddress,
            bluetoothAddress: bluetoothAddress,
            ethernetAddress: ethernetAddress,
            connectionType: .usb,
            lastConnectionDate: Date(),
            deviceColor: deviceColor,
            deviceEnclosureColor: deviceEnclosureColor,
            serialNumber: serialNumber,
            ecid: ecid,
            language: language,
            region: region,
            timeZone: timeZone,
            voiceOverEnabled: voiceOverEnabled,
            zoomEnabled: zoomEnabled,
            invertColorsEnabled: invertColorsEnabled,
            assistiveTouchEnabled: assistiveTouchEnabled
        )
    }
    
    /// 运行 ideviceinfo 命令（带 domain）
    private func runIdeviceinfoWithDomain(path: String, udid: String, domain: String, key: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-u", udid, "-q", domain, "-k", key]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
    
    /// 运行 ideviceinfo 命令
    private func runIdeviceinfo(path: String, udid: String, key: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["-u", udid, "-k", key]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        
        do {
            try process.run()
            process.waitUntilExit()
            
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }
    
    // ========================================================================
    // MARK: - 安装功能 (Installation)
    // ========================================================================
    
    /// 安装 IPA 到设备
    /// 优先使用 devicectl，fallback 到其他工具
    func installIPA(_ ipaURL: URL, to device: iOSDevice) async throws {
        // 重置状态
        await MainActor.run {
            self.installStatus = .preparing
            self.installProgress = 0
            self.hint = nil
        }
        
        // 优先使用 devicectl
        if FileManager.default.fileExists(atPath: Self.devicectlPath) {
            try await installWithDevicectl(ipaURL, to: device)
            return
        }
        
        // 尝试 ideviceinstaller
        if await checkToolAvailable("ideviceinstaller") {
            try await installWithIdeviceinstaller(ipaURL, to: device)
            return
        }
        
        // 尝试 cfgutil
        if await checkToolAvailable("cfgutil") {
            try await installWithCfgutil(ipaURL, to: device)
            return
        }
        
        throw InstallError.noToolAvailable
    }
    
    /// 使用 devicectl 安装
    private func installWithDevicectl(_ ipaURL: URL, to device: iOSDevice) async throws {
        let process = Process()
        installingProcess = process
        
        defer {
            installingProcess = nil
        }
        
        await MainActor.run {
            self.installStatus = .installing
        }
        
        let arguments = [
            "device", "install", "app",
            "-d", device.udid,
            ipaURL.path
        ]
        
        let result = try await runDevicectl(arguments, process: process)
        
        // 检查错误
        if let error = result["error"] as? [String: Any],
           let code = error["code"] as? Int,
           let domain = error["domain"] as? String {
            
            let userInfo = error["userInfo"] as? [String: Any]
            let description = (userInfo?[NSLocalizedDescriptionKey] as? [String: Any])?["string"] as? String
            
            await MainActor.run {
                self.installStatus = .failed(NSError(domain: domain, code: code, userInfo: [
                    NSLocalizedDescriptionKey: description ?? "安装失败"
                ]))
                self.hint = Hint(message: description ?? "安装失败", color: .red)
            }
            
            throw InstallError.installFailed
        }
        
        await MainActor.run {
            self.installStatus = .completed
            self.installProgress = 1.0
        }
    }
    
    /// 使用 ideviceinstaller 安装
    /// 优先使用 LibimobiledeviceManager 管理的内置工具
    private func installWithIdeviceinstaller(_ ipaURL: URL, to device: iOSDevice) async throws {
        // 优先使用内置工具（通过 LibimobiledeviceManager 管理）
        let libManager = LibimobiledeviceManager.shared
        
        if libManager.isToolAvailable(.ideviceinstaller) {
            // 使用内置工具，需要设置正确的 DYLD_LIBRARY_PATH
            await MainActor.run {
                self.installStatus = .installing
            }
            
            do {
                // 使用 LibimobiledeviceManager 的 execute 方法，该方法会正确设置 DYLD_LIBRARY_PATH
                // 使用 libimobiledeviceUDID 而不是 udid，因为 libimobiledevice 工具需要传统 UDID 格式
                let result = try await libManager.execute(.ideviceinstaller, arguments: ["-u", device.libimobiledeviceUDID, "-i", ipaURL.path])
                
                if result.exitCode != 0 {
                    // 解析错误信息
                    let errorMessage = result.output.isEmpty ? "安装失败" : result.output
                    await MainActor.run {
                        self.installStatus = .failed(NSError(domain: "ideviceinstaller", code: Int(result.exitCode), userInfo: [
                            NSLocalizedDescriptionKey: errorMessage
                        ]))
                        self.hint = Hint(message: errorMessage, color: .red)
                    }
                    throw InstallError.installFailed
                }
                
                await MainActor.run {
                    self.installStatus = .completed
                    self.installProgress = 1.0
                }
                return
            } catch {
                // 如果内置工具执行失败，记录错误但继续尝试其他方法
                print("[AppInstaller] 内置 ideviceinstaller 执行失败: \(error)")
            }
        }
        
        // 回退到系统安装的工具
        let possiblePaths = [
            "/usr/local/bin/ideviceinstaller",
            "/opt/homebrew/bin/ideviceinstaller"
        ]
        
        var executablePath: String?
        for path in possiblePaths {
            if FileManager.default.fileExists(atPath: path) {
                executablePath = path
                break
            }
        }
        
        guard let path = executablePath else {
            throw InstallError.noToolAvailable
        }
        
        let process = Process()
        installingProcess = process
        
        defer {
            installingProcess = nil
        }
        
        process.executableURL = URL(fileURLWithPath: path)
        // 使用 libimobiledeviceUDID 而不是 udid，因为 libimobiledevice 工具需要传统 UDID 格式
        process.arguments = ["-u", device.libimobiledeviceUDID, "-i", ipaURL.path]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        await MainActor.run {
            self.installStatus = .installing
        }
        
        // 监控输出以更新进度
        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { [weak self] fileHandle in
            let data = fileHandle.availableData
            if let output = String(data: data, encoding: .utf8) {
                self?.parseInstallProgress(output)
            }
        }
        
        try process.run()
        process.waitUntilExit()
        
        handle.readabilityHandler = nil
        
        if process.terminationStatus != 0 {
            await MainActor.run {
                self.installStatus = .failed(InstallError.installFailed)
            }
            throw InstallError.installFailed
        }
        
        await MainActor.run {
            self.installStatus = .completed
            self.installProgress = 1.0
        }
    }
    
    /// 使用 cfgutil 安装
    private func installWithCfgutil(_ ipaURL: URL, to device: iOSDevice) async throws {
        let process = Process()
        installingProcess = process
        
        defer {
            installingProcess = nil
        }
        
        process.executableURL = URL(fileURLWithPath: "/usr/local/bin/cfgutil")
        process.arguments = ["--ecid", device.udid, "install-app", ipaURL.path]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        await MainActor.run {
            self.installStatus = .installing
        }
        
        try process.run()
        process.waitUntilExit()
        
        if process.terminationStatus != 0 {
            await MainActor.run {
                self.installStatus = .failed(InstallError.installFailed)
            }
            throw InstallError.installFailed
        }
        
        await MainActor.run {
            self.installStatus = .completed
            self.installProgress = 1.0
        }
    }
    
    /// 解析安装进度
    private func parseInstallProgress(_ output: String) {
        if let range = output.range(of: #"(\d+)%"#, options: .regularExpression) {
            let percentString = output[range].dropLast()
            if let percent = Double(percentString) {
                Task { @MainActor in
                    self.installProgress = percent / 100.0
                }
            }
        }
    }
    
    /// 检查工具是否可用
    /// 优先检查 LibimobiledeviceManager 管理的内置工具，然后检查系统工具
    private func checkToolAvailable(_ tool: String) async -> Bool {
        // 优先检查内置工具
        if tool == "ideviceinstaller" {
            if LibimobiledeviceManager.shared.isToolAvailable(.ideviceinstaller) {
                return true
            }
        }
        
        // 检查系统安装的工具
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        process.arguments = [tool]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }
    
    /// 取消安装
    func cancelInstall() {
        installingProcess?.terminate()
        installingProcess = nil
        
        Task { @MainActor in
            self.installStatus = .idle
            self.installProgress = 0
        }
    }
    
    // ========================================================================
    // MARK: - 替代安装方式
    // ========================================================================
    
    /// 使用 Sideloadly 打开 IPA
    func openInSideloadly(_ ipaURL: URL) {
        let sideloadlyURL = URL(fileURLWithPath: "/Applications/Sideloadly.app")
        
        if FileManager.default.fileExists(atPath: sideloadlyURL.path) {
            let configuration = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open([ipaURL], withApplicationAt: sideloadlyURL, configuration: configuration, completionHandler: nil)
        } else {
            if let url = URL(string: "https://sideloadly.io") {
                NSWorkspace.shared.open(url)
            }
        }
    }
    
    /// 在 Finder 中显示 IPA
    func revealInFinder(_ ipaURL: URL) {
        NSWorkspace.shared.selectFile(ipaURL.path, inFileViewerRootedAtPath: "")
    }
}

// ============================================================================
// MARK: - iOS 设备结构体
// ============================================================================

/// iOS 设备信息结构体
/// 包含 devicectl 和 ideviceinfo 能获取到的所有设备信息
struct iOSDevice: Identifiable, Hashable {
    
    let id = UUID()
    
    // ========================================================================
    // MARK: - 基本信息
    // ========================================================================
    
    /// 设备 UDID（唯一设备标识符）
    /// 注意：当使用 devicectl 扫描时，这可能是 CoreDevice UUID 格式
    let udid: String
    
    /// libimobiledevice 格式的 UDID
    /// 用于 libimobiledevice 工具（ideviceinstaller、ideviceinfo 等）
    /// 如果为空，则表示尚未获取或使用 udid 作为后备
    var libimobiledeviceUDID: String
    
    /// 设备名称（用户自定义的名称）
    let name: String
    
    /// 设备型号（如 iPhone 15 Pro Max）
    let model: String
    
    /// 设备型号标识符（如 iPhone16,2）
    let modelIdentifier: String
    
    /// 设备类型（iPhone / iPad / iPod）
    let deviceType: String
    
    /// 设备类别（Device Class）
    let deviceClass: String
    
    /// 型号编号（Model Number）
    let modelNumber: String
    
    /// 监管型号编号（Regulatory Model Number）
    let regulatoryModelNumber: String
    
    // ========================================================================
    // MARK: - 账户信息
    // ========================================================================
    
    /// Apple 账户（Apple ID）
    let appleAccount: String
    
    /// 电话号码
    let phoneNumber: String
    
    /// 电话号码 2
    let phoneNumber2: String
    
    /// 运营商
    let carrier: String
    
    // ========================================================================
    // MARK: - 系统信息
    // ========================================================================
    
    /// iOS 版本号（如 17.4.1）
    let iosVersion: String
    
    /// 系统构建版本（如 21E236）
    let buildVersion: String
    
    /// 固件版本
    let firmwareVersion: String
    
    /// 基带版本
    let basebandVersion: String
    
    /// 激活状态
    let activationState: String
    
    // ========================================================================
    // MARK: - 硬件信息
    // ========================================================================
    
    /// CPU 架构（如 arm64e）
    let cpuArchitecture: String
    
    /// 硬件型号
    let hardwareModel: String
    
    /// 硬件平台
    let hardwarePlatform: String
    
    /// Chip ID
    let chipID: String
    
    /// Chip Serial Number
    let chipSerialNumber: String
    
    /// Main Logic Board Serial Number
    let mainLogicBoardSerialNumber: String
    
    /// Board ID
    let boardID: String
    
    /// Die ID
    let dieID: String
    
    /// Unique Chip ID
    let uniqueChipID: String
    
    /// 屏幕分辨率
    let screenResolution: String
    
    // ========================================================================
    // MARK: - 存储信息
    // ========================================================================
    
    /// 存储容量（字节）
    let storageCapacity: Int64
    
    /// 可用存储空间（字节）
    let storageAvailable: Int64
    
    /// 已用存储空间（字节）
    let storageUsed: Int64
    
    /// 照片占用空间（字节）
    let storagePhotos: Int64
    
    /// 音频占用空间（字节）
    let storageAudio: Int64
    
    /// 视频占用空间（字节）
    let storageVideo: Int64
    
    /// 应用占用空间（字节）
    let storageApps: Int64
    
    /// 文档与数据占用空间（字节）
    let storageDocuments: Int64
    
    /// 其他占用空间（字节）
    let storageOther: Int64
    
    // ========================================================================
    // MARK: - 电池信息
    // ========================================================================
    
    /// 电池电量百分比（0-100，-1 表示未知）
    let batteryLevel: Int
    
    /// 电池状态
    let batteryState: String
    
    /// 电池当前电量 (mAh)
    let batteryCurrentCapacity: Int
    
    /// 电池设计最大电量 (mAh)
    let batteryDesignCapacity: Int
    
    /// 电池充电周期
    let batteryCycleCount: Int
    
    /// 电池温度 (°C)
    let batteryTemperature: Double
    
    /// 电池即时电流 (mA)
    let batteryInstantAmperage: Int
    
    /// 电池即时电压 (mV)
    let batteryVoltage: Int
    
    /// 电池健康度百分比
    let batteryHealth: Int
    
    // ========================================================================
    // MARK: - 充电器信息
    // ========================================================================
    
    /// 充电器描述
    let chargerDescription: String
    
    /// 充电器功率 (W)
    let chargerWattage: Double
    
    /// 充电器电压 (mV)
    let chargerVoltage: Int
    
    /// 充电器电流 (mA)
    let chargerCurrent: Int
    
    // ========================================================================
    // MARK: - 安全信息
    // ========================================================================
    
    /// 是否开启开发者模式
    let developerModeEnabled: Bool
    
    /// 是否启用密码锁
    let passcodeEnabled: Bool
    
    /// 是否密码锁定
    let passwordLocked: Bool
    
    /// 是否越狱
    let isJailbroken: Bool
    
    /// iCloud Backup Enabled
    let iCloudBackupEnabled: Bool
    
    /// Find My iPhone Enabled
    let findMyiPhoneEnabled: Bool
    
    // ========================================================================
    // MARK: - MDM 信息
    // ========================================================================
    
    /// MDM Enrollment is not Removable
    let mdmEnrollmentNotRemovable: Bool
    
    /// MDM Enrollment is Mandatory
    let mdmEnrollmentMandatory: Bool
    
    /// Supervised by an Organization
    let supervisedByOrganization: Bool
    
    // ========================================================================
    // MARK: - SIM 信息
    // ========================================================================
    
    /// IMEI 1
    let imei1: String
    
    /// IMEI 2
    let imei2: String
    
    /// ICCID 1
    let iccid1: String
    
    /// ICCID 2
    let iccid2: String
    
    /// Mobile Subscriber Country Code
    let mcc: String
    
    /// Mobile Subscriber Network Code
    let mnc: String
    
    /// SIM 状态
    let simStatus: String
    
    /// SIM 1 Is eSIM
    let sim1IsESIM: Bool
    
    /// SIM 2 Is eSIM
    let sim2IsESIM: Bool
    
    // ========================================================================
    // MARK: - 网络信息
    // ========================================================================
    
    /// WiFi MAC 地址
    let wifiAddress: String
    
    /// 蓝牙 MAC 地址
    let bluetoothAddress: String
    
    /// 以太网 MAC 地址
    let ethernetAddress: String
    
    /// USB Device ID
    let usbDeviceID: String
    
    /// USB Product ID
    let usbProductID: String
    
    // ========================================================================
    // MARK: - 连接信息
    // ========================================================================
    
    /// 连接类型
    let connectionType: ConnectionType
    
    /// 配对状态
    let pairingState: String
    
    /// 最后连接时间
    let lastConnectionDate: Date
    
    // ========================================================================
    // MARK: - 其他信息
    // ========================================================================
    
    /// 设备颜色
    let deviceColor: String
    
    /// 设备外壳颜色
    let deviceEnclosureColor: String
    
    /// 序列号
    let serialNumber: String
    
    /// ECID
    let ecid: String
    
    /// 语言
    let language: String
    
    /// 区域
    let region: String
    
    /// 时区
    let timeZone: String
    
    // ========================================================================
    // MARK: - 辅助功能
    // ========================================================================
    
    /// VoiceOver
    let voiceOverEnabled: Bool
    
    /// Zoom
    let zoomEnabled: Bool
    
    /// Invert Colors
    let invertColorsEnabled: Bool
    
    /// AssistiveTouch
    let assistiveTouchEnabled: Bool
    
    /// 连接类型枚举
    enum ConnectionType: String {
        case usb = "USB"
        case wifi = "WiFi"
        case unknown = "未知"
    }
    
    // ========================================================================
    // MARK: - 初始化
    // ========================================================================
    
    /// 完整初始化
    init(
        udid: String,
        libimobiledeviceUDID: String = "",
        name: String,
        model: String,
        modelIdentifier: String = "",
        deviceType: String = "iPhone",
        deviceClass: String = "",
        modelNumber: String = "",
        regulatoryModelNumber: String = "",
        appleAccount: String = "",
        phoneNumber: String = "",
        phoneNumber2: String = "",
        carrier: String = "",
        iosVersion: String,
        buildVersion: String = "",
        firmwareVersion: String = "",
        basebandVersion: String = "",
        activationState: String = "",
        cpuArchitecture: String = "",
        hardwareModel: String = "",
        hardwarePlatform: String = "",
        chipID: String = "",
        chipSerialNumber: String = "",
        mainLogicBoardSerialNumber: String = "",
        boardID: String = "",
        dieID: String = "",
        uniqueChipID: String = "",
        screenResolution: String = "",
        storageCapacity: Int64 = 0,
        storageAvailable: Int64 = 0,
        storageUsed: Int64 = 0,
        storagePhotos: Int64 = 0,
        storageAudio: Int64 = 0,
        storageVideo: Int64 = 0,
        storageApps: Int64 = 0,
        storageDocuments: Int64 = 0,
        storageOther: Int64 = 0,
        batteryLevel: Int = -1,
        batteryState: String = "",
        batteryCurrentCapacity: Int = -1,
        batteryDesignCapacity: Int = -1,
        batteryCycleCount: Int = -1,
        batteryTemperature: Double = -999,
        batteryInstantAmperage: Int = 0,
        batteryVoltage: Int = 0,
        batteryHealth: Int = -1,
        chargerDescription: String = "",
        chargerWattage: Double = 0,
        chargerVoltage: Int = 0,
        chargerCurrent: Int = 0,
        developerModeEnabled: Bool = false,
        passcodeEnabled: Bool = false,
        passwordLocked: Bool = false,
        isJailbroken: Bool = false,
        iCloudBackupEnabled: Bool = false,
        findMyiPhoneEnabled: Bool = false,
        mdmEnrollmentNotRemovable: Bool = false,
        mdmEnrollmentMandatory: Bool = false,
        supervisedByOrganization: Bool = false,
        imei1: String = "",
        imei2: String = "",
        iccid1: String = "",
        iccid2: String = "",
        mcc: String = "",
        mnc: String = "",
        simStatus: String = "",
        sim1IsESIM: Bool = false,
        sim2IsESIM: Bool = false,
        wifiAddress: String = "",
        bluetoothAddress: String = "",
        ethernetAddress: String = "",
        usbDeviceID: String = "",
        usbProductID: String = "",
        connectionType: ConnectionType,
        pairingState: String = "paired",
        lastConnectionDate: Date,
        deviceColor: String = "",
        deviceEnclosureColor: String = "",
        serialNumber: String = "",
        ecid: String = "",
        language: String = "",
        region: String = "",
        timeZone: String = "",
        voiceOverEnabled: Bool = false,
        zoomEnabled: Bool = false,
        invertColorsEnabled: Bool = false,
        assistiveTouchEnabled: Bool = false
    ) {
        self.udid = udid
        self.libimobiledeviceUDID = libimobiledeviceUDID.isEmpty ? udid : libimobiledeviceUDID
        self.name = name
        self.model = model
        self.modelIdentifier = modelIdentifier
        self.deviceType = deviceType
        self.deviceClass = deviceClass
        self.modelNumber = modelNumber
        self.regulatoryModelNumber = regulatoryModelNumber
        self.appleAccount = appleAccount
        self.phoneNumber = phoneNumber
        self.phoneNumber2 = phoneNumber2
        self.carrier = carrier
        self.iosVersion = iosVersion
        self.buildVersion = buildVersion
        self.firmwareVersion = firmwareVersion
        self.basebandVersion = basebandVersion
        self.activationState = activationState
        self.cpuArchitecture = cpuArchitecture
        self.hardwareModel = hardwareModel
        self.hardwarePlatform = hardwarePlatform
        self.chipID = chipID
        self.chipSerialNumber = chipSerialNumber
        self.mainLogicBoardSerialNumber = mainLogicBoardSerialNumber
        self.boardID = boardID
        self.dieID = dieID
        self.uniqueChipID = uniqueChipID
        self.screenResolution = screenResolution
        self.storageCapacity = storageCapacity
        self.storageAvailable = storageAvailable
        self.storageUsed = storageUsed
        self.storagePhotos = storagePhotos
        self.storageAudio = storageAudio
        self.storageVideo = storageVideo
        self.storageApps = storageApps
        self.storageDocuments = storageDocuments
        self.storageOther = storageOther
        self.batteryLevel = batteryLevel
        self.batteryState = batteryState
        self.batteryCurrentCapacity = batteryCurrentCapacity
        self.batteryDesignCapacity = batteryDesignCapacity
        self.batteryCycleCount = batteryCycleCount
        self.batteryTemperature = batteryTemperature
        self.batteryInstantAmperage = batteryInstantAmperage
        self.batteryVoltage = batteryVoltage
        self.batteryHealth = batteryHealth
        self.chargerDescription = chargerDescription
        self.chargerWattage = chargerWattage
        self.chargerVoltage = chargerVoltage
        self.chargerCurrent = chargerCurrent
        self.developerModeEnabled = developerModeEnabled
        self.passcodeEnabled = passcodeEnabled
        self.passwordLocked = passwordLocked
        self.isJailbroken = isJailbroken
        self.iCloudBackupEnabled = iCloudBackupEnabled
        self.findMyiPhoneEnabled = findMyiPhoneEnabled
        self.mdmEnrollmentNotRemovable = mdmEnrollmentNotRemovable
        self.mdmEnrollmentMandatory = mdmEnrollmentMandatory
        self.supervisedByOrganization = supervisedByOrganization
        self.imei1 = imei1
        self.imei2 = imei2
        self.iccid1 = iccid1
        self.iccid2 = iccid2
        self.mcc = mcc
        self.mnc = mnc
        self.simStatus = simStatus
        self.sim1IsESIM = sim1IsESIM
        self.sim2IsESIM = sim2IsESIM
        self.wifiAddress = wifiAddress
        self.bluetoothAddress = bluetoothAddress
        self.ethernetAddress = ethernetAddress
        self.usbDeviceID = usbDeviceID
        self.usbProductID = usbProductID
        self.connectionType = connectionType
        self.pairingState = pairingState
        self.lastConnectionDate = lastConnectionDate
        self.deviceColor = deviceColor
        self.deviceEnclosureColor = deviceEnclosureColor
        self.serialNumber = serialNumber
        self.ecid = ecid
        self.language = language
        self.region = region
        self.timeZone = timeZone
        self.voiceOverEnabled = voiceOverEnabled
        self.zoomEnabled = zoomEnabled
        self.invertColorsEnabled = invertColorsEnabled
        self.assistiveTouchEnabled = assistiveTouchEnabled
    }
    
    // ========================================================================
    // MARK: - 计算属性
    // ========================================================================
    
    /// 显示名称
    var displayName: String {
        "\(name) (\(model))"
    }
    
    /// iOS 版本简短格式
    var iosVersionShort: String {
        "iOS \(iosVersion)"
    }
    
    /// 完整系统版本（含构建号）
    var fullSystemVersion: String {
        if buildVersion.isEmpty {
            return "iOS \(iosVersion)"
        }
        return "iOS \(iosVersion) (\(buildVersion))"
    }
    
    /// 格式化的存储容量
    var formattedStorageCapacity: String {
        if storageCapacity <= 0 { return "未知" }
        return ByteCountFormatter.string(fromByteCount: storageCapacity, countStyle: .file)
    }
    
    /// 格式化的可用存储空间
    var formattedStorageAvailable: String {
        if storageAvailable <= 0 { return "未知" }
        return ByteCountFormatter.string(fromByteCount: storageAvailable, countStyle: .file)
    }
    
    /// 格式化的已用存储空间
    var formattedStorageUsed: String {
        if storageUsed <= 0 { return "未知" }
        return ByteCountFormatter.string(fromByteCount: storageUsed, countStyle: .file)
    }
    
    /// 存储使用百分比
    var storageUsedPercentage: Double {
        guard storageCapacity > 0 else { return 0 }
        let used = storageCapacity - storageAvailable
        return Double(used) / Double(storageCapacity)
    }
    
    /// 格式化的电池电量
    var formattedBatteryLevel: String {
        if batteryLevel < 0 { return "未知" }
        return "\(batteryLevel)%"
    }
    
    /// 格式化的电池健康度
    var formattedBatteryHealth: String {
        if batteryHealth < 0 { return "未知" }
        return "\(batteryHealth)%"
    }
    
    /// 格式化的电池温度
    var formattedBatteryTemperature: String {
        if batteryTemperature < -100 { return "未知" }
        return String(format: "%.1f°C", batteryTemperature)
    }
    
    /// 格式化的电池充电周期
    var formattedBatteryCycleCount: String {
        if batteryCycleCount < 0 { return "未知" }
        return "\(batteryCycleCount) 次"
    }
    
    /// 电池状态描述
    var batteryStateDescription: String {
        switch batteryState.lowercased() {
        case "charging": return "充电中"
        case "full": return "已充满"
        case "unplugged", "discharging": return "未充电"
        default: return batteryState.isEmpty ? "" : batteryState
        }
    }
    
    /// 格式化的最后连接时间
    var formattedLastConnectionDate: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.locale = Locale(identifier: "zh_CN")
        return formatter.localizedString(for: lastConnectionDate, relativeTo: Date())
    }
    
    /// 型号代码转换为友好名称
    static func modelName(for identifier: String) -> String {
        let models: [String: String] = [
            // iPhone 16 系列
            "iPhone17,1": "iPhone 16 Pro",
            "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus",
            
            // iPhone 15 系列
            "iPhone16,1": "iPhone 15 Pro",
            "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone15,4": "iPhone 15",
            "iPhone15,5": "iPhone 15 Plus",
            
            // iPhone 14 系列
            "iPhone14,7": "iPhone 14",
            "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro",
            "iPhone15,3": "iPhone 14 Pro Max",
            
            // iPhone 13 系列
            "iPhone14,4": "iPhone 13 mini",
            "iPhone14,5": "iPhone 13",
            "iPhone14,2": "iPhone 13 Pro",
            "iPhone14,3": "iPhone 13 Pro Max",
            
            // iPhone 12 系列
            "iPhone13,1": "iPhone 12 mini",
            "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro",
            "iPhone13,4": "iPhone 12 Pro Max",
            
            // iPhone 11 系列
            "iPhone12,1": "iPhone 11",
            "iPhone12,3": "iPhone 11 Pro",
            "iPhone12,5": "iPhone 11 Pro Max",
            
            // iPhone X 系列
            "iPhone11,2": "iPhone XS",
            "iPhone11,4": "iPhone XS Max",
            "iPhone11,6": "iPhone XS Max",
            "iPhone11,8": "iPhone XR",
            "iPhone10,3": "iPhone X",
            "iPhone10,6": "iPhone X",
            
            // iPhone 8 系列
            "iPhone10,1": "iPhone 8",
            "iPhone10,4": "iPhone 8",
            "iPhone10,2": "iPhone 8 Plus",
            "iPhone10,5": "iPhone 8 Plus",
            
            // iPhone SE 系列
            "iPhone12,8": "iPhone SE (2nd)",
            "iPhone14,6": "iPhone SE (3rd)",
            
            // iPad Pro 系列
            "iPad14,3": "iPad Pro 11 (4th)",
            "iPad14,4": "iPad Pro 11 (4th)",
            "iPad14,5": "iPad Pro 12.9 (6th)",
            "iPad14,6": "iPad Pro 12.9 (6th)",
            "iPad13,4": "iPad Pro 11 (3rd)",
            "iPad13,5": "iPad Pro 11 (3rd)",
            "iPad13,6": "iPad Pro 11 (3rd)",
            "iPad13,7": "iPad Pro 11 (3rd)",
            "iPad13,8": "iPad Pro 12.9 (5th)",
            "iPad13,9": "iPad Pro 12.9 (5th)",
            "iPad13,10": "iPad Pro 12.9 (5th)",
            "iPad13,11": "iPad Pro 12.9 (5th)",
            
            // iPad Air 系列
            "iPad13,16": "iPad Air (5th)",
            "iPad13,17": "iPad Air (5th)",
            "iPad13,1": "iPad Air (4th)",
            "iPad13,2": "iPad Air (4th)",
            
            // iPad mini 系列
            "iPad14,1": "iPad mini (6th)",
            "iPad14,2": "iPad mini (6th)",
        ]
        
        return models[identifier] ?? identifier
    }
}

// ============================================================================
// MARK: - 安装状态枚举
// ============================================================================

/// 安装状态枚举
enum InstallStatus: Equatable {
    case idle
    case preparing
    case installing
    case completed
    case failed(Error)
    
    var description: String {
        switch self {
        case .idle: return "准备就绪"
        case .preparing: return "准备中..."
        case .installing: return "安装中..."
        case .completed: return "安装完成"
        case .failed(let error): return "失败: \(error.localizedDescription)"
        }
    }
    
    static func == (lhs: InstallStatus, rhs: InstallStatus) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle): return true
        case (.preparing, .preparing): return true
        case (.installing, .installing): return true
        case (.completed, .completed): return true
        case (.failed, .failed): return true
        default: return false
        }
    }
}

// ============================================================================
// MARK: - 安装错误枚举
// ============================================================================

/// 安装错误枚举
enum InstallError: LocalizedError {
    case noDeviceConnected
    case deviceNotTrusted
    case noToolAvailable
    case installFailed
    case altServerNotRunning
    case signingFailed
    case xcodeNotInstalled
    
    var errorDescription: String? {
        switch self {
        case .noDeviceConnected:
            return "未检测到设备，请连接 iOS 设备"
        case .deviceNotTrusted:
            return "设备未信任此电脑，请在设备上点击「信任」"
        case .noToolAvailable:
            return "未找到安装工具。请安装 Xcode 或 libimobiledevice"
        case .installFailed:
            return "安装失败"
        case .altServerNotRunning:
            return "AltServer 未运行"
        case .signingFailed:
            return "签名失败"
        case .xcodeNotInstalled:
            return "请先安装 Xcode 以使用设备安装功能"
        }
    }
}

// ============================================================================
// MARK: - Hint 提示信息结构体
// ============================================================================

/// 提示信息结构体
struct Hint: Equatable {
    let message: String
    let color: HintColor
    
    enum HintColor {
        case red
        case orange
        case green
        case blue
    }
}