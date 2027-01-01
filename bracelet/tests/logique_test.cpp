// g++ -std=c++11 -Wall -Wextra -Werror bracelet/tests/logique_test.cpp -o /tmp/t && /tmp/t
#include "../galet/logique.h"
#include <cstdio>
#include <cstdlib>
#include <string>
using namespace galet;

static std::string journal;
static void noter(Evenement e, uint8_t b) { journal += std::to_string((int)e) + ":" + std::to_string(b) + " "; }
static void verifier(bool ok, const char *quoi) {
  if (!ok) { printf("ECHEC : %s (journal : %s)\n", quoi, journal.c_str()); exit(1); }
  printf("ok  %s\n", quoi);
}
struct Banc {
  uint32_t t;
  bool range = true;
  Bracelet b{noter, true};
  explicit Banc(uint32_t depart = 1000) : t(depart) { journal.clear(); }
  int avancer(uint32_t ms, uint8_t appuis = 0) {  // renvoie le temps de vibration
    int v = 0;
    for (uint32_t i = 0; i < ms; i += 5, t += 5) { b.tour(appuis, range, t); if (b.moteur(t)) v += 5; }
    return v;
  }
};

int main() {
  { Banc x; x.avancer(300, 4); x.avancer(200); verifier(journal.empty(), "un appui court n'appelle personne"); }
  { Banc x; x.avancer(1000, 4); verifier(journal == "1:3 ", "maintenir la boule 3 ouvre la parole vers 3");
    x.avancer(100); verifier(journal == "1:3 2:3 ", "la relacher ferme la parole"); }
  { Banc x; for (int i = 0; i < 100; i++) { x.avancer(10, 1); x.avancer(10, 0); } verifier(journal.empty(), "les rebonds sont ignores"); }
  { Banc x; x.avancer(1000, 1); x.avancer(1000, 3); verifier(journal == "1:1 ", "une seule boule a la fois"); }
  { Banc x; x.avancer(62000, 2); verifier(journal == "1:2 2:2 ", "la parole est coupee apres une minute, une seule fois"); }
  { Banc x; x.b.sonner(2, x.t); int v = x.avancer(10000); verifier(v > 3000 && x.b.sonnerie() == 2, "la sonnerie vibre et continue");
    x.range = false; x.avancer(300); verifier(journal == "3:0 " && !x.b.sonnerie(), "sortir l'ecouteur l'arrete");
    verifier(x.avancer(5000) == 0, "plus aucune vibration ensuite"); }
  { Banc x; x.b.sonner(1, x.t); x.avancer(61000); verifier(!x.b.sonnerie(), "elle s'arrete seule apres une minute"); }
  { Banc x; x.b.sonner(2, x.t); x.avancer(1000, 1); x.avancer(100); verifier(journal == "5:2 " && !x.b.sonnerie(), "toucher une boule refuse, sans rappeler personne"); }
  { Banc x; x.range = false; x.avancer(300); journal.clear(); x.b.sonner(1, x.t); int v = x.avancer(3000);
    verifier(!x.b.sonnerie() && v > 100 && v < 300, "ecouteur deja sorti : deux petits coups seulement"); }
  { Banc x; x.b.sonner(0, x.t); x.b.sonner(9, x.t); verifier(!x.b.sonnerie(), "les boules inexistantes sont ignorees"); }
  { Banc x; x.avancer(1000, 1); x.b.deconnecte(); verifier(journal == "1:1 2:1 ", "perdre le telephone ferme la parole");
    x.avancer(2000, 1); verifier(journal == "1:1 2:1 ", "et ne la rouvre pas tant que la boule reste tenue"); }
  { Banc x(0xffffff00u); x.avancer(1000, 4); x.avancer(100); verifier(journal == "1:3 2:3 ", "l'horloge peut repasser par zero (49 jours)"); }
  puts("Tout est bon.");
}
