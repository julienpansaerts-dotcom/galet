import CryptoKit
import Foundation

/// La voix : 16 000 échantillons par seconde, compressés quatre fois (ADPCM, une méthode simple et sans délai).
enum Voix {
    static let frequence = 16_000.0
    /// Une demi-seconde par morceau envoyé.
    static let taille = 8_000

    private static let pas: [Int] = [
        7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97,
        107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796,
        876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428,
        4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350,
        22385, 24623, 27086, 29794, 32767,
    ]
    private static let saut = [-1, -1, -1, -1, 2, 4, 6, 8]

    private struct Predicteur {
        var valeur: Int
        var index: Int

        mutating func avancer(_ code: Int) -> Int16 {
            let p = pas[index]
            var ecart = p >> 3
            if code & 4 != 0 { ecart += p }
            if code & 2 != 0 { ecart += p >> 1 }
            if code & 1 != 0 { ecart += p >> 2 }
            valeur = min(32_767, max(-32_768, valeur + (code & 8 != 0 ? -ecart : ecart)))
            index = min(88, max(0, index + saut[code & 7]))
            return Int16(valeur)
        }
    }

    /// Chaque morceau se décode seul : nombre d'échantillons, valeur et pas de départ, puis deux échantillons par octet.
    static func compresser(_ son: [Int16]) -> Data {
        let depart = Int(son.first ?? 0)
        let ecarts = zip(son, son.dropFirst()).prefix(64).map { abs(Int($1) - Int($0)) }
        let index = pas.firstIndex { $0 >= (ecarts.max() ?? 0) } ?? 88
        var p = Predicteur(valeur: depart, index: index)
        var sortie = Data([UInt8(son.count & 255), UInt8(son.count >> 8 & 255),
                           UInt8(depart & 255), UInt8(depart >> 8 & 255), UInt8(index)])
        var octet = 0
        for (i, echantillon) in son.enumerated() {
            var ecart = Int(echantillon) - p.valeur, code = 0, q = pas[p.index]
            if ecart < 0 { code = 8; ecart = -ecart }
            for bit in [4, 2, 1] {
                if ecart >= q { code |= bit; ecart -= q }
                q >>= 1
            }
            _ = p.avancer(code)
            if i.isMultiple(of: 2) { octet = code } else { sortie.append(UInt8(octet | code << 4)) }
        }
        if !son.count.isMultiple(of: 2) { sortie.append(UInt8(octet)) }
        return sortie
    }

    static func decompresser(_ donnees: Data) -> [Int16]? {
        let o = [UInt8](donnees)
        guard o.count >= 5 else { return nil }
        let n = Int(o[0]) | Int(o[1]) << 8
        guard o[4] <= 88, o.count == 5 + (n + 1) / 2 else { return nil }
        let depart = Int16(bitPattern: UInt16(o[2]) | UInt16(o[3]) << 8)
        var p = Predicteur(valeur: Int(depart), index: Int(o[4]))
        var son: [Int16] = []
        son.reserveCapacity(n)
        for i in 0..<n {
            let octet = Int(o[5 + i / 2])
            son.append(p.avancer(i.isMultiple(of: 2) ? octet & 15 : octet >> 4))
        }
        return son
    }
}

/// Le chiffrement de bout en bout : une clé par message, que seuls les deux iPhone peuvent calculer.
struct Secret {
    private let cle: SymmetricKey

    init(mienne: Data, sienne: Data, message: String) throws {
        let privee = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: mienne)
        let publique = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: sienne)
        cle = try privee.sharedSecretFromKeyAgreement(with: publique).hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: Data(message.utf8), sharedInfo: Data("galet-voix-1".utf8), outputByteCount: 32)
    }

    private func nonce(_ rang: Int) throws -> ChaChaPoly.Nonce {
        try ChaChaPoly.Nonce(data: Data([UInt8(rang & 255), UInt8(rang >> 8 & 255)]) + Data(count: 10))
    }

    func fermer(_ voix: Data, rang: Int, dernier: Bool) throws -> Data {
        let boite = try ChaChaPoly.seal(voix, using: cle, nonce: nonce(rang), authenticating: Data([dernier ? 1 : 0]))
        return boite.ciphertext + boite.tag
    }

    func ouvrir(_ morceau: Morceau) throws -> Data {
        guard morceau.voix.count >= 16 else { throw ErreurGalet(message: "Morceau de voix abîmé.") }
        let boite = try ChaChaPoly.SealedBox(nonce: nonce(morceau.rang), ciphertext: morceau.voix.dropLast(16),
                                             tag: morceau.voix.suffix(16))
        return try ChaChaPoly.open(boite, using: cle, authenticating: Data([morceau.dernier ? 1 : 0]))
    }
}
