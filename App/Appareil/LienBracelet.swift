import CoreBluetooth
import Foundation
import Observation

/// Le bracelet, en Bluetooth. iOS garde la liaison et réveille l'app quand on touche une boule.
@MainActor @Observable
final class LienBracelet: NSObject, Bracelet {
    enum Etat: Equatable { case aucun, cherche, loin, connecte, bluetoothCoupe, refuse }

    private(set) var etat = Etat.aucun
    private(set) var boules = 3
    private(set) var ecouteurSorti = false
    var connecte: Bool { etat == .connecte }

    @ObservationIgnored var quandEvenement: ((EvenementBracelet) -> Void)?
    @ObservationIgnored var noter: (String) -> Void = { _ in }
    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var peripherique: CBPeripheral?
    @ObservationIgnored private var ordre: CBCharacteristic?
    @ObservationIgnored private let service = CBUUID(string: Protocole.service)

    private var connu: UUID? {
        get { UserDefaults.standard.string(forKey: "bracelet").flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "bracelet") }
    }

    /// Au lancement : seulement si un bracelet a déjà été jumelé, pour ne pas demander le Bluetooth trop tôt.
    func demarrer() {
        if connu != nil { ouvrir() }
    }

    func chercher() {
        etat = .cherche
        if let central, central.state == .poweredOn { reprendre() } else { ouvrir() }
    }

    func oublier() {
        connu = nil
        if let peripherique { central?.cancelPeripheralConnection(peripherique) }
        central?.stopScan()
        peripherique = nil
        ordre = nil
        ecouteurSorti = false
        etat = .aucun
    }

    private func ouvrir() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionRestoreIdentifierKey: "galet"])
    }

    private func reprendre() {
        guard let central else { return }
        if let p = peripherique ?? connu.flatMap({ central.retrievePeripherals(withIdentifiers: [$0]).first }) {
            relier(p)
        } else if etat == .cherche {
            central.scanForPeripherals(withServices: [service])
        }
    }

    private func relier(_ p: CBPeripheral) {
        peripherique = p
        p.delegate = self
        if p.state == .connected {
            p.discoverServices([service])
        } else {
            if etat != .cherche { etat = .loin }
            // Sans limite de temps : la liaison se fera quand le bracelet reviendra à portée.
            central?.connect(p)
        }
    }

    func sonner(_ boule: Int) { envoyer(Protocole.sonner(boule)) }
    func taire() { envoyer(Protocole.taire) }
    func vibrer(_ fois: Int) { envoyer(Protocole.vibrer(fois)) }

    private func envoyer(_ donnees: Data) {
        guard let peripherique, let ordre, connecte else { return }
        peripherique.writeValue(donnees, for: ordre, type: .withResponse)
    }

    private func perdu() {
        ordre = nil
        ecouteurSorti = false
        if etat != .aucun { etat = .loin }
    }
}

// La file est « .main » : ces appels arrivent toujours sur le fil principal.
extension LienBracelet: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        if let p = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first {
            peripherique = p
            p.delegate = self
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if etat == .bluetoothCoupe || etat == .refuse { etat = connu == nil ? .cherche : .loin }
            reprendre()
        case .poweredOff:
            perdu()
            etat = .bluetoothCoupe
        case .unauthorized:
            etat = .refuse
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        central.stopScan()
        relier(p)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        p.discoverServices([service])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: (any Error)?) {
        noter("Bracelet injoignable : \(error?.localizedDescription ?? "?")")
        if etat != .aucun { central.connect(p) }
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: (any Error)?) {
        guard p.identifier == peripherique?.identifier else { return }
        perdu()
        noter("Bracelet éloigné")
        quandEvenement?(.paroleFin(0))
        central.connect(p)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let s = p.services?.first(where: { $0.uuid == service }) else { return }
        p.discoverCharacteristics(nil, for: s)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: (any Error)?) {
        for c in s.characteristics ?? [] {
            switch c.uuid {
            case CBUUID(string: Protocole.evenement): p.setNotifyValue(true, for: c)
            case CBUUID(string: Protocole.ordre): ordre = c
            case CBUUID(string: Protocole.etat): p.readValue(for: c)
            default: break
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: (any Error)?) {
        guard let valeur = c.value, error == nil else {
            noter("Lecture du bracelet refusée : \(error?.localizedDescription ?? "?")")
            return
        }
        if c.uuid == CBUUID(string: Protocole.etat), let e = EtatBracelet(valeur) {
            // Cette lecture est chiffrée : si elle aboutit, le jumelage est fait.
            boules = e.boules
            ecouteurSorti = e.ecouteurSorti
            connu = p.identifier
            etat = .connecte
            noter("Bracelet connecté")
        } else if c.uuid == CBUUID(string: Protocole.evenement), let e = EvenementBracelet(valeur) {
            if e == .sorti { ecouteurSorti = true }
            if e == .range { ecouteurSorti = false }
            quandEvenement?(e)
        }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: (any Error)?) {
        if let error { noter("Ordre refusé par le bracelet : \(error.localizedDescription)") }
    }
}
