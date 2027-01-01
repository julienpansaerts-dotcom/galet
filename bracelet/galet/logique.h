// Logique du bracelet, sans rien de matériel : elle se teste sur n'importe quel ordinateur.
#pragma once
#include <stdint.h>

namespace galet {

constexpr uint8_t BOULES = 3;             // à augmenter quand le bracelet en aura plus (8 au maximum)
constexpr uint8_t AUCUNE = 0;
constexpr uint32_t REBOND_MS = 25;
constexpr uint32_t LOGEMENT_MS = 150;     // l'aimant doit être stable avant qu'on y croie
constexpr uint32_t APPUI_LONG_MS = 600;   // évite les appels involontaires
constexpr uint32_t PAROLE_MAX_MS = 60000;
constexpr uint32_t SONNERIE_MAX_MS = 60000;

// Ce que le bracelet annonce au téléphone. Ces valeurs font partie du protocole : ne pas les renuméroter.
enum class Evenement : uint8_t { PAROLE_DEBUT = 1, PAROLE_FIN = 2, ECOUTEUR_SORTI = 3, ECOUTEUR_RANGE = 4, REFUS = 5 };

// Une entrée ne change d'état qu'après être restée stable un certain temps.
class Entree {
public:
  Entree(uint32_t delai, bool depart) : delai_(delai), etat_(depart), brut_(depart) {}
  bool lire(bool brut, uint32_t t) {       // vrai si l'état vient de changer
    if (brut != brut_) { brut_ = brut; depuis_ = t; }
    if (brut_ == etat_ || t - depuis_ < delai_) return false;
    etat_ = brut_;
    return true;
  }
  bool etat() const { return etat_; }
private:
  uint32_t delai_, depuis_ = 0;
  bool etat_, brut_;
};

class Bracelet {
public:
  using Annonce = void (*)(Evenement, uint8_t boule);
  Bracelet(Annonce annonce, bool ecouteurRange) : annonce_(annonce), logement_(LOGEMENT_MS, ecouteurRange) {}

  // À appeler en boucle. `appuis` : un bit par boule, la boule 1 est le bit 0.
  void tour(uint8_t appuis, bool ecouteurRange, uint32_t t) {
    if (logement_.lire(ecouteurRange, t)) {
      if (!logement_.etat()) arreterSonnerie();
      annonce_(logement_.etat() ? Evenement::ECOUTEUR_RANGE : Evenement::ECOUTEUR_SORTI, AUCUNE);
    }
    for (uint8_t i = 0; i < BOULES; i++) {
      if (!boules_[i].lire(appuis >> i & 1, t)) continue;
      if (boules_[i].etat()) enfoncee(i + 1, t); else relachee(i + 1);
    }
    if (tenue_ && !parle_ && t - debutAppui_ >= APPUI_LONG_MS) {
      parle_ = tenue_;
      debutParole_ = t;
      vibrer(1, t);
      annonce_(Evenement::PAROLE_DEBUT, parle_);
    }
    if (parle_ && t - debutParole_ >= PAROLE_MAX_MS) { finirParole(); vibrer(2, t); }
    if (sonne_ && t - debutSonnerie_ >= SONNERIE_MAX_MS) arreterSonnerie();
  }

  // Quelqu'un appelle : vibre jusqu'à ce que l'écouteur sorte. Déjà sorti : simple rappel.
  void sonner(uint8_t boule, uint32_t t) {
    if (boule < 1 || boule > BOULES) return;
    if (!logement_.etat()) { vibrer(2, t); return; }
    if (!sonne_) debutSonnerie_ = t;
    sonne_ = boule;
  }
  void arreterSonnerie() { sonne_ = AUCUNE; }
  void vibrer(uint8_t fois, uint32_t t) { coups_ = fois > 5 ? 5 : fois; debutCoups_ = t; }

  // Le téléphone s'est éloigné : il ne reste personne à qui parler ni à annoncer.
  void deconnecte() { finirParole(); arreterSonnerie(); }

  // Le moteur doit-il tourner maintenant ?
  bool moteur(uint32_t t) {
    if (coups_) {
      uint32_t d = t - debutCoups_;
      if (d < coups_ * 200u) return d % 200 < 90;
      coups_ = 0;
    }
    if (!sonne_ || parle_) return false;
    uint32_t d = (t - debutSonnerie_) % 2000;   // deux longues, puis une pause
    return d < 400 || (d >= 600 && d < 1000);
  }

  uint8_t sonnerie() const { return sonne_; }
  uint8_t parole() const { return parle_; }
  bool ecouteurRange() const { return logement_.etat(); }

private:
  void enfoncee(uint8_t boule, uint32_t t) {
    if (sonne_) {                               // toucher une boule pendant la sonnerie la fait taire
      annonce_(Evenement::REFUS, sonne_);
      arreterSonnerie();
      return;
    }
    if (tenue_) return;                         // une seule personne à la fois
    tenue_ = boule;
    debutAppui_ = t;
  }
  void relachee(uint8_t boule) { if (tenue_ == boule) finirParole(); }
  void finirParole() {
    uint8_t boule = parle_;
    parle_ = tenue_ = AUCUNE;
    if (boule) annonce_(Evenement::PAROLE_FIN, boule);
  }

  Annonce annonce_;
  Entree logement_;
  Entree boules_[8] = {{REBOND_MS, false}, {REBOND_MS, false}, {REBOND_MS, false}, {REBOND_MS, false},
                       {REBOND_MS, false}, {REBOND_MS, false}, {REBOND_MS, false}, {REBOND_MS, false}};
  uint8_t tenue_ = AUCUNE, parle_ = AUCUNE, sonne_ = AUCUNE, coups_ = 0;
  uint32_t debutAppui_ = 0, debutParole_ = 0, debutSonnerie_ = 0, debutCoups_ = 0;
};
static_assert(BOULES >= 1 && BOULES <= 8, "entre 1 et 8 boules");

}  // namespace galet
