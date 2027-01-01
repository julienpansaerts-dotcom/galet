import CryptoKit
import Foundation
import Observation

/// Le chef d'orchestre : relie les boules, le canal d'Apple, le son et le serveur.
@MainActor @Observable
final class Galet {
    enum Activite: Equatable {
        case repos
        case appelle(Proche), parle(Proche), sonne(Proche), ecoute(Proche)

        var proche: Proche? {
            switch self {
            case .repos: nil
            case .appelle(let p), .parle(let p), .sonne(let p), .ecoute(let p): p
            }
        }
    }

    struct Delais {
        /// Le temps de porter l'écouteur à l'oreille avant que la voix commence.
        var oreille = Duration.seconds(2)
        var sonnerie = Duration.seconds(60)
        var parole = Duration.seconds(60)
        var reessai = Duration.milliseconds(400)
    }

    private(set) var compte: Compte?
    private(set) var moi: Moi?
    private(set) var boules: [Int: String]
    private(set) var activite = Activite.repos
    /// Les messages que je n'ai pas encore écoutés.
    private(set) var attente: [Recu] = []
    var avis: String?
    private(set) var journal: [String] = []

    @ObservationIgnored let serveur: Serveur
    @ObservationIgnored let bracelet: Bracelet
    @ObservationIgnored let canal: Canal
    @ObservationIgnored let son: Son
    @ObservationIgnored private let memoire: Memoire
    @ObservationIgnored private let delais: Delais
    /// Demande à iOS un peu de temps pour finir un envoi app fermée ; rend la fonction qui termine.
    @ObservationIgnored var gagnerDuTemps: () -> (() -> Void) = { {} }
    @ObservationIgnored var quandManque: ((Proche) -> Void)?

    private final class Emission {
        let id = UUID().uuidString.lowercased()
        let proche: Proche
        var annonce: Task<Bool, Error>?
        var ouverte = false
        init(_ proche: Proche) { self.proche = proche }
    }
    @ObservationIgnored private var emission: Emission?
    @ObservationIgnored private var dernierProche: String?

    private enum Reponse { case sorti, refus, silence }
    @ObservationIgnored private var file: [Recu] = []
    @ObservationIgnored private var fileEnCours = false
    @ObservationIgnored private var question: CheckedContinuation<Reponse, Never>?
    @ObservationIgnored private var jeton: String?

    init(serveur: Serveur, bracelet: Bracelet, canal: Canal, son: Son, memoire: Memoire, delais: Delais = Delais()) {
        self.serveur = serveur
        self.bracelet = bracelet
        self.canal = canal
        self.son = son
        self.memoire = memoire
        self.delais = delais
        compte = memoire.compte
        moi = memoire.moi
        boules = memoire.boules
        bracelet.quandEvenement = { [weak self] in self?.recevoir($0) }
        canal.quandSonOuvert = { [weak self] in self?.sonOuvert() }
        canal.quandParoleOuverte = { [weak self] in self?.paroleOuverte() }
        canal.quandParoleFinie = { [weak self] in self?.finirParole() }
        canal.quandParoleRefusee = { [weak self] in self?.paroleRefusee($0) }
        canal.quandRecu = { [weak self] in self?.annoncer($0) }
        canal.quandJeton = { [weak self] in self?.nouveauJeton($0) }
    }

    var proches: [Proche] { moi?.proches ?? [] }
    func proche(_ id: String?) -> Proche? { proches.first { $0.id == id } }
    func proche(boule: Int) -> Proche? { proche(boules[boule]) }
    func boule(de proche: Proche) -> Int? { boules.filter { $0.value == proche.id }.keys.min() }

    func noter(_ texte: String) {
        journal = Array((["\(Date.now.formatted(date: .omitted, time: .standard))  \(texte)"] + journal).prefix(60))
    }

    // MARK: - Compte et proches

    private func essayer(_ travail: () async throws -> Void) async -> Bool {
        do {
            try await travail()
            return true
        } catch {
            if (error as? ErreurGalet)?.statut == 401 { oublier() }
            avis = error.localizedDescription
            return false
        }
    }

    private func garder(_ nouveau: Moi) {
        moi = nouveau
        memoire.moi = nouveau
        // Une personne partie libère sa boule.
        let restantes = boules.filter { b in nouveau.proches.contains { $0.id == b.value } }
        if restantes != boules { boules = restantes; memoire.boules = restantes }
    }

