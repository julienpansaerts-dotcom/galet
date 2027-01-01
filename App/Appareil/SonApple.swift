import AVFAudio
import Foundation

/// Le micro et la lecture. La session audio, elle, est ouverte et fermée par iOS.
@MainActor
final class SonApple: Son {
    private var micro: AVAudioEngine?
    private var suite: AsyncStream<[Int16]>.Continuation?
    private var decoupe: Decoupe?
    private var suivi: (any NSObjectProtocol)?

    private var lecteur: AVAudioPlayerNode?
    private var stop = false

    /// Micro et son de l'écouteur Bluetooth. Sans écouteur, la voix sort à l'oreille, pas sur haut-parleur.
    static func preparer() throws {
        try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.allowBluetoothHFP])
    }

    var casque: Bool {
        let prives: Set<AVAudioSession.Port> = [.bluetoothHFP, .bluetoothA2DP, .bluetoothLE, .headphones]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { prives.contains($0.portType) }
    }

    func enregistrer() throws -> AsyncStream<[Int16]> {
        arreterEnregistrement()
        let (flux, suite) = AsyncStream.makeStream(of: [Int16].self)
        self.suite = suite
        decoupe = Decoupe { suite.yield($0) }
        try ouvrirMicro()
        return flux
    }

    private func ouvrirMicro() throws {
        guard let decoupe else { return }
        let moteur = AVAudioEngine()
        let format = moteur.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw ErreurGalet(message: "aucun micro disponible")
        }
        try decoupe.changer(format)
        moteur.inputNode.installTap(onBus: 0, bufferSize: 2048, format: format) { tampon, _ in decoupe.ajouter(tampon) }
        moteur.prepare()
        try moteur.start()
        micro = moteur
        // Le micro de l'écouteur met un instant à prendre le relais : le format change, on rouvre.
        suivi = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: moteur,
                                                       queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.micro === moteur else { return }
                self.fermerMicro()
                try? self.ouvrirMicro()
            }
        }
    }

    private func fermerMicro() {
        if let suivi { NotificationCenter.default.removeObserver(suivi) }
        suivi = nil
        micro?.inputNode.removeTap(onBus: 0)
        micro?.stop()
        micro = nil
    }

    func arreterEnregistrement() {
        fermerMicro()
        decoupe?.finir()
        decoupe = nil
        suite?.finish()
        suite = nil
    }

    func jouer(_ voix: AsyncStream<[Int16]>) async -> Bool {
        stop = false
        let moteur = AVAudioEngine(), noeud = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Voix.frequence, channels: 1) else { return false }
        moteur.attach(noeud)
        moteur.connect(noeud, to: moteur.mainMixerNode, format: format)
        do { try moteur.start() } catch { return false }
        lecteur = noeud
        noeud.play()
        defer {
            noeud.stop()
            moteur.stop()
            lecteur = nil
        }
        let restants = Compteur()
        for await bloc in voix {
            if stop { return false }
            guard !bloc.isEmpty,
                  let tampon = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(bloc.count)),
                  let sortie = tampon.floatChannelData?[0] else { continue }
            tampon.frameLength = AVAudioFrameCount(bloc.count)
            for (i, e) in bloc.enumerated() { sortie[i] = Float(e) / 32_768 }
            restants.changer(1)
            if !moteur.isRunning {   // l'écouteur a pris le relais pendant la lecture
                try? moteur.start()
                noeud.play()
            }
            noeud.scheduleBuffer(tampon, completionCallbackType: .dataPlayedBack) { _ in restants.changer(-1) }
        }
        // Au plus le temps d'un message entier, si iOS ne rend jamais la main.
        for _ in 0..<1300 where restants.valeur > 0 && !stop { try? await Task.sleep(for: .milliseconds(50)) }
        return !stop
    }

    func arreterLecture() {
        stop = true
        lecteur?.stop()
    }
}

private final class Compteur: @unchecked Sendable {
    private let verrou = NSLock()
    private var n = 0
    var valeur: Int { verrou.withLock { n } }
    func changer(_ de: Int) { verrou.withLock { n += de } }
}

/// Ramène le micro à 16 kHz et découpe en blocs d'une demi-seconde. Appelée depuis le fil audio.
private final class Decoupe: @unchecked Sendable {
    private let verrou = NSLock()
    private let sortie: ([Int16]) -> Void
    private let cible = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: Voix.frequence, channels: 1, interleaved: true)!
    private var convertisseur: AVAudioConverter?
    private var reste: [Int16] = []

    init(sortie: @escaping ([Int16]) -> Void) { self.sortie = sortie }

    func changer(_ format: AVAudioFormat) throws {
        guard let c = AVAudioConverter(from: format, to: cible) else { throw ErreurGalet(message: "format du micro inconnu") }
        verrou.withLock { convertisseur = c }
    }

    func ajouter(_ tampon: AVAudioPCMBuffer) {
        verrou.withLock {
            guard let convertisseur, tampon.format == convertisseur.inputFormat else { return }
            let place = AVAudioFrameCount(Double(tampon.frameLength) * Voix.frequence / tampon.format.sampleRate) + 64
            guard let converti = AVAudioPCMBuffer(pcmFormat: cible, frameCapacity: place) else { return }
            var donne = false
            convertisseur.convert(to: converti, error: nil) { _, etat in
                etat.pointee = donne ? .noDataNow : .haveData
                defer { donne = true }
                return donne ? nil : tampon
            }
            guard let d = converti.int16ChannelData?[0] else { return }
            reste += UnsafeBufferPointer(start: d, count: Int(converti.frameLength))
            while reste.count >= Voix.taille {
                sortie(Array(reste.prefix(Voix.taille)))
                reste.removeFirst(Voix.taille)
            }
        }
    }

    func finir() {
        verrou.withLock {
            if !reste.isEmpty { sortie(reste) }
            reste = []
        }
    }
}
