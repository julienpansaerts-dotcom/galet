import CryptoKit
import XCTest
@testable import Galet

final class VoixTests: XCTestCase {
    func testLaVoixRessembleALOriginal() throws {
        for n in [0, 1, 2, 7_999, 8_000] {
            let son = (0..<n).map { Int16(9_000 * sin(Double($0) * 0.09) + 3_000 * sin(Double($0) * 0.31)) }
            let donnees = Voix.compresser(son)
            XCTAssertEqual(donnees.count, 5 + (n + 1) / 2)
            let rendu = try XCTUnwrap(Voix.decompresser(donnees))
            XCTAssertEqual(rendu.count, n)
            let bruit = zip(son, rendu).map { pow(Double($0) - Double($1), 2) }.reduce(0, +)
            let signal = son.map { pow(Double($0), 2) }.reduce(0, +)
            if n > 100 { XCTAssertLessThan(bruit, signal / 100) }
        }
        XCTAssertNotNil(Voix.decompresser(Voix.compresser([.max, .min, .max, .min, 0])))
        XCTAssertNil(Voix.decompresser(Data([4, 0, 0, 0, 0])))
        XCTAssertNil(Voix.decompresser(Data([2, 0, 0, 0, 200, 1])))
    }

    func testSeulsLesDeuxPeuventEcouter() throws {
        let a = Curve25519.KeyAgreement.PrivateKey(), b = Curve25519.KeyAgreement.PrivateKey(), c = Curve25519.KeyAgreement.PrivateKey()
        let envoi = try Secret(mienne: a.rawRepresentation, sienne: b.publicKey.rawRepresentation, message: "m")
        let recu = try Secret(mienne: b.rawRepresentation, sienne: a.publicKey.rawRepresentation, message: "m")
        let intrus = try Secret(mienne: c.rawRepresentation, sienne: a.publicKey.rawRepresentation, message: "m")
        let ferme = try envoi.fermer(Data("bonjour".utf8), rang: 300, dernier: true)
        XCTAssertEqual(try recu.ouvrir(Morceau(rang: 300, dernier: true, voix: ferme)), Data("bonjour".utf8))
        XCTAssertThrowsError(try recu.ouvrir(Morceau(rang: 299, dernier: true, voix: ferme)))
        XCTAssertThrowsError(try recu.ouvrir(Morceau(rang: 300, dernier: false, voix: ferme)))
        XCTAssertThrowsError(try intrus.ouvrir(Morceau(rang: 300, dernier: true, voix: ferme)))
    }

    func testMessagesDuBracelet() {
        XCTAssertEqual(EvenementBracelet(Data([1, 3, 9])), .paroleDebut(3))
        XCTAssertEqual(EvenementBracelet(Data([3, 0, 1])), .sorti)
        XCTAssertNil(EvenementBracelet(Data([9, 0, 1])))
        XCTAssertNil(EvenementBracelet(Data()))
        XCTAssertEqual(EtatBracelet(Data([1, 3, 1]))?.ecouteurSorti, true)
        XCTAssertNil(EtatBracelet(Data([1, 0, 1])))
        XCTAssertEqual(Protocole.sonner(3), Data([1, 3]))
    }
}

@MainActor final class ScenarioTests: XCTestCase {
    /// Un iPhone et son bracelet, sans matériel.
    @MainActor final class Poste {
        let bracelet = FauxBracelet(), canal = FauxCanal(), son = FauxSon(), memoire = FausseMemoire()
        let galet: Galet
        init(_ serveur: FauxServeur) {
            galet = Galet(serveur: serveur, bracelet: bracelet, canal: canal, son: son, memoire: memoire,
                          delais: .init(oreille: .milliseconds(10), sonnerie: .milliseconds(400), parole: .seconds(5),
                                        reessai: .milliseconds(5)))
        }
    }

    private let serveur = FauxServeur()
    private var ana: Poste!, ben: Poste!

    override func setUp() async throws {
        ana = Poste(serveur)
        ben = Poste(serveur)
        _ = await ana.galet.inscrire(nom: "Ana")
        _ = await ben.galet.inscrire(nom: "Ben")
        let code = await ana.galet.inviter()
        let relies = await ben.galet.relier(code: try XCTUnwrap(code))
        XCTAssertTrue(relies)
        await ana.galet.rafraichir()
        ana.galet.attribuer(ana.galet.proches[0], boule: 3)
        ana.canal.quandJeton?("aa")
        ben.canal.quandJeton?("bb")
        try await Task.sleep(for: .milliseconds(30))
    }

    private func attendre(_ quoi: String, _ condition: () async -> Bool) async throws {
        for _ in 0..<300 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Jamais arrivé : \(quoi)")
    }

    private let mots: [[Int16]] = [Array(repeating: 1_000, count: 200), Array(repeating: -500, count: 200)]

    /// Ana parle à Ben par la boule 3 ; rend l'annonce que l'iPhone de Ben va recevoir.
    private func anaParle(finir: Bool = true) async throws -> Recu {
        ana.bracelet.faire(.paroleDebut(3))
        try await attendre("micro ouvert") { if case .parle = self.ana.galet.activite { true } else { false } }
        mots.forEach(ana.son.dire)
        if finir { ana.bracelet.faire(.paroleFin(3)) }
        try await attendre("appel") { await !self.serveur.appels.isEmpty }
        let appels = await serveur.appels
        return appels[appels.count - 1]
    }

