import AVFAudio
import SwiftUI
import UIKit
import UserNotifications

@main
struct GaletApp: App {
    @UIApplicationDelegateAdaptor(Delegue.self) private var delegue
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Racine()
                .environment(Appareil.partage)
                .preferredColorScheme(.dark)
                .tint(Couleurs.turquoise)
        }
        .onChange(of: phase, initial: true) { _, p in
            if p == .active { Appareil.partage.auPremierPlan() }
        }
    }
}

final class Delegue: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // iOS relance aussi l'app ici, sans écran, pour un message ou une boule touchée.
        Appareil.partage.demarrer()
        return true
    }
}

/// Assemble la logique et le matériel de cet iPhone.
@MainActor @Observable
final class Appareil {
    static let partage = Appareil()

    let galet: Galet
    /// Absents en démonstration.
    let lien: LienBracelet?
    let canal: CanalApple?
    let enDemo: Bool

    private init() {
        let hote = Bundle.main.object(forInfoDictionaryKey: "GaletHote") as? String ?? ""
        enDemo = hote.isEmpty || ProcessInfo.processInfo.arguments.contains("-demo")
        if enDemo {
            lien = nil
            canal = nil
            galet = Galet(serveur: FauxServeur(), bracelet: FauxBracelet(), canal: FauxCanal(), son: FauxSon(),
                          memoire: FausseMemoire())
        } else {
            let lien = LienBracelet(), canal = CanalApple()
            self.lien = lien
            self.canal = canal
            galet = Galet(serveur: ServeurHTTP(hote: hote), bracelet: lien, canal: canal, son: SonApple(),
                          memoire: MemoireIPhone())
        }
        let galet = galet
        lien?.noter = { [weak galet] in galet?.noter($0) }
        canal?.noter = { [weak galet] in galet?.noter($0) }
        galet.gagnerDuTemps = {
            let sursis = Sursis()
            return { sursis.finir() }
        }
        galet.quandManque = { proche in
            guard UIApplication.shared.applicationState != .active else { return }
            let contenu = UNMutableNotificationContent()
            contenu.title = proche.nom
            contenu.body = "T'a laissé un message. Sors l'écouteur pour l'entendre."
            contenu.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: proche.id, content: contenu, trigger: nil))
        }
    }

    var nomEtatBracelet: String {
        guard let lien else { return "Bracelet de démonstration" }
        return switch lien.etat {
        case .aucun: "Aucun bracelet"
        case .cherche: "Recherche du bracelet…"
        case .loin: "Bracelet hors de portée"
        case .connecte: lien.ecouteurSorti ? "Bracelet relié, écouteur sorti" : "Bracelet relié"
        case .bluetoothCoupe: "Bluetooth coupé"
        case .refuse: "Bluetooth refusé dans Réglages"
        }
    }
    var braceletRelie: Bool { lien?.connecte ?? true }
    var talkieActif: Bool { canal?.actif ?? true }

    func demarrer() {
        guard !enDemo else {
            Task { await preparerDemo() }
            return
        }
        lien?.demarrer()
        Task { await canal?.demarrer() }
    }

    func auPremierPlan() {
        guard !enDemo else { return }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        Task { await galet.rafraichir() }
    }

    func activerTalkie() {
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            guard await AVAudioApplication.requestRecordPermission() else {
                galet.avis = "Galet a besoin du micro. Autorise-le dans Réglages › Apps › Galet."
                return
            }
            canal?.activer()
        }
    }

    private func preparerDemo() async {
        guard !ProcessInfo.processInfo.arguments.contains("-accueil") else { return }
        _ = await galet.inscrire(nom: "Julien")
        for (i, nom) in ["Léa", "Maman"].enumerated() {
            let autre = Galet(serveur: galet.serveur, bracelet: FauxBracelet(), canal: FauxCanal(), son: FauxSon(),
                              memoire: FausseMemoire())
            _ = await autre.inscrire(nom: nom)
            autre.canal.quandJeton?("demo")
            if let code = await autre.inviter() { _ = await galet.relier(code: code) }
            if let p = galet.proches.last { galet.attribuer(p, boule: i == 0 ? 3 : 1) }
        }
    }
}

/// Un peu de temps accordé par iOS pour finir un envoi, app fermée.
@MainActor private final class Sursis {
    private var tache = UIBackgroundTaskIdentifier.invalid

    init() {
        tache = UIApplication.shared.beginBackgroundTask { [weak self] in self?.finir() }
    }

    func finir() {
        guard tache != .invalid else { return }
        UIApplication.shared.endBackgroundTask(tache)
        tache = .invalid
    }
}
