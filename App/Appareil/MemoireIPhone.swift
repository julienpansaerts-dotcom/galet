import Foundation
import Security

/// Le compte dans le trousseau, le reste dans les réglages de l'app.
final class MemoireIPhone: Memoire {
    private let requete: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "galet",
        kSecAttrAccount as String: "compte",
    ]

    init() {
        // Le trousseau survit à la suppression de l'app : une nouvelle installation repart de zéro.
        if !UserDefaults.standard.bool(forKey: "installe") {
            SecItemDelete(requete as CFDictionary)
            UserDefaults.standard.set(true, forKey: "installe")
        }
    }

    var compte: Compte? {
        get {
            var resultat: CFTypeRef?
            let q = requete.merging([kSecReturnData as String: true]) { $1 }
            guard SecItemCopyMatching(q as CFDictionary, &resultat) == errSecSuccess, let d = resultat as? Data else { return nil }
            return try? JSONDecoder().decode(Compte.self, from: d)
        }
        set {
            SecItemDelete(requete as CFDictionary)
            guard let newValue, let d = try? JSONEncoder().encode(newValue) else { return }
            // Lisible iPhone verrouillé, pour qu'un message puisse sortir ; jamais copié ailleurs.
            SecItemAdd(requete.merging([
                kSecValueData as String: d,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ]) { $1 } as CFDictionary, nil)
        }
    }

    var boules: [Int: String] {
        get { lire("boules") ?? [:] }
        set { ecrire(newValue, "boules") }
    }
    var moi: Moi? {
        get { lire("moi") }
        set { ecrire(newValue, "moi") }
    }

    private func lire<T: Decodable>(_ cle: String) -> T? {
        UserDefaults.standard.data(forKey: cle).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private func ecrire<T: Encodable>(_ valeur: T?, _ cle: String) {
        UserDefaults.standard.set(valeur.flatMap { try? JSONEncoder().encode($0) }, forKey: cle)
    }
}
