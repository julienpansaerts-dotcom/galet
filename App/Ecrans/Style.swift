import SwiftUI

/// Noir, marbre clair, or.
enum Couleurs {
    static let fond = Color("Fond")
    static let carte = Color(red: 0.098, green: 0.092, blue: 0.084)
    static let clair = Color(red: 0.96, green: 0.94, blue: 0.90)
    static let doux = Color(red: 0.72, green: 0.68, blue: 0.61)
    static let or = Color(red: 0.86, green: 0.70, blue: 0.42)
    static let encre = Color(red: 0.13, green: 0.10, blue: 0.06)
    static let metal = LinearGradient(colors: [Color(red: 0.97, green: 0.87, blue: 0.64), Color(red: 0.72, green: 0.52, blue: 0.24),
                                               Color(red: 0.91, green: 0.76, blue: 0.48), Color(red: 0.50, green: 0.34, blue: 0.13)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Une boule de marbre cerclée d'or. Chaque numéro montre un autre morceau de la pierre.
struct Marbre: View {
    var boule: Int
    var diametre: CGFloat

    var body: some View {
        Image("Marbre").resizable().frame(width: diametre * 2, height: diametre * 2)
            .rotationEffect(.degrees(Double(boule) * 74))
            .offset(x: boule.isMultiple(of: 2) ? diametre * 0.28 : -diametre * 0.28, y: diametre * 0.2)
            .frame(width: diametre, height: diametre)
            .overlay {   // le volume : ombre en bas à droite, reflet en haut à gauche
                RadialGradient(stops: [.init(color: .white.opacity(0.35), location: 0), .init(color: .clear, location: 0.38),
                                       .init(color: .black.opacity(0.18), location: 0.72), .init(color: .black.opacity(0.62), location: 1)],
                               center: .init(x: 0.36, y: 0.30), startRadius: 0, endRadius: diametre * 0.78)
            }
            .clipShape(.circle)
            .overlay { Reflet(diametre: diametre) }
            .overlay { Circle().stroke(Couleurs.metal, lineWidth: max(1.5, diametre * 0.03)) }
            .accessibilityHidden(true)
    }
}

/// Une petite perle d'onyx poli.
struct Onyx: View {
    var diametre: CGFloat

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Color(white: 0.36), Color(white: 0.13), Color(white: 0.07)],
                                 center: .init(x: 0.34, y: 0.28), startRadius: 0, endRadius: diametre * 0.72))
            .overlay { Reflet(diametre: diametre) }
            .frame(width: diametre, height: diametre)
            .accessibilityHidden(true)
    }
}

private struct Reflet: View {
    var diametre: CGFloat
    var body: some View {
        Ellipse().fill(.white.opacity(0.7)).frame(width: diametre * 0.2, height: diametre * 0.1)
            .rotationEffect(.degrees(-38)).offset(x: -diametre * 0.2, y: -diametre * 0.28).blur(radius: diametre * 0.02)
    }
}

struct Plein: ButtonStyle {
    @Environment(\.isEnabled) private var actif

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).foregroundStyle(actif ? Couleurs.encre : Couleurs.doux)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                if actif {   // un voile clair au centre, pour que le texte reste net sur les veines
                    Image("Marbre").resizable().scaledToFill().overlay {
                        LinearGradient(stops: [.init(color: .white.opacity(0.1), location: 0), .init(color: .white.opacity(0.9), location: 0.3),
                                               .init(color: .white.opacity(0.9), location: 0.7), .init(color: .white.opacity(0.1), location: 1)],
                                       startPoint: .leading, endPoint: .trailing)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).stroke(Couleurs.metal, lineWidth: 1.5).opacity(actif ? 1 : 0.5) }
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(.rect)
    }
}