    func inscrire(nom: String) async -> Bool {
        await essayer {
            let cle = Curve25519.KeyAgreement.PrivateKey()
            let (id, secret) = try await serveur.inscrire(nom: nom, cle: cle.publicKey.rawRepresentation)
            let c = Compte(id: id, secret: secret, clePrivee: cle.rawRepresentation)
            memoire.compte = c
            compte = c
            garder(Moi(id: id, nom: nom, proches: []))
            if let jeton { nouveauJeton(jeton) }
        }
    }

    func rafraichir() async {
        guard let compte else { return }
        _ = await essayer {
            garder(try await serveur.moi(compte.secret))
            let recus = try await serveur.enAttente(compte.secret)
            attente = recus.filter { r in !file.contains { $0.id == r.id } && enLecture != r.id }
        }
    }

    func inviter() async -> String? {
        guard let compte else { return nil }
        var code: String?
        _ = await essayer { code = try await serveur.inviter(compte.secret) }
        return code
    }

    func relier(code: String) async -> Bool {
        guard let compte else { return false }
        let avant = Set(proches.map(\.id))
        return await essayer {
            garder(try await serveur.relier(code: code, compte.secret))
            // Première boule libre : la personne est joignable tout de suite.
            if let nouveau = proches.first(where: { !avant.contains($0.id) }),
               let libre = (1...bracelet.boules).first(where: { boules[$0] == nil }) {
                attribuer(nouveau, boule: libre)
            }
        }
    }

    func rompre(_ proche: Proche) async {
        guard let compte else { return }
        _ = await essayer { garder(try await serveur.rompre(proche.id, compte.secret)) }
        attente.removeAll { $0.de == proche.id }
    }

    func renommer(_ nom: String) async -> Bool {
        guard let compte else { return false }
        return await essayer { garder(try await serveur.renommer(nom, compte.secret)) }
    }

    func supprimerCompte() async {
        guard let compte else { return }
        if await essayer({ try await serveur.supprimer(compte.secret) }) { oublier() }
    }

    private func oublier() {
        compte = nil
        moi = nil
        boules = [:]
        attente = []
        memoire.compte = nil
        memoire.moi = nil
        memoire.boules = [:]
    }

    func attribuer(_ proche: Proche?, boule: Int) {
        // Une personne n'est que sur une boule.
        boules = boules.filter { $0.key != boule && $0.value != proche?.id }
        if let proche { boules[boule] = proche.id }
        memoire.boules = boules
    }

    private func nouveauJeton(_ nouveau: String) {
        jeton = nouveau
        guard let compte else { return }
        Task {
            for essai in 0..<4 {
                do {
                    try await serveur.jeton(nouveau, compte.secret)
                    noter("Serveur prévenu : joignable")
                    return
                } catch {
                    if essai == 3 { noter("Serveur pas prévenu : \(error.localizedDescription)") }
                    try? await Task.sleep(for: delais.reessai * (essai + 1) * 3)
                }
            }
        }
    }

    // MARK: - Bracelet

    private func recevoir(_ evenement: EvenementBracelet) {
        noter("Bracelet : \(evenement)")
        switch evenement {
        case .paroleDebut(let boule):
            guard let proche = proche(boule: boule) else {
                bracelet.vibrer(3)
                avis = "Personne n'est encore sur la boule \(boule)."
                return
            }
            parler(a: proche)
        case .paroleFin:
            finirParole()
        case .sorti:
            if question != nil { repondre(.sorti) } else { ecouterAttente() }
        case .range:
            son.arreterLecture()
        case .refus:
            repondre(.refus)
        }
    }

    // MARK: - Parler

    /// Appelée directement par l'événement Bluetooth : Apple n'accepte d'ouvrir le micro, app fermée, qu'à ce moment-là.
    func parler(a proche: Proche, dejaOuverte: Bool = false) {
        guard emission == nil, let compte else { return }
        guard canal.actif else {
            bracelet.vibrer(3)
            avis = "Active d'abord le talkie."
            return
        }
        interrompreReception()
        let e = Emission(proche)
        emission = e
        dernierProche = proche.id
        activite = .appelle(proche)
        if !dejaOuverte { canal.commencerParole() }
        // Son bracelet vibre dès maintenant, pendant que je parle.
        e.annonce = Task { try await serveur.appeler(e.id, vers: proche.id, compte.secret) }
    }

