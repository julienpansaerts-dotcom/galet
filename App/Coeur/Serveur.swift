import Foundation

protocol Serveur {
    func inscrire(nom: String, cle: Data) async throws -> (id: String, secret: String)
    func moi(_ secret: String) async throws -> Moi
    func renommer(_ nom: String, _ secret: String) async throws -> Moi
    func supprimer(_ secret: String) async throws
    func jeton(_ jeton: String?, _ secret: String) async throws
    func inviter(_ secret: String) async throws -> String
    func relier(code: String, _ secret: String) async throws -> Moi
    func rompre(_ proche: String, _ secret: String) async throws -> Moi
    /// Vrai si l'iPhone de l'autre a été réveillé.
    func appeler(_ message: String, vers: String, _ secret: String) async throws -> Bool
    func deposer(_ message: String, _ morceau: Morceau, _ secret: String) async throws
    func ecouter(_ message: String, apres: Int, _ secret: String) async throws -> [Morceau]
    func enAttente(_ secret: String) async throws -> [Recu]
    func effacer(_ message: String, _ secret: String) async throws
}

struct ServeurHTTP: Serveur {
    let hote: String
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 30
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    init(hote: String) { self.hote = hote }

    private func demander(_ methode: String, _ chemin: String, _ secret: String?, corps: Data? = nil) async throws -> Data {
        guard let url = URL(string: "https://\(hote)/functions/v1/galet/\(chemin)") else {
            throw ErreurGalet(message: "Adresse du serveur invalide.")
        }
        var r = URLRequest(url: url)
        r.httpMethod = methode
        r.httpBody = corps
        r.setValue(secret, forHTTPHeaderField: "x-galet")
        let (donnees, reponse): (Data, URLResponse)
        do { (donnees, reponse) = try await session.data(for: r) } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ErreurGalet(message: "Pas de connexion au serveur.")
        }
        let statut = (reponse as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(statut) else {
            struct Erreur: Decodable { var erreur: String }
            let message = (try? JSONDecoder().decode(Erreur.self, from: donnees))?.erreur
            throw ErreurGalet(statut: statut, message: message ?? "Le serveur ne répond pas correctement (\(statut)).")
        }
        return donnees
    }

    private func lire<T: Decodable>(_ methode: String, _ chemin: String, _ secret: String?,
                                    _ corps: [String: Any]? = nil) async throws -> T {
        let envoi = try corps.map { try JSONSerialization.data(withJSONObject: $0) }
        let donnees = try await demander(methode, chemin, secret, corps: envoi)
        do { return try JSONDecoder().decode(T.self, from: donnees) } catch {
            throw ErreurGalet(message: "Réponse du serveur illisible.")
        }
    }

    func inscrire(nom: String, cle: Data) async throws -> (id: String, secret: String) {
        struct R: Decodable { var id, secret: String }
        let r: R = try await lire("POST", "personnes", nil, ["nom": nom, "cle": cle.base64EncodedString()])
        return (r.id, r.secret)
    }
    func moi(_ secret: String) async throws -> Moi { try await lire("GET", "moi", secret) }
    func renommer(_ nom: String, _ secret: String) async throws -> Moi { try await lire("PATCH", "moi", secret, ["nom": nom]) }
    func supprimer(_ secret: String) async throws { _ = try await demander("DELETE", "moi", secret) }

    func jeton(_ jeton: String?, _ secret: String) async throws {
        guard let jeton else {
            _ = try await demander("DELETE", "jeton", secret)
            return
        }
        #if DEBUG
        let test = true
        #else
        let test = false
        #endif
        let corps = try JSONSerialization.data(withJSONObject: ["jeton": jeton, "test": test] as [String: Any])
        _ = try await demander("PUT", "jeton", secret, corps: corps)
    }

    func inviter(_ secret: String) async throws -> String {
        struct R: Decodable { var code: String }
        let r: R = try await lire("POST", "invitations", secret, [:])
        return r.code
    }
    func relier(code: String, _ secret: String) async throws -> Moi { try await lire("POST", "liens", secret, ["code": code]) }
    func rompre(_ proche: String, _ secret: String) async throws -> Moi { try await lire("DELETE", "liens/\(proche)", secret) }

    func appeler(_ message: String, vers: String, _ secret: String) async throws -> Bool {
        struct R: Decodable { var prevenu: Bool }
        let r: R = try await lire("POST", "messages", secret, ["id": message, "vers": vers])
        return r.prevenu
    }
    func deposer(_ message: String, _ m: Morceau, _ secret: String) async throws {
        _ = try await demander("PUT", "messages/\(message)/\(m.rang)\(m.dernier ? "?dernier=1" : "")", secret, corps: m.voix)
    }
    func ecouter(_ message: String, apres: Int, _ secret: String) async throws -> [Morceau] {
        struct R: Decodable { var morceaux: [Morceau] }
        let r: R = try await lire("GET", "messages/\(message)?attente=15\(apres < 0 ? "" : "&apres=\(apres)")", secret)
        return r.morceaux
    }
    func enAttente(_ secret: String) async throws -> [Recu] {
        struct R: Decodable { var messages: [Recu] }
        let r: R = try await lire("GET", "messages", secret)
        return r.messages
    }
    func effacer(_ message: String, _ secret: String) async throws { _ = try await demander("DELETE", "messages/\(message)", secret) }
}
