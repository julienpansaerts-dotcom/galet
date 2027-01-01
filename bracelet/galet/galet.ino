// Galet : programme du bracelet, pour la carte Seeed XIAO nRF52840.
// Branchements : docs/BANC-DESSAI.md. Messages Bluetooth : docs/PROTOCOLE.md.
#include <Adafruit_TinyUSB.h>
#include <bluefruit.h>
#include "logique.h"

using namespace galet;

const uint8_t BROCHE_BOULE[] = {D1, D2, D3};   // bouton entre la broche et GND
const uint8_t BROCHE_LOGEMENT = D0;            // capteur reed entre la broche et GND
const uint8_t BROCHE_MOTEUR = D6;              // entrée « signal » du module vibreur
static_assert(sizeof(BROCHE_BOULE) == BOULES, "une broche par boule");

const uint8_t VERSION = 1;

// eee22279-XXXX-432b-9769-4eb3735ae2c2, écrit à l'envers comme le veut le Bluetooth.
#define GALET_UUID(x) { 0xc2, 0xe2, 0x5a, 0x73, 0xb3, 0x4e, 0x69, 0x97, 0x2b, 0x43, (x) & 0xff, (x) >> 8, 0x79, 0x22, 0xe2, 0xee }
const uint8_t UUID_SERVICE[] = GALET_UUID(0x0001);
const uint8_t UUID_EVENEMENT[] = GALET_UUID(0x0002);
const uint8_t UUID_ORDRE[] = GALET_UUID(0x0003);
const uint8_t UUID_ETAT[] = GALET_UUID(0x0004);

BLEService service(UUID_SERVICE);
BLECharacteristic evenement(UUID_EVENEMENT), ordre(UUID_ORDRE), etat(UUID_ETAT);

Bracelet *bracelet;
uint8_t numero = 0;

// Les fonctions du Bluetooth tournent dans une autre tâche : elles déposent, loop() traite.
struct Ordre { uint8_t type, valeur; };
enum : uint8_t { SONNER = 1, TAIRE = 2, VIBRER = 3, DECONNEXION = 255 };
QueueHandle_t ordres;

bool range() { return digitalRead(BROCHE_LOGEMENT) == LOW; }

void publierEtat() {
  uint8_t e[] = {VERSION, BOULES, (uint8_t)(bracelet->ecouteurRange() ? 0 : 1)};
  etat.write(e, sizeof e);
}

void annoncer(Evenement e, uint8_t boule) {
  const char *noms[] = {"", "parole : debut", "parole : fin", "ecouteur sorti", "ecouteur range", "sonnerie refusee"};
  Serial.printf("%s, boule %u\n", noms[(uint8_t)e], boule);
  uint8_t m[] = {(uint8_t)e, boule, ++numero};
  evenement.notify(m, sizeof m);
}

void ordreRecu(uint16_t, BLECharacteristic *, uint8_t *d, uint16_t n) {
  if (n != 2 || d[0] < SONNER || d[0] > VIBRER) return;
  Ordre o = {d[0], d[1]};
  xQueueSend(ordres, &o, 0);
}

void deconnexion(uint16_t, uint8_t) {
  Ordre o = {DECONNEXION, 0};
  xQueueSend(ordres, &o, 0);
}

void executer(Ordre o) {
  switch (o.type) {
    case SONNER: bracelet->sonner(o.valeur, millis()); break;
    case TAIRE: bracelet->arreterSonnerie(); break;
    case VIBRER: bracelet->vibrer(o.valeur, millis()); break;
    case DECONNEXION: bracelet->deconnecte(); break;
  }
}

// Pour tester sans téléphone, dans le moniteur série : 1, 2 ou 3 fait sonner, 0 fait taire.
void lireClavier() {
  while (Serial.available()) {
    int c = Serial.read();
    if (c == '0') executer({TAIRE, 0});
    else if (c > '0' && c <= '0' + BOULES) executer({SONNER, (uint8_t)(c - '0')});
  }
}

void setup() {
  Serial.begin(115200);
  for (uint8_t b : BROCHE_BOULE) pinMode(b, INPUT_PULLUP);
  pinMode(BROCHE_LOGEMENT, INPUT_PULLUP);
  pinMode(BROCHE_MOTEUR, OUTPUT);
  digitalWrite(BROCHE_MOTEUR, LOW);
  pinMode(LED_BLUE, OUTPUT);
  delay(10);
  static Bracelet b(annoncer, range());
  bracelet = &b;
  ordres = xQueueCreate(8, sizeof(Ordre));

  Bluefruit.autoConnLed(false);
  Bluefruit.begin();
  Bluefruit.setName("Galet");
  Bluefruit.Periph.setDisconnectCallback(deconnexion);

  // Lecture et écriture chiffrées : l'iPhone demande de jumeler le bracelet une première fois.
  service.begin();
  evenement.setProperties(CHR_PROPS_NOTIFY);
  evenement.setPermission(SECMODE_ENC_NO_MITM, SECMODE_NO_ACCESS);
  evenement.setFixedLen(3);
  evenement.begin();
  ordre.setProperties(CHR_PROPS_WRITE);
  ordre.setPermission(SECMODE_NO_ACCESS, SECMODE_ENC_NO_MITM);
  ordre.setMaxLen(2);
  ordre.setWriteCallback(ordreRecu);
  ordre.begin();
  etat.setProperties(CHR_PROPS_READ);
  etat.setPermission(SECMODE_ENC_NO_MITM, SECMODE_NO_ACCESS);
  etat.setFixedLen(3);
  etat.begin();
  publierEtat();

  Bluefruit.Advertising.addFlags(BLE_GAP_ADV_FLAGS_LE_ONLY_GENERAL_DISC_MODE);
  Bluefruit.Advertising.addService(service);
  Bluefruit.ScanResponse.addName();
  Bluefruit.Advertising.restartOnDisconnect(true);
  Bluefruit.Advertising.setInterval(32, 1636);   // 20 ms pendant 30 s, puis environ 1 s pour la batterie
  Bluefruit.Advertising.setFastTimeout(30);
  Bluefruit.Advertising.start(0);
}

void loop() {
  Ordre o;
  while (xQueueReceive(ordres, &o, 0) == pdTRUE) executer(o);
  lireClavier();

  uint8_t appuis = 0;
  for (uint8_t i = 0; i < BOULES; i++) if (digitalRead(BROCHE_BOULE[i]) == LOW) appuis |= 1 << i;
  bool avant = bracelet->ecouteurRange();
  bracelet->tour(appuis, range(), millis());
  if (avant != bracelet->ecouteurRange()) publierEtat();

  digitalWrite(BROCHE_MOTEUR, bracelet->moteur(millis()) ? HIGH : LOW);
  // Les LED de la carte s'allument à l'état bas. Bleu : un téléphone est connecté.
  digitalWrite(LED_BLUE, Bluefruit.connected() ? LOW : HIGH);
  delay(5);
}
