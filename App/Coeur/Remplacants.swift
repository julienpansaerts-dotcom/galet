import CryptoKit
import Foundation

// Des remplaçants en mémoire : pour les tests, et pour la démonstration (argument « -demo »).

@MainActor final class FauxBracelet: Bracelet {
    var connecte = true, boules = 3, ecouteurSorti = false
    var quandEvenement: ((EvenementBracelet) -> Void)?
    private(set) var ordres: [String] = []
    func sonner(_ boule: Int) { ordres.append("sonner \(boule)") }
    func taire() { ordres.append("taire") }
    func vibrer(_ fois: Int) { ordres.append("vibrer \(fois)") }
    func faire(_ e: EvenementBracelet) {
        if e == .sorti { ecouteurSorti = true }
        if e == .range { ecouteurSorti = false }
        quandEvenement?(e)
    }
}

@MainActor final class FauxCanal: Canal {
    var actif = true
    var quandSonOuvert: (() -> Void)?
    var quandParoleOuverte: (() -> Void)?
    var quandParoleFinie: (() -> Void)?
    var quandParoleRefusee: ((String) -> Void)?
    var quandRecu: ((Recu) -> Void)?
    var quandJeton: ((String) -> Void)?
    var refuse = false
    private(set) var journal: [String] = []
    func commencerParole() {
        journal.append("parole")
        Task { refuse ? quandParoleRefusee?("micro pris") : quandSonOuvert?() }
    }
    func arreterParole() { journal.append("fin") }
    func annoncer(_ nom: String) { journal.append("annonce \(nom)") }
    func sonPret() async -> Bool { true }
    func finirReception() {}
}

@MainActor final class FauxSon: Son {
    var casque = false
    private(set) var entendu: [[Int16]] = []
    private var suite: AsyncStream<[Int16]>.Continuation?
    private var stop = false
    func enregistrer() throws -> AsyncStream<[Int16]> {
        let (flux, suite) = AsyncStream.makeStream(of: [Int16].self)
        self.suite = suite
        return flux
    }
    func dire(_ bloc: [Int16]) { suite?.yield(bloc) }
    func arreterEnregistrement() { suite?.finish(); suite = nil }
    func jouer(_ voix: AsyncStream<[Int16]>) async -> Bool {
        stop = false
        for await bloc in voix {
            if stop { return false }
            entendu.append(bloc)
        }
        return !stop
    }
    func arreterLecture() { stop = true }
}

final class FausseMemoire: Memoire {
    var compte: Compte?
    var boules: [Int: String] = [:]
    var moi: Moi?
}

/// Un serveur complet en mémoire, que plusieurs « iPhone » peuvent partager.
actor FauxServeur: Serveur {
    private struct Personne { var nom: String; var cle: Data; var secret: String; var proches: [String] = [] }
    private struct Message { var de: String; var vers: String; var morceaux: [Morceau] = [] }
    private var personnes: [String: Personne] = [:]
    private var codes: [String: String] = [:]
    private var messages: [String: Message] = [:]
    private var joignables: Set<String> = []
    private(set) var appels: [Recu] = []

    var nombreDeMessages: Int { messages.count }
    func morceaux(_ id: String) -> [Morceau] { messages[id]?.morceaux ?? [] }
    func rendreJoignable(_ id: String) { joignables.insert(id) }

    private func qui(_ secret: String) throws -> String {
        guard let p = personnes.first(where: { $0.value.secret == secret }) else {
            throw ErreurGalet(statut: 401, message: "Compte inconnu.")
        }
        return p.key
    }
    private func fiche(_ id: String) -> Moi {
        let p = personnes[id]!
        return Moi(id: id, nom: p.nom, proches: p.proches.compactMap { a in
            personnes[a].map { Proche(id: a, nom: $0.nom, cle: $0.cle) }
        })
    }

    func inscrire(nom: String, cle: Data) throws -> (id: String, secret: String) {
        let id = UUID().uuidString.lowercased(), secret = UUID().uuidString
        personnes[id] = Personne(nom: nom, cle: cle, secret: secret)
        return (id, secret)
    }
    func moi(_ secret: String) throws -> Moi { fiche(try qui(secret)) }
    func renommer(_ nom: String, _ secret: String) throws -> Moi {
        let id = try qui(secret)
        personnes[id]?.nom = nom
        return fiche(id)
    }
    func supprimer(_ secret: String) throws { personnes[try qui(secret)] = nil }
    func jeton(_ jeton: String?, _ secret: String) throws {
        let id = try qui(secret)
        if jeton == nil { joignables.remove(id) } else { joignables.insert(id) }
    }
    func inviter(_ secret: String) throws -> String {
        let code = "GALET\(codes.count + 100)"
        codes[code] = try qui(secret)
        return code
    }
    func relier(code: String, _ secret: String) throws -> Moi {
        let id = try qui(secret)
        guard let autre = codes.removeValue(forKey: code) else {
            throw ErreurGalet(statut: 404, message: "Ce code n'existe pas ou n'est plus valable.")
        }
        personnes[id]?.proches.append(autre)
        personnes[autre]?.proches.append(id)
        return fiche(id)
    }
    func rompre(_ proche: String, _ secret: String) throws -> Moi {
        let id = try qui(secret)
        personnes[id]?.proches.removeAll { $0 == proche }
        personnes[proche]?.proches.removeAll { $0 == id }
        return fiche(id)
    }
    func appeler(_ message: String, vers: String, _ secret: String) throws -> Bool {
        let id = try qui(secret)
        messages[message] = Message(de: id, vers: vers)
        appels.append(Recu(id: message, de: id))
        return joignables.contains(vers)
    }
    func deposer(_ message: String, _ morceau: Morceau, _ secret: String) throws {
        guard messages[message]?.de == (try qui(secret)) else { throw ErreurGalet(statut: 404, message: "Message introuvable.") }
        messages[message]?.morceaux.append(morceau)
    }
    func ecouter(_ message: String, apres: Int, _ secret: String) async throws -> [Morceau] {
        let id = try qui(secret)
        for _ in 0..<50 {
            guard let m = messages[message], m.vers == id else { throw ErreurGalet(statut: 404, message: "Message introuvable.") }
            let suite = m.morceaux.filter { $0.rang > apres }
            if !suite.isEmpty { return suite }
            try await Task.sleep(for: .milliseconds(10))
        }
        return []
    }
    func enAttente(_ secret: String) throws -> [Recu] {
        let id = try qui(secret)
        return messages.filter { $0.value.vers == id }.map { Recu(id: $0.key, de: $0.value.de) }
    }
    func effacer(_ message: String, _ secret: String) { messages[message] = nil }
}
