import SwiftUI

private struct Feuille<Contenu: View>: View {
    @Environment(\.dismiss) private var fermer
    var titre: String
    @ViewBuilder var contenu: Contenu

    var body: some View {
        NavigationStack {
            Form { contenu.listRowBackground(Couleurs.carte) }
                .scrollContentBackground(.hidden).background(Couleurs.fond)
                .navigationTitle(titre).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fermer") { fermer() } } }
        }
        .tint(Couleurs.or)
    }
}

struct ChoixBoule: View {
    @Environment(Appareil.self) private var appareil
    @Environment(\.dismiss) private var fermer
    var boule: Int
    var inviter: () -> Void

    var body: some View {
        let galet = appareil.galet
        Feuille(titre: "Boule \(boule)") {
            Section("Qui est sur cette boule ?") {
                ForEach(galet.proches) { p in
                    Button { galet.attribuer(p, boule: boule); fermer() } label: {
                        HStack {
                            Text(p.nom).foregroundStyle(Couleurs.clair)
                            Spacer()
                            if let b = galet.boule(de: p) {
                                if b == boule { Image(systemName: "checkmark") } else { Text("boule \(b)").foregroundStyle(Couleurs.doux) }
                            }
                        }
                    }
                }
                if galet.boules[boule] != nil {
                    Button("Laisser cette boule libre") { galet.attribuer(nil, boule: boule); fermer() }
                }
                Button("Ajouter une personne", systemImage: "person.badge.plus", action: inviter)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct Invitation: View {
    @Environment(Appareil.self) private var appareil
    @Environment(\.dismiss) private var fermer
    @State private var code: String?
    @State private var saisi = ""
    @State private var occupe = false

    var body: some View {
        Feuille(titre: "Ajouter une personne") {
            Section {
                if let code {
                    let lisible = "\(code.prefix(4)) \(code.dropFirst(4))"
                    Text(lisible).font(.system(size: 34, weight: .semibold, design: .monospaced))
                        .frame(maxWidth: .infinity).textSelection(.enabled)
                    ShareLink("Envoyer le code", item: "Ajoute-moi sur Galet avec ce code : \(lisible)")
                } else {
                    Button("Créer un code") {
                        occupe = true
                        Task { code = await appareil.galet.inviter(); occupe = false }
                    }
                }
            } header: { Text("Inviter") } footer: {
                Text("Le code sert une seule fois, pendant 24 h. Ne le donne qu'à la personne concernée.").foregroundStyle(Couleurs.doux)
            }
            Section("J'ai reçu un code") {
                TextField("ABCD EFGH", text: $saisi).font(.body.monospaced())
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                Button("Ajouter") {
                    occupe = true
                    Task {
                        if await appareil.galet.relier(code: saisi) { fermer() }
                        occupe = false
                    }
                }
                .disabled(saisi.filter { $0.isLetter || $0.isNumber }.count != 8)
            }
        }
        .disabled(occupe)
        .onDisappear { Task { await appareil.galet.rafraichir() } }
    }
}

struct Reglages: View {
    @Environment(Appareil.self) private var appareil
    @State private var nom = ""
    @State private var suppression = false
    @State private var rupture: Proche?

    var body: some View {
        let galet = appareil.galet
        Feuille(titre: "Réglages") {
            Section {
                LabeledContent("État", value: appareil.nomEtatBracelet)
                if let lien = appareil.lien {
                    if lien.etat == .aucun {
                        Button("Jumeler mon bracelet") { lien.chercher() }
                    } else {
                        Button("Le faire vibrer") { lien.vibrer(2) }.disabled(!lien.connecte)
                        Button("Oublier ce bracelet", role: .destructive) { lien.oublier() }
                    }
                }
            } header: { Text("Bracelet") } footer: {
                Text("Si iOS refuse de le rejumeler, oublie aussi « Galet » dans Réglages › Bluetooth.").foregroundStyle(Couleurs.doux)
            }
            Section("Talkie") {
                LabeledContent("État", value: appareil.talkieActif ? "Actif" : "Inactif")
                if let canal = appareil.canal {
                    if canal.actif { Button("Désactiver", role: .destructive) { canal.desactiver() } } else {
                        Button("Activer") { appareil.activerTalkie() }
                    }
                }
            }
            Section("Mes proches") {
                ForEach(galet.proches) { p in
                    LabeledContent(p.nom) {
                        Button("Retirer", role: .destructive) { rupture = p }.buttonStyle(.borderless)
                    }
                }
                if galet.proches.isEmpty { Text("Personne pour l'instant").foregroundStyle(Couleurs.doux) }
            }
            Section("Mon compte") {
                TextField("Prénom", text: $nom).submitLabel(.done).onSubmit {
                    Task { _ = await galet.renommer(nom) }
                }
                Button("Supprimer mon compte", role: .destructive) { suppression = true }
            }
            Section("Journal, pour comprendre un problème") {
                if galet.journal.isEmpty { Text("Rien pour l'instant").foregroundStyle(Couleurs.doux) }
                ForEach(Array(galet.journal.enumerated()), id: \.offset) { Text($1).font(.footnote.monospaced()) }
                ShareLink("Partager le journal", item: galet.journal.joined(separator: "\n"))
            }
        }
        .onAppear { nom = galet.moi?.nom ?? "" }
        .confirmationDialog("Supprimer ton compte ? Tes proches ne pourront plus te joindre.", isPresented: $suppression,
                            titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) { Task { await galet.supprimerCompte() } }
        }
        .confirmationDialog("Retirer \(rupture?.nom ?? "") ?", isPresented: Binding(get: { rupture != nil }, set: { if !$0 { rupture = nil } }),
                            titleVisibility: .visible, presenting: rupture) { p in
            Button("Retirer", role: .destructive) { Task { await galet.rompre(p) } }
        }
    }
}
