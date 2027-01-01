import AVFAudio
import Foundation
import Observation
import PushToTalk

/// Le canal « push to talk » d'Apple. Un seul par iPhone, toutes apps confondues.
@MainActor @Observable
final class CanalApple: NSObject, Canal {
    private(set) var actif = false
    /// Apple impose un geste, app ouverte, pour la première activation.
    private(set) var erreur: String?

    @ObservationIgnored var quandSonOuvert: (() -> Void)?
    @ObservationIgnored var quandParoleOuverte: (() -> Void)?
    @ObservationIgnored var quandParoleFinie: (() -> Void)?
    @ObservationIgnored var quandParoleRefusee: ((String) -> Void)?
    @ObservationIgnored var quandRecu: ((Recu) -> Void)?
    @ObservationIgnored var quandJeton: ((String) -> Void)?
    @ObservationIgnored var noter: (String) -> Void = { _ in }

    @ObservationIgnored private var gestionnaire: PTChannelManager?
    @ObservationIgnored private var sonOuvert = false
    @ObservationIgnored private var aAnnoncer: String?
    @ObservationIgnored private var arretDemande = false

    nonisolated static let identifiant = UUID(uuidString: "6A1E7000-6A1E-4A1E-8A1E-6A1E76A1E701")!
    nonisolated static var fiche: PTChannelDescriptor { PTChannelDescriptor(name: "Galet", image: nil) }

    /// Dès le lancement : c'est aussi par là qu'iOS réveille l'app pour un message.
    func demarrer() async {
        do {
            try SonApple.preparer()
            let g = try await PTChannelManager.channelManager(delegate: self, restorationDelegate: self)
            gestionnaire = g
            actif = g.activeChannelUUID != nil
            noter("Lancement, talkie \(actif ? "actif" : "inactif")")
        } catch {
            erreur = "Le talkie n'est pas disponible sur cet appareil."
            noter("Push to talk indisponible : \(error.localizedDescription)")
        }
    }

    func activer() {
        erreur = nil
        gestionnaire?.requestJoinChannel(channelUUID: Self.identifiant, descriptor: Self.fiche)
    }

    func desactiver() { gestionnaire?.leaveChannel(channelUUID: Self.identifiant) }

    func commencerParole() {
        arretDemande = false
        gestionnaire?.requestBeginTransmitting(channelUUID: Self.identifiant)
    }

    func arreterParole() {
        arretDemande = true
        gestionnaire?.stopTransmitting(channelUUID: Self.identifiant)
    }

    func annoncer(_ nom: String) {
        aAnnoncer = nom
        gestionnaire?.setActiveRemoteParticipant(PTParticipant(name: nom, image: nil),
                                                 channelUUID: Self.identifiant) { [weak self] erreur in
            guard let erreur else { return }
            Task { @MainActor in self?.noter("Annonce refusée : \(erreur.localizedDescription)") }
        }
    }

    func sonPret() async -> Bool {
        for _ in 0..<50 where !sonOuvert { try? await Task.sleep(for: .milliseconds(100)) }
        return sonOuvert
    }

    func finirReception() {
        guard aAnnoncer != nil else { return }
        aAnnoncer = nil
        gestionnaire?.setActiveRemoteParticipant(nil, channelUUID: Self.identifiant) { _ in }
    }

    nonisolated private func ici(_ travail: @escaping @MainActor (CanalApple) -> Void) {
        Task { @MainActor in travail(self) }
    }
}

extension CanalApple: PTChannelManagerDelegate, PTChannelRestorationDelegate {
    nonisolated func channelDescriptor(restoredChannelUUID channelUUID: UUID) -> PTChannelDescriptor { Self.fiche }

    nonisolated func channelManager(_ channelManager: PTChannelManager, didJoinChannel channelUUID: UUID,
                                    reason: PTChannelJoinReason) {
        ici { $0.actif = true; $0.noter("Talkie activé") }
    }

    nonisolated func channelManager(_ channelManager: PTChannelManager, didLeaveChannel channelUUID: UUID,
                                    reason: PTChannelLeaveReason) {
        ici { $0.actif = false; $0.noter("Talkie coupé (raison \(reason.rawValue))") }
    }

    nonisolated func channelManager(_ channelManager: PTChannelManager, failedToJoinChannel channelUUID: UUID,
                                    error: any Error) {
        ici {
            $0.actif = false
            $0.erreur = "iOS a refusé d'activer le talkie. Une autre app de talkie-walkie est peut-être déjà active."
            $0.noter("Activation refusée : \(error.localizedDescription)")
        }
    }

    nonisolated func channelManager(_ channelManager: PTChannelManager, receivedEphemeralPushToken pushToken: Data) {
        let jeton = pushToken.map { String(format: "%02x", $0) }.joined()
        ici { $0.quandJeton?(jeton) }
    }

    nonisolated func incomingPushResult(channelManager: PTChannelManager, channelUUID: UUID,
                                        pushPayload: [String: Any]) -> PTPushResult {
        // Apple impose d'annoncer quelqu'un à chaque réveil.
        let nom = pushPayload["nom"] as? String ?? "Galet"
        if let id = pushPayload["message"] as? String, let de = pushPayload["de"] as? String {
            ici { $0.aAnnoncer = nom; $0.quandRecu?(Recu(id: id, de: de)) }
        }
        return .activeRemoteParticipant(PTParticipant(name: nom, image: nil))
    }

    nonisolated func channelManager(_ channelManager: PTChannelManager, channelUUID: UUID,
                                    didBeginTransmittingFrom source: PTChannelTransmitRequestSource) {
        ici { $0.arretDemande = false; $0.quandParoleOuverte?() }
    }

    nonisolated func channelManager(_ channelManager: PTChannelManager, channelUUID: UUID,
                                    didEndTransmittingFrom source: PTChannelTransmitRequestSource) {
        // Seulement si ce n'est pas nous : sinon une nouvelle parole, ouverte juste après, serait coupée.
        ici { if !$0.arretDemande { $0.quandParoleFinie?() } }
    }

    nonisolated func channelManager(_ channelManager: PTChannelManager, failedToBeginTransmittingInChannel channelUUID: UUID,
                                    error: any Error) {
        ici { $0.quandParoleRefusee?("iOS a refusé d'ouvrir le micro : \(error.localizedDescription)") }
    }

    nonisolated func channelManager(_ channelManager: PTChannelManager, didActivate audioSession: AVAudioSession) {
        ici { $0.sonOuvert = true; $0.quandSonOuvert?() }
    }

    nonisolated func channelManager(_ channelManager: PTChannelManager, didDeactivate audioSession: AVAudioSession) {
        ici { $0.sonOuvert = false }
    }
}
