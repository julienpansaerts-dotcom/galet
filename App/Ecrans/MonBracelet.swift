import SwiftUI

struct MonBracelet: View {
    @Environment(Appareil.self) private var appareil
    @State private var choix: Boule?
    @State private var invite = false
    @State private var reglages = false

    private struct Boule: Identifiable { let id: Int }
    private var galet: Galet { appareil.galet }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    etat
                    Dessin(choisir: { choix = Boule(id: $0) })
                        .frame(maxWidth: 360).aspectRatio(1, contentMode: .fit).padding(.horizontal, 8)
                    phrase
                    if !galet.attente.isEmpty { attente }
                    if !appareil.talkieActif { activation }
                    if galet.proches.isEmpty {
                        Button("Ajouter une personne") { invite = true }.buttonStyle(Plein())
                    }
                }
                .padding(20)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Couleurs.fond)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Réglages", systemImage: "gearshape") { reglages = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Ajouter une personne", systemImage: "person.badge.plus") { invite = true }
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
        }
        .foregroundStyle(Couleurs.clair)   // avant les feuilles, pour que leurs actions restent dorées ou rouges
        .sheet(item: $choix) { ChoixBoule(boule: $0.id, inviter: { choix = nil; invite = true }) }
        .sheet(isPresented: $invite) { Invitation() }
        .sheet(isPresented: $reglages) { Reglages() }
        .task { await montrerPourCapture() }
    }

    /// Pour les captures d'écran : « -demo -ecran reglages » ouvre directement cet écran.
    private func montrerPourCapture() async {
        guard appareil.enDemo, let ecran = UserDefaults.standard.string(forKey: "ecran") else { return }
        try? await Task.sleep(for: .seconds(1))
        switch ecran {
        case "choix": choix = Boule(id: 2)
        case "invitation": invite = true
        case "reglages": reglages = true
        case "parole": if let p = galet.proche(boule: 3) { galet.parler(a: p) }
        default: break
        }
    }

    private var etat: some View {
        Button { reglages = true } label: {
            Label(appareil.nomEtatBracelet, systemImage: appareil.braceletRelie ? "checkmark.circle.fill" : "circle.dotted")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(appareil.braceletRelie ? Couleurs.or : Couleurs.doux)
                .frame(minHeight: 44)
        }
    }

    private var phrase: some View {
        VStack(spacing: 4) {
            switch galet.activite {
            case .repos:
                Text("Maintiens une boule pour parler").font(.title3.weight(.semibold))
                Text("Touche-la pour choisir la personne").foregroundStyle(Couleurs.doux)
            case .appelle(let p):
                Text("Ouverture du micro…").font(.title3.weight(.semibold))
                Text("vers \(p.nom)").foregroundStyle(Couleurs.doux)
            case .parle(let p):
                Text("\(p.nom) t'écoute").font(.title3.weight(.semibold))
                Text("Relâche pour terminer").foregroundStyle(Couleurs.doux)
            case .sonne(let p):
                Text("\(p.nom) te parle").font(.title3.weight(.semibold))
                Text("Sors l'écouteur pour l'entendre").foregroundStyle(Couleurs.doux)
            case .ecoute(let p):
                Text("Tu écoutes \(p.nom)").font(.title3.weight(.semibold))
                Text("Range l'écouteur pour arrêter").foregroundStyle(Couleurs.doux)
            }
        }
        .multilineTextAlignment(.center)
        .frame(minHeight: 56)
    }

    private var attente: some View {
        let noms = Set(galet.attente.compactMap { galet.proche($0.de)?.nom }).sorted().formatted(.list(type: .and))
        return VStack(alignment: .leading, spacing: 12) {
            Text(galet.attente.count == 1 ? "1 message de \(noms)" : "\(galet.attente.count) messages de \(noms)").font(.headline)
            Button("Écouter maintenant") { galet.ecouterAttente() }.buttonStyle(Plein()).disabled(!appareil.talkieActif)
        }
        .padding(16).background(Couleurs.carte, in: .rect(cornerRadius: 16))
    }

    private var activation: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Active le talkie").font(.headline)
            Text("Sans lui, les boules ne marchent que sur le papier. iOS affichera un repère Galet en haut de l'écran, et une seule app de talkie-walkie peut être active à la fois.")
                .font(.subheadline).foregroundStyle(Couleurs.doux)
            if let erreur = appareil.canal?.erreur { Text(erreur).font(.subheadline).foregroundStyle(Couleurs.or) }
            Button("Activer") { appareil.activerTalkie() }.buttonStyle(Plein())
        }
        .padding(16).background(Couleurs.carte, in: .rect(cornerRadius: 16))
    }
}

/// Le bracelet vu du dessus. Les boules du bas sont les vraies, celles qui appellent quelqu'un.
private struct Dessin: View {
    @Environment(Appareil.self) private var appareil
    var choisir: (Int) -> Void

