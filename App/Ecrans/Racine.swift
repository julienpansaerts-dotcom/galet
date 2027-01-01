import SwiftUI

struct Racine: View {
    @Environment(Appareil.self) private var appareil

    var body: some View {
        @Bindable var galet = appareil.galet
        ZStack {
            Couleurs.fond.ignoresSafeArea()
            if galet.compte == nil { Accueil() } else { MonBracelet() }
        }
        .foregroundStyle(Couleurs.clair)
        .alert("Galet", isPresented: Binding(get: { galet.avis != nil }, set: { if !$0 { galet.avis = nil } })) {
            Button("D'accord") {}
        } message: {
            Text(galet.avis ?? "")
        }
    }
}

struct Accueil: View {
    @Environment(Appareil.self) private var appareil
    @State private var nom = UserDefaults.standard.string(forKey: "prenom") ?? ""
    @State private var occupe = false
    private var propre: String { nom.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer()
            HStack(spacing: 8) { ForEach(1...3, id: \.self) { Marbre(boule: $0, diametre: 68) } }
                .padding(.bottom, 12)
            Text("Galet").font(.system(size: 46, weight: .medium, design: .serif))
            Text("Une boule, une personne. Maintiens-la et parle : son bracelet vibre jusqu'à ce qu'elle mette son écouteur.")
                .font(.title3).foregroundStyle(Couleurs.doux)
            Spacer()
            TextField("Ton prénom", text: $nom, prompt: Text("Ton prénom").foregroundStyle(Couleurs.doux))
                .textContentType(.givenName).submitLabel(.go).onSubmit(continuer)
                .padding(.horizontal, 16).frame(minHeight: 52)
                .background(Couleurs.carte, in: .rect(cornerRadius: 12))
            Button("Commencer", action: continuer).buttonStyle(Plein()).disabled(propre.isEmpty || occupe)
        }
        .padding(24)
    }

    private func continuer() {
        guard !propre.isEmpty, !occupe else { return }
        occupe = true
        Task {
            _ = await appareil.galet.inscrire(nom: String(propre.prefix(30)))
            occupe = false
        }
    }
}
