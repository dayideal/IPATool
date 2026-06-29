//
//  DeviceIdentifier.swift
//  IPATool
//
//  用于获取设备的唯一标识符（MAC 地址）
//

import Foundation

/// 设备标识符管理
/// 用于获取设备的 MAC 地址作为 GUID，这是 Apple 认证所需的
public enum DeviceIdentifier {
    
    /// 获取系统 MAC 地址
    /// - Returns: 12位十六进制字符串（大写，无分隔符）
    /// - Throws: 如果无法获取 MAC 地址
    public static func system() throws -> String {
        #if os(iOS)
        // iOS 7+ 不再允许获取真实的 MAC 地址
        // https://developer.apple.com/library/archive/releasenotes/General/WhatsNewIniOS/Articles/iOS7.html
        throw DeviceIdentifierError.notSupported("iOS 不支持获取 MAC 地址")
        #else
        let MAC_ADDRESS_LENGTH = 6
        let bsds: [String] = ["en0", "en1"]
        var bsd: String = bsds[0]
        
        var length: size_t = 0
        var buffer: [CChar]
        
        var bsdIndex = Int32(if_nametoindex(bsd))
        if bsdIndex == 0 {
            bsd = bsds[1]
            bsdIndex = Int32(if_nametoindex(bsd))
            guard bsdIndex != 0 else {
                throw DeviceIdentifierError.interfaceNotFound("无法获取网络接口")
            }
        }
        
        let bsdData = Data(bsd.utf8)
        var managementInfoBase = [CTL_NET, AF_ROUTE, 0, AF_LINK, NET_RT_IFLIST, bsdIndex]
        
        guard sysctl(&managementInfoBase, 6, nil, &length, nil, 0) >= 0 else {
            throw DeviceIdentifierError.sysctlFailed("无法获取接口信息")
        }
        
        buffer = [CChar](unsafeUninitializedCapacity: length, initializingWith: { buffer, initializedCount in
            for x in 0 ..< length {
                buffer[x] = 0
            }
            initializedCount = length
        })
        
        guard sysctl(&managementInfoBase, 6, &buffer, &length, nil, 0) >= 0 else {
            throw DeviceIdentifierError.sysctlFailed("无法获取接口信息")
        }
        
        let infoData = Data(bytes: buffer, count: length)
        let indexAfterMsghdr = MemoryLayout<if_msghdr>.stride + 1
        
        guard let rangeOfToken = infoData[indexAfterMsghdr...].range(of: bsdData) else {
            throw DeviceIdentifierError.macAddressNotFound("无法找到 MAC 地址")
        }
        
        let lower = rangeOfToken.upperBound
        let upper = lower + MAC_ADDRESS_LENGTH
        
        guard upper <= infoData.count else {
            throw DeviceIdentifierError.macAddressNotFound("MAC 地址数据不完整")
        }
        
        let macAddressData = infoData[lower ..< upper]
        let addressBytes = macAddressData.map { String(format: "%02x", $0) }
        let result = addressBytes.joined().uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
        
        guard !result.isEmpty else {
            throw DeviceIdentifierError.macAddressNotFound("无法获取 MAC 地址")
        }
        
        return result
        #endif
    }
    
    /// 生成随机的设备标识符
    /// 当无法获取真实 MAC 地址时使用
    /// - Returns: 12位随机十六进制字符串（大写）
    public static func random() -> String {
        let chars = [
            "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
            "A", "B", "C", "D", "E", "F",
        ]
        var ans = ""
        while ans.count < 12 {
            ans.append(chars.randomElement()!)
        }
        return ans
    }
    
    /// 获取或创建设备标识符
    /// 优先尝试获取系统 MAC 地址，失败时使用缓存或生成新的随机值
    /// - Returns: 12位十六进制字符串
    public static func getOrCreate() -> String {
        // 尝试从 UserDefaults 获取缓存的值
        let key = "IPATool.DeviceIdentifier"
        if let cached = UserDefaults.standard.string(forKey: key), cached.count == 12 {
            return cached
        }
        
        // 尝试获取系统 MAC 地址
        if let systemMac = try? system() {
            UserDefaults.standard.set(systemMac, forKey: key)
            return systemMac
        }
        
        // 生成随机值并缓存
        let randomId = random()
        UserDefaults.standard.set(randomId, forKey: key)
        return randomId
    }
}

/// 设备标识符错误
enum DeviceIdentifierError: LocalizedError {
    case notSupported(String)
    case interfaceNotFound(String)
    case sysctlFailed(String)
    case macAddressNotFound(String)
    
    var errorDescription: String? {
        switch self {
        case .notSupported(let msg): return msg
        case .interfaceNotFound(let msg): return msg
        case .sysctlFailed(let msg): return msg
        case .macAddressNotFound(let msg): return msg
        }
    }
}