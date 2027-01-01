// Réveille l'iPhone par le canal « push to talk » d'Apple.
import type { Reveil } from "./app.ts";

const enc = new TextEncoder();
const b64url = (o: Uint8Array) =>
  btoa(String.fromCharCode(...o)).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");

export type Cle = { equipe: string; id: string; p8: string; app: string };

export function apns(c: Cle, envoyer: typeof fetch = fetch): Reveil {
  let passe: { texte: string; fin: number } | undefined;

  async function laissezPasser(): Promise<string> {
    const t = Math.floor(Date.now() / 1000);
    if (passe && passe.fin > t) return passe.texte;
    const der = Uint8Array.from(atob(c.p8.replace(/-----[^-]+-----|\s/g, "")), (x) => x.charCodeAt(0));
    const cle = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
    const debut = [{ alg: "ES256", kid: c.id }, { iss: c.equipe, iat: t }]
      .map((x) => b64url(enc.encode(JSON.stringify(x)))).join(".");
    const signature = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, cle, enc.encode(debut));
    passe = { texte: `${debut}.${b64url(new Uint8Array(signature))}`, fin: t + 2400 }; // Apple l'accepte une heure
    return passe.texte;
  }

  return async ({ jeton, test, de, nom, message }) => {
    try {
      const r = await envoyer(`https://api.${test ? "sandbox." : ""}push.apple.com/3/device/${jeton}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${await laissezPasser()}`,
          "apns-push-type": "pushtotalk",
          "apns-topic": `${c.app}.voip-ptt`,
          "apns-priority": "10",
          "apns-expiration": "0",
        },
        body: JSON.stringify({ aps: {}, de, nom, message }),
        signal: AbortSignal.timeout(8000),
      });
      if (r.ok) {
        await r.body?.cancel();
        return "envoye";
      }
      const raison = (await r.json().catch(() => ({}))).reason;
      console.error(`APNs ${r.status} ${raison}`);
      return r.status === 410 || raison === "BadDeviceToken" ? "perime" : "echec";
    } catch (e) {
      console.error("APNs injoignable", e);
      return "echec";
    }
  };
}