    var body: some View {
        let galet = appareil.galet, n = galet.bracelet.boules
        GeometryReader { cadre in
            let cote = cadre.size.width, grande = cote * (n > 4 ? 0.16 : 0.215), petite = cote * 0.088
            let rayon = (cote - grande) / 2, centre = cote / 2
            // Angles depuis le haut ; l'écouteur est en haut, les vraies boules autour du bas.
            let pas = Double(grande / rayon) * 1.13, arc = pas * Double(n)
            let depart = Double.pi + arc / 2 - pas / 2
            let debut = 0.44, fin = Double.pi - arc / 2
            let parCote = max(1, Int((fin - debut) / (Double(petite / rayon) * 1.04)))
            let point = { (a: Double) in CGPoint(x: centre + rayon * sin(a), y: centre - rayon * cos(a)) }

            Circle().stroke(Couleurs.or.opacity(0.7), lineWidth: 2).frame(width: rayon * 2, height: rayon * 2)
                .position(x: centre, y: centre)
            ForEach(0..<parCote, id: \.self) { i in
                let a = debut + (fin - debut) * (Double(i) + 0.5) / Double(parCote)
                Onyx(diametre: petite).position(point(a))
                Onyx(diametre: petite).position(point(-a))
            }
            Logement(sorti: galet.bracelet.ecouteurSorti).frame(width: cote * 0.25, height: cote * 0.25).position(point(0))
            ForEach(1...n, id: \.self) { b in
                BouleVivante(boule: b, diametre: grande, choisir: { choisir(b) })
                    .position(point(depart - pas * Double(b - 1)))
            }
        }
    }
}

/// Le logement doré ; l'écouteur sans tige y est posé, ou non.
private struct Logement: View {
    var sorti: Bool

    var body: some View {
        GeometryReader { cadre in
            let d = cadre.size.width
            ZStack {
                Circle().fill(Couleurs.metal)
                Circle().fill(Couleurs.fond).padding(d * 0.07)
                if sorti {
                    HStack(spacing: d * 0.1) { ForEach(0..<2, id: \.self) { _ in Circle().fill(Couleurs.metal).frame(width: d * 0.07) } }
                } else {
                    Onyx(diametre: d * 0.76)
                    Capsule().fill(Couleurs.metal).frame(width: d * 0.16, height: d * 0.035).offset(y: d * 0.2)
                }
            }
        }
        .accessibilityElement().accessibilityLabel(sorti ? "Écouteur sorti" : "Écouteur rangé")
    }
}

private struct BouleVivante: View {
    @Environment(Appareil.self) private var appareil
    var boule: Int
    var diametre: CGFloat
    var choisir: () -> Void
    @State private var attente: Task<Void, Never>?
    @State private var parle = false

    var body: some View {
        let galet = appareil.galet, proche = galet.proche(boule: boule)
        let vivante = proche != nil && galet.activite.proche == proche
        Marbre(boule: boule, diametre: diametre)
            .overlay {
                Text(proche.map { String($0.nom.prefix(1)) } ?? "+")
                    .font(.system(size: diametre * 0.42, weight: .semibold, design: .serif))
                    .foregroundStyle(Couleurs.encre).shadow(color: .white.opacity(0.9), radius: 3)
            }
            .overlay {
                Circle().stroke(Couleurs.or, lineWidth: 3).padding(-5).opacity(vivante ? 1 : 0)
            }
            .scaleEffect(vivante ? 1.1 : 1)
            .animation(.snappy(duration: 0.2), value: vivante)
            .overlay(alignment: .top) {
                Text(proche?.nom ?? "Boule \(boule)").font(.footnote.weight(.medium)).lineLimit(1)
                    .foregroundStyle(proche == nil ? Couleurs.doux : Couleurs.clair)
                    .frame(width: diametre * 1.3).offset(y: vivante ? -36 : -24)
            }
            .contentShape(.circle)
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in appuyer() }.onEnded { _ in lacher() })
            .sensoryFeedback(.impact, trigger: parle)
            .accessibilityElement().accessibilityAddTraits(.isButton)
            .accessibilityLabel(proche.map { "Boule \(boule), \($0.nom)" } ?? "Boule \(boule), libre")
            .accessibilityAction(named: "Choisir la personne", choisir)
            .accessibilityAction { basculer() }
    }

    // Les mêmes règles que le vrai bracelet : un appui bref choisit, un appui tenu parle.
    private func appuyer() {
        guard attente == nil else { return }
        attente = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let p = appareil.galet.proche(boule: boule) else { return }
            parle = true
            appareil.galet.parler(a: p)
        }
    }

    private func lacher() {
        attente?.cancel()
        attente = nil
        if parle { appareil.galet.finirParole() } else { choisir() }
        parle = false
    }

    private func basculer() {
        let galet = appareil.galet
        if galet.activite != .repos { galet.finirParole() } else if let p = galet.proche(boule: boule) { galet.parler(a: p) } else { choisir() }
    }
}
