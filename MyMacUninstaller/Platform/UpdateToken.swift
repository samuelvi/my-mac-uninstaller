import Foundation
import Security

enum UpdateToken {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "org.mymacuninstaller.app.updates",
         kSecAttrAccount as String: "samuelvi/my-mac-uninstaller"]
    }

    static func read() throws -> String {
        var request = query
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound {
            throw Problem(tr("Save your GitHub read token in Settings first.",
                             "Guarda primero el token de lectura de GitHub en Ajustes."))
        }
        try check(status)
        guard let data = result as? Data, let token = String(data: data, encoding: .utf8) else {
            throw Problem(tr("Invalid GitHub token.", "Token de GitHub no válido."))
        }
        return token
    }

    static func save(_ token: String) throws {
        let values = [kSecValueData as String: Data(token.utf8)]
        let status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = Data(token.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else {
            throw Problem(tr("Keychain error", "Error del llavero") + ": \(status)")
        }
    }
}
