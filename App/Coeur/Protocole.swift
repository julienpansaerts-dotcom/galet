import Foundation

/// Les messages échangés avec le bracelet : voir docs/PROTOCOLE.md.
enum Protocole {
    static let service = "EEE22279-0001-432B-9769-4EB3735AE2C2"
    static let evenement = "EEE22279-0002-432B-9769-4EB3735AE2C2"
    static let ordre = "EEE22279-0003-432B-9769-4EB3735AE2C2"
    static let etat = "EEE22279-0004-432B-9769-4EB3735AE2C2"

    static func sonner(_ boule: Int) -> Data { Data([1, UInt8(clamping: boule)]) }
    static let taire = Data([2, 0])
    static func vibrer(_ fois: Int) -> Data { Data([3, UInt8(clamping: fois)]) }
}

enum EvenementBracelet: Equatable {
    case paroleDebut(Int), paroleFin(Int), sorti, range, refus(Int)

    init?(_ donnees: Data) {
        let o = [UInt8](donnees)
        guard o.count >= 2 else { return nil }
        let boule = Int(o[1])
        switch o[0] {
        case 1: self = .paroleDebut(boule)
        case 2: self = .paroleFin(boule)
        case 3: self = .sorti
        case 4: self = .range
        case 5: self = .refus(boule)
        default: return nil
        }
    }
}

struct EtatBracelet: Equatable {
    var boules: Int
    var ecouteurSorti: Bool

    init?(_ donnees: Data) {
        let o = [UInt8](donnees)
        guard o.count >= 3, o[0] >= 1, (1...8).contains(o[1]) else { return nil }
        boules = Int(o[1])
        ecouteurSorti = o[2] == 1
    }
}