    func testLaPersonneReliéePrendLaPremiereBoule() {
        XCTAssertEqual(ben.galet.proche(boule: 1)?.nom, "Ana")
        XCTAssertEqual(ana.galet.proche(boule: 3)?.nom, "Ben")
        XCTAssertNil(ana.galet.proche(boule: 1))
    }

    func testLeScenarioComplet() async throws {
        let recu = try await anaParle()
        XCTAssertEqual(ana.galet.activite, .repos)
        ben.canal.quandRecu?(recu)
        try await attendre("vibration") { self.ben.bracelet.ordres.contains("sonner 1") }
        if case .sonne(let p) = ben.galet.activite { XCTAssertEqual(p.nom, "Ana") } else { XCTFail("devrait sonner") }
        XCTAssertTrue(ben.son.entendu.isEmpty, "rien ne sort avant l'écouteur")
        ben.bracelet.faire(.sorti)
        try await attendre("écoute") { self.ben.son.entendu.count == 2 }
        XCTAssertEqual(ben.son.entendu[0].count, 200)
        XCTAssertEqual(Int(ben.son.entendu[0][150]), 1_000, accuracy: 60)
        try await attendre("effacement") { await self.serveur.nombreDeMessages == 0 }
        try await attendre("repos") { self.ben.galet.activite == .repos }
        XCTAssertTrue(ben.galet.attente.isEmpty)
    }

    func testOnEcoutePendantQueLAutreParle() async throws {
        ben.bracelet.ecouteurSorti = true
        let recu = try await anaParle(finir: false)
        ben.canal.quandRecu?(recu)
        try await attendre("début entendu") { self.ben.son.entendu.count == 1 }
        ana.bracelet.faire(.paroleFin(3))
        try await attendre("fin entendue") { self.ben.son.entendu.count == 2 }
    }

    func testSansReponseLeMessageAttendPuisSeJoue() async throws {
        let recu = try await anaParle()
        var manque: String?
        ben.galet.quandManque = { manque = $0.nom }
        ben.canal.quandRecu?(recu)
        try await attendre("gardé") { self.ben.galet.attente == [recu] }
        XCTAssertEqual(manque, "Ana")
        XCTAssertTrue(ben.bracelet.ordres.contains("taire"))
        try await attendre("repos") { self.ben.galet.activite == .repos }
        ben.bracelet.faire(.sorti)
        try await attendre("écoute") { self.ben.son.entendu.count == 2 }
        XCTAssertTrue(ben.galet.attente.isEmpty)
    }

    func testRefuserGardeLeMessage() async throws {
        let recu = try await anaParle()
        ben.canal.quandRecu?(recu)
        try await attendre("vibration") { !self.ben.bracelet.ordres.isEmpty }
        try await Task.sleep(for: .milliseconds(20))
        ben.bracelet.faire(.refus(1))
        try await attendre("gardé") { self.ben.galet.attente == [recu] }
        XCTAssertTrue(ben.son.entendu.isEmpty)
    }

    func testSansBraceletNiCasqueRienNeSort() async throws {
        ben.bracelet.connecte = false
        let recu = try await anaParle()
        ben.canal.quandRecu?(recu)
        try await attendre("gardé") { self.ben.galet.attente == [recu] }
        XCTAssertTrue(ben.son.entendu.isEmpty)
    }

    func testBouleVide() {
        ana.bracelet.faire(.paroleDebut(2))
        XCTAssertEqual(ana.bracelet.ordres, ["vibrer 3"])
        XCTAssertEqual(ana.galet.activite, .repos)
        XCTAssertTrue(ana.canal.journal.isEmpty)
    }

    func testTalkieInactif() {
        ana.canal.actif = false
        ana.bracelet.faire(.paroleDebut(3))
        XCTAssertEqual(ana.bracelet.ordres, ["vibrer 3"])
        XCTAssertNotNil(ana.galet.avis)
    }

    func testMicroRefuse() async throws {
        ana.canal.refuse = true
        ana.bracelet.faire(.paroleDebut(3))
        try await attendre("vibration d'échec") { self.ana.bracelet.ordres == ["vibrer 3"] }
        XCTAssertEqual(ana.galet.activite, .repos)
        try await attendre("annulé") { await self.serveur.nombreDeMessages == 0 }
    }

    func testUnePersonneSurUneSeuleBoule() async {
        let p = ana.galet.proches[0]
        ana.galet.attribuer(p, boule: 1)
        XCTAssertEqual(ana.galet.boules, [1: p.id])
        await ana.galet.rompre(p)
        XCTAssertEqual(ana.galet.boules, [:])
        XCTAssertEqual(ana.memoire.boules, [:])
    }

    func testSupprimerSonCompte() async {
        await ana.galet.supprimerCompte()
        XCTAssertNil(ana.galet.compte)
        XCTAssertNil(ana.memoire.compte)
    }
}
