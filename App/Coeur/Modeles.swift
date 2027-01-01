import Foundation

/// Mon identité. Gardée dans le trousseau de l'iPhone.
struct Compte: Codable, Equatable {
    var id: String
    var secret: String
    var clePrivee: Data
}

struct Proche: Codable, Equatable, Identifiable {
    var id: String
    var nom: String
    var cle: Data
}

struct Moi: Codable, Equatable {
    var id: String
    var nom: String
    var proches: [Proche]
}

/// Un message annoncé par le serveur, pas encore écouté.
struct Recu: Codable, Equatable, Identifiable {
    var id: String
    var de: String
}

struct Morceau: Codable, Equatable {
    var rang: Int
    var dernier: Bool
    var voix: Data
}

struct ErreurGalet: LocalizedError, Equatable {
    var statut = 0
    var message: String
    var errorDescription: String? { message }
}