    private func paroleOuverte() {
        if emission == nil {
            // Bouton « Parler » de l'écran verrouillé : il ne dit pas à qui, on reprend la dernière personne.
            guard let p = proche(dernierProche) ?? (proches.count == 1 ? proches[0] : nil) else {
                canal.arreterParole()
                return
            }
            parler(a: p, dejaOuverte: true)
        }
        // Le son a pu rester ouvert depuis une écoute : iOS ne le signale alors pas une deuxième fois.
        let e = emission
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            if let e, e === emission, !e.ouverte, await canal.sonPret() { sonOuvert() }
        }
    }

    private func sonOuvert() {
        guard let e = emission, !e.ouverte, let compte else { return }
        do {
            let flux = try son.enregistrer()
            e.ouverte = true
            activite = .parle(e.proche)
            noter("Micro ouvert vers \(e.proche.nom)")
            Task { await transmettre(e, flux, compte) }
            Task {
                try? await Task.sleep(for: delais.parole)
                if e === emission { finirParole() }
            }
        } catch {
            paroleRefusee("Le micro ne s'ouvre pas : \(error.localizedDescription)")
        }
    }

    func finirParole() {
        guard let e = emission else { return }
        emission = nil
        activite = .repos
        canal.arreterParole()
        son.arreterEnregistrement()
        if !e.ouverte { annuler(e) }
    }

    private func paroleRefusee(_ raison: String) {
        noter("Parole refusée : \(raison)")
        guard let e = emission else { return }
        finirParole()
        if e.ouverte { return }
        bracelet.vibrer(3)
        avis = raison
    }

    private func annuler(_ e: Emission) {
        guard let compte else { return }
        let fini = gagnerDuTemps()
        Task {
            _ = try? await e.annonce?.value
            try? await serveur.effacer(e.id, compte.secret)
            fini()
        }
    }

    private func transmettre(_ e: Emission, _ flux: AsyncStream<[Int16]>, _ compte: Compte) async {
        let fini = gagnerDuTemps()
        defer { fini() }
        do {
            let secret = try Secret(mienne: compte.clePrivee, sienne: e.proche.cle, message: e.id)
            let prevenu = try await e.annonce?.value ?? false
            if !prevenu {
                bracelet.vibrer(3)
                avis = "\(e.proche.nom) n'est pas joignable. Ton message l'attendra 24 h."
            }
            // On garde toujours un bloc d'avance, pour pouvoir marquer le dernier.
            var rang = 0, precedent: [Int16]?
            for await bloc in flux {
                if let precedent {
                    try await deposer(precedent, rang, false, e, secret, compte)
                    rang += 1
                }
                precedent = bloc
            }
            guard let precedent else {
                annuler(e)
                return
            }
            try await deposer(precedent, rang, true, e, secret, compte)
            noter("Message envoyé à \(e.proche.nom)")
        } catch {
            noter("Envoi raté : \(error.localizedDescription)")
            if e === emission { finirParole() }
            bracelet.vibrer(3)
            avis = error.localizedDescription
        }
    }

    private func deposer(_ bloc: [Int16], _ rang: Int, _ dernier: Bool, _ e: Emission, _ secret: Secret,
                         _ compte: Compte) async throws {
        let voix = try secret.fermer(Voix.compresser(bloc), rang: rang, dernier: dernier)
        let morceau = Morceau(rang: rang, dernier: dernier, voix: voix)
        for essai in 0..<3 {
            do { return try await serveur.deposer(e.id, morceau, compte.secret) } catch {
                let statut = (error as? ErreurGalet)?.statut ?? 0
                if essai == 2 || (400..<500).contains(statut) { throw error }
                try await Task.sleep(for: delais.reessai * (essai + 1))
            }
        }
    }

    // MARK: - Écouter

    @ObservationIgnored private var enLecture: String?

    private func annoncer(_ recu: Recu) {
        guard enLecture != recu.id, !file.contains(where: { $0.id == recu.id }) else { return }
        noter("Message annoncé")
        attente.removeAll { $0.id == recu.id }
        file.append(recu)
        viderLaFile()
    }

    /// L'écouteur vient de sortir, ou on a touché « Écouter » : on joue ce qui attendait.
    func ecouterAttente() {
        guard !attente.isEmpty, canal.actif, emission == nil else { return }
        file += attente
        attente = []
        viderLaFile(force: true)
    }

    private func viderLaFile(force: Bool = false) {
        guard !fileEnCours else { return }
        fileEnCours = true
        Task {
            while !file.isEmpty {
                let recu = file.removeFirst()
                enLecture = recu.id
                let entendu = await traiter(recu, force: force)
                enLecture = nil
                if !entendu, !attente.contains(recu) { attente.append(recu) }
            }
            fileEnCours = false
            if emission == nil {
                canal.finirReception()
                activite = .repos
            }
        }
    }

    /// Vrai si le message n'a plus besoin d'être gardé.
    private func traiter(_ recu: Recu, force: Bool) async -> Bool {
        guard emission == nil, let compte else { return false }
        if proche(recu.de) == nil { await rafraichir() }
        guard let p = proche(recu.de) else { return true }
        canal.annoncer(p.nom)
        guard await pretAEcouter(p, force: force) else {
            quandManque?(p)
            return false
        }
        guard await canal.sonPret() else {
            noter("iOS n'a pas ouvert le son")
            quandManque?(p)
            return false
        }
        activite = .ecoute(p)
        noter("Écoute de \(p.nom)")
        do {
            let secret = try Secret(mienne: compte.clePrivee, sienne: p.cle, message: recu.id)
            let source = Source(serveur: serveur, compte: compte, message: recu.id, secret: secret)
            let tout = await son.jouer(source.flux())
            if let erreur = source.erreur {
                noter("Message incomplet : \(erreur.localizedDescription)")
                // Effacé ou annulé entre-temps : plus rien à garder.
                return (erreur as? ErreurGalet)?.statut == 404
            }
            guard tout else { return false }
            try? await serveur.effacer(recu.id, compte.secret)
            return true
        } catch {
            noter("Message illisible : \(error.localizedDescription)")
            return true
        }
    }

    /// Fait vibrer le bracelet jusqu'à ce que l'écouteur sorte.
    private func pretAEcouter(_ p: Proche, force: Bool) async -> Bool {
        if force { 
            if bracelet.connecte { try? await Task.sleep(for: delais.oreille) }
            return emission == nil
        }
        guard bracelet.connecte else { return son.casque }
        bracelet.sonner(boule(de: p) ?? 1)
        if bracelet.ecouteurSorti { return true }
        activite = .sonne(p)
        noter("Le bracelet vibre pour \(p.nom)")
        let limite = Task {
            try? await Task.sleep(for: delais.sonnerie)
            if !Task.isCancelled { repondre(.silence) }
        }
        let reponse = await withCheckedContinuation { question = $0 }
        limite.cancel()
        bracelet.taire()
        guard reponse == .sorti else { return false }
        try? await Task.sleep(for: delais.oreille)
        return bracelet.ecouteurSorti && emission == nil
    }

    private func repondre(_ reponse: Reponse) {
        question?.resume(returning: reponse)
        question = nil
    }

    /// Parler passe avant écouter : les messages en cours sont gardés pour après.
    private func interrompreReception() {
        for r in file where !attente.contains(r) { attente.append(r) }
        file = []
        repondre(.refus)
        son.arreterLecture()
        canal.finirReception()
    }

    /// Va chercher la voix au fur et à mesure que l'autre parle.
    @MainActor private final class Source {
        let serveur: Serveur, compte: Compte, message: String, secret: Secret
        private(set) var erreur: Error?

        init(serveur: Serveur, compte: Compte, message: String, secret: Secret) {
            self.serveur = serveur
            self.compte = compte
            self.message = message
            self.secret = secret
        }

        func flux() -> AsyncStream<[Int16]> {
            AsyncStream { suite in
                let tache = Task { @MainActor in
                    await lire(suite)
                    suite.finish()
                }
                suite.onTermination = { fin in if case .cancelled = fin { tache.cancel() } }
            }
        }

        private func lire(_ suite: AsyncStream<[Int16]>.Continuation) async {
            var dernierRang = -1, vides = 0, rates = 0
            while !Task.isCancelled {
                do {
                    let morceaux = try await serveur.ecouter(message, apres: dernierRang, compte.secret)
                    rates = 0
                    vides = morceaux.isEmpty ? vides + 1 : 0
                    // Trente secondes sans rien : l'autre a perdu le réseau, on rend ce qu'on a eu.
                    if vides >= 2 { return }
                    for m in morceaux {
                        guard m.rang == dernierRang + 1, let bloc = Voix.decompresser(try secret.ouvrir(m)) else {
                            throw ErreurGalet(statut: 404, message: "Morceau de voix abîmé.")
                        }
                        suite.yield(bloc)
                        dernierRang = m.rang
                        if m.dernier { return }
                    }
                } catch {
                    rates += 1
                    let statut = (error as? ErreurGalet)?.statut ?? 0
                    if rates >= 3 || (400..<500).contains(statut) || !(error is ErreurGalet) {
                        erreur = error
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
        }
    }
}
