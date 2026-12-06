#if !canImport(Darwin)
import Foundation
#if os(Windows)
import WinSDK
#endif

// The Security keychain calls Hanami makes, kept as files in the storage folder. On Windows the
// item data is encrypted for the signed-in user with DPAPI.

public typealias OSStatus = Int32
public typealias CFDictionary = [String: Any]

public nonisolated let errSecSuccess: OSStatus = 0
public nonisolated let errSecItemNotFound: OSStatus = -25300
public nonisolated let errSecDuplicateItem: OSStatus = -25299
public nonisolated let errSecIO: OSStatus = -36

public nonisolated let kSecClass = "class"
public nonisolated let kSecClassGenericPassword = "genp"
public nonisolated let kSecAttrService = "svce"
public nonisolated let kSecAttrAccount = "acct"
public nonisolated let kSecAttrAccessible = "pdmn"
public nonisolated let kSecAttrAccessibleAfterFirstUnlock = "ck"
public nonisolated let kSecValueData = "v_Data"
public nonisolated let kSecReturnData = "r_Data"
public nonisolated let kSecMatchLimit = "m_Limit"
public nonisolated let kSecMatchLimitOne = "m_LimitOne"

nonisolated enum PortableKeychain {

    private static let lock = NSLock()

    private static var folder: URL {
        let url = AppGroup.storageURL.appendingPathComponent("Keychain", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func itemURL(_ query: [String: Any]) -> URL {
        let service = query[kSecAttrService] as? String ?? ""
        let account = query[kSecAttrAccount] as? String ?? ""
        let name = Data("\(service)\u{0}\(account)".utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
        return folder.appendingPathComponent(name)
    }

    static func read(_ query: [String: Any]) -> Data? {
        lock.withLock {
            guard let sealed = try? Data(contentsOf: itemURL(query)) else { return nil }
            return unprotect(sealed)
        }
    }

    static func write(_ data: Data, _ query: [String: Any]) -> Bool {
        lock.withLock {
            guard let sealed = protect(data) else { return false }
            return (try? sealed.write(to: itemURL(query), options: .atomic)) != nil
        }
    }

    static func remove(_ query: [String: Any]) -> Bool {
        lock.withLock {
            (try? FileManager.default.removeItem(at: itemURL(query))) != nil
        }
    }

    #if os(Windows)
    private static func transform(
        _ data: Data,
        _ body: (UnsafeMutablePointer<DATA_BLOB>, UnsafeMutablePointer<DATA_BLOB>) -> Bool
    ) -> Data? {
        var bytes = [UInt8](data)
        return bytes.withUnsafeMutableBufferPointer { buffer in
            var input = DATA_BLOB(cbData: DWORD(buffer.count), pbData: buffer.baseAddress)
            var output = DATA_BLOB()
            guard body(&input, &output), let pointer = output.pbData else { return nil }
            defer { LocalFree(pointer) }
            return Data(bytes: pointer, count: Int(output.cbData))
        }
    }

    private static func protect(_ data: Data) -> Data? {
        transform(data) { input, output in
            CryptProtectData(input, nil, nil, nil, nil, DWORD(CRYPTPROTECT_UI_FORBIDDEN), output)
        }
    }

    private static func unprotect(_ data: Data) -> Data? {
        transform(data) { input, output in
            CryptUnprotectData(input, nil, nil, nil, nil, DWORD(CRYPTPROTECT_UI_FORBIDDEN), output)
        }
    }
    #else
    private static func protect(_ data: Data) -> Data? { data }
    private static func unprotect(_ data: Data) -> Data? { data }
    #endif
}

public nonisolated func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<AnyObject?>?) -> OSStatus {
    guard PortableKeychain.read(attributes) == nil else { return errSecDuplicateItem }
    guard let data = attributes[kSecValueData] as? Data else { return errSecIO }
    return PortableKeychain.write(data, attributes) ? errSecSuccess : errSecIO
}

public nonisolated func SecItemUpdate(_ query: CFDictionary, _ attributes: CFDictionary) -> OSStatus {
    guard PortableKeychain.read(query) != nil else { return errSecItemNotFound }
    guard let data = attributes[kSecValueData] as? Data else { return errSecSuccess }
    return PortableKeychain.write(data, query) ? errSecSuccess : errSecIO
}

public nonisolated func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<AnyObject?>?) -> OSStatus {
    guard let data = PortableKeychain.read(query) else { return errSecItemNotFound }
    result?.pointee = NSData(data: data)
    return errSecSuccess
}

public nonisolated func SecItemDelete(_ query: CFDictionary) -> OSStatus {
    PortableKeychain.remove(query) ? errSecSuccess : errSecItemNotFound
}
#endif
