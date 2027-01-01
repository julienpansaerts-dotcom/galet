import SwiftUI

enum Couleurs {
    static let fond = Color("Fond")
    static let fonce = Color(red: 0.16, green: 0.03, blue: 0.07)
    static let clair = Color(red: 1, green: 0.95, blue: 0.93)
    static let doux = Color(red: 0.92, green: 0.75, blue: 0.73)
    static let turquoise = Color(red: 0.33, green: 0.80, blue: 0.75)
    static let or = Color(red: 0.91, green: 0.71, blue: 0.33)

    /// Une pierre par boule, pour les reconnaître d'un coup d'œil : lumière, corps.
    static let pierres: [(Color, Color)] = [
        (Color(red: 0.55, green: 0.90, blue: 0.86), Color(red: 0.10, green: 0.56, blue: 0.56)),   // turquoise
        (Color(red: 1.00, green: 0.97, blue: 0.95), Color(red: 0.80, green: 0.70, blue: 0.72)),   // nacre
        (Color(red: 0.96, green: 0.70, blue: 0.32), Color(red: 0.52, green: 0.26, blue: 0.07)),   // œil-de-tigre
        (Color(red: 0.45, green: 0.58, blue: 0.95), Color(red: 0.10, green: 0.20, blue: 0.56)),   // lapis
        (Color(red: 0.97, green: 0.68, blue: 0.76), Color(red: 0.72, green: 0.30, blue: 0.42)),   // quartz rose
        (Color(red: 0.60, green: 0.84, blue: 0.58), Color(red: 0.14, green: 0.42, blue: 0.24)),   // jade
        (Color(red: 0.78, green: 0.62, blue: 0.95), Color(red: 0.34, green: 0.17, blue: 0.56)),   // améthyste
        (Color(red: 0.50, green: 0.50, blue: 0.56), Color(red: 0.08, green: 0.08, blue: 0.11)),   // onyx
    ]
    static func pierre(_ boule: Int) -> (Color, Color) { pierres[(max(boule, 1) - 1) % pierres.count] }
}

struct Perle: View {
    var boule: Int?
    var diametre: CGFloat

    var body: some View {
        let (lumiere, corps) = boule.map(Couleurs.pierre) ?? (Color(white: 0.32), Color(white: 0.05))
        Circle()
            .fill(RadialGradient(colors: [lumiere, corps], center: .init(x: 0.34, y: 0.28),
                                 startRadius: 0, endRadius: diametre * 0.72))
            .overlay(alignment: .topLeading) {
                Ellipse().fill(.white.opacity(0.65)).frame(width: diametre * 0.22, height: diametre * 0.13)
                    .rotationEffect(.degrees(-35)).offset(x: diametre * 0.2, y: diametre * 0.16).blur(radius: 0.6)
            }
            .frame(width: diametre, height: diametre)
            .accessibilityHidden(true)
    }
}

struct Plein: ButtonStyle {
    @Environment(\.isEnabled) private var actif
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(Couleurs.fonce)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Couleurs.clair.opacity(actif ? (configuration.isPressed ? 0.75 : 1) : 0.4), in: .rect(cornerRadius: 12))
    }
}
