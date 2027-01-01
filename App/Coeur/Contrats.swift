import Foundation

// Ce dont la logique a besoin, sans savoir comment c'est fait : les tests branchent des remplaçants.

@MainActor protocol Bracelet: AnyObject {
    var connecte: Bool { get }
    var boules: Int { get }
    var ecouteurSorti: Bool { get }
    var quandEvenement: ((EvenementBracelet) -> Void)? { get set }
    func sonner(_ boule: Int)
    func taire()
    func vibrer(_ fois: Int)
}

/// Le canal « push to talk » d'Apple : il prête le micro et le haut-parleur, même app fermée.
@MainActor protocol Canal: AnyObject {
    var actif: Bool { get }
    var quandSonOuvert: (() -> Void)? { get set }
    /// La parole a été ouverte, par nous ou depuis l'écran verrouillé.
    var quandParoleOuverte: (() -> Void)? { get set }
    var quandParoleFinie: (() -> Void)? { get set }
    var quandParoleRefusee: ((String) -> Void)? { get set }
    var quandRecu: ((Recu) -> Void)? { get set }
    var quandJeton: ((String) -> Void)? { get set }
    func commencerParole()
    func arreterParole()
    func annoncer(_ nom: String)
    func sonPret() async -> Bool
    func finirReception()
}

@MainActor protocol Son: AnyObject {
    /// Un écouteur ou un casque est relié : la voix ne sortira pas devant tout le monde.
    var casque: Bool { get }
    func enregistrer() throws -> AsyncStream<[Int16]>
    func arreterEnregistrement()
    /// Vrai si tout a été entendu.
    func jouer(_ voix: AsyncStream<[Int16]>) async -> Bool
    func arreterLecture()
}

protocol Memoire: AnyObject {
    var compte: Compte? { get set }
    /// Qui est sur chaque boule : numéro de boule → identifiant du proche.
    var boules: [Int: String] { get set }
    var moi: Moi? { get set }
}
