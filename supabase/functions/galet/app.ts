// Le serveur de Galet : qui connaît qui, et la voix en transit. Il ne peut pas l'écouter, elle est chiffrée.
import type { Sql } from "npm:postgres@3.4.5";

export type Appel = { jeton: string; test: boolean; de: string; nom: string; message: string };
/** Réveille l'iPhone. `perime` : Apple ne connaît plus ce jeton. */
export type Reveil = (appel: Appel) => Promise<"envoye" | "perime" | "echec">;

class Refus extends Error {
  constructor(readonly statut: number, message: string) {
    super(message);
  }
}

const ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"; // sans I, L, O, 0 ni 1 : le code se dicte
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const json = (corps: unknown, status = 200) => Response.json(corps, { status });
const hasard = (n: number) => crypto.getRandomValues(new Uint8Array(n));
const b64 = (o: Uint8Array) => btoa(String.fromCharCode(...o));
const empreinte = async (secret: string) =>
  new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(secret)));

function uuid(valeur: unknown): string {
  if (typeof valeur !== "string" || !UUID.test(valeur)) throw new Refus(400, "Identifiant invalide.");
  return valeur.toLowerCase();
}
function texte(valeur: unknown, max: number): string {
  const t = typeof valeur === "string" ? valeur.trim() : "";
  if (!t || [...t].length > max) throw new Refus(400, `Il faut entre 1 et ${max} caractères.`);
  return t;
}
function cle(valeur: unknown): Uint8Array {
  try {
    const o = Uint8Array.from(atob(String(valeur)), (c) => c.charCodeAt(0));
    if (o.length === 32) return o;
  } catch { /* refusé ci-dessous */ }
  throw new Refus(400, "Clé invalide.");
}
function code(): string {
  let c = "";
  while (c.length < 8) for (const o of hasard(16)) if (o < 248 && c.length < 8) c += ALPHABET[o % 31];
  return c;
}
async function corps(req: Request): Promise<Record<string, unknown>> {
  const t = await req.text();
  if (t.length > 4096) throw new Refus(413, "Trop long.");
  try {
    const v = JSON.parse(t);
    if (v && typeof v === "object") return v;
  } catch { /* refusé ci-dessous */ }
  throw new Refus(400, "Message illisible.");
}

export function serveur(sql: Sql, reveiller: Reveil, pause = 400) {
  async function moi(id: string) {
    const [p] = await sql`select id, nom from galet.personnes where id = ${id}`;
    const proches = await sql`
      select p.id, p.nom, encode(p.cle, 'base64') cle from galet.liens l
      join galet.personnes p on p.id = l.b where l.a = ${id} order by p.nom, p.id`;
    return json({ ...p, proches });
  }

  async function qui(req: Request): Promise<{ id: string; nom: string }> {
    const secret = req.headers.get("x-galet") ?? "";
    if (secret.length < 20 || secret.length > 100) throw new Refus(401, "Compte inconnu.");
    const [p] = await sql<{ id: string; nom: string }[]>`
      select id, nom from galet.personnes where empreinte = ${await empreinte(secret)}`;
    if (!p) throw new Refus(401, "Compte inconnu.");
    return p;
  }

  async function inscrire(req: Request) {
    const c = await corps(req);
    const nom = texte(c.nom, 30), publique = cle(c.cle);
    // Garde-fou : l'inscription est ouverte, une boucle malveillante ne doit pas remplir la base.
    const [{ n }] = await sql`select count(*)::int n from galet.personnes where cree > now() - interval '1 day'`;
    if (n >= 200) throw new Refus(429, "Trop d'inscriptions aujourd'hui. Réessaie demain.");
    const secret = b64(hasard(32));
    const [{ id }] = await sql`
      insert into galet.personnes (nom, cle, empreinte) values (${nom}, ${publique}, ${await empreinte(secret)})
      returning id`;
    return json({ id, secret }, 201);
  }

  async function inviter(id: string) {
    const c = code();
    await sql.begin(async (t) => {
      await t`delete from galet.invitations where de = ${id} or expire < now()`;
      await t`insert into galet.invitations (code, de) values (${c}, ${id})`;
    });
    return json({ code: c }, 201);
  }

  async function relier(req: Request, id: string) {
    const c = String((await corps(req)).code ?? "").toUpperCase().replace(/[^A-Z0-9]/g, "");
    await sql.begin(async (t) => {
      const [i] = await t`delete from galet.invitations where code = ${c} and expire > now() and de <> ${id} returning de`;
      if (!i) throw new Refus(404, "Ce code n'existe pas ou n'est plus valable.");
      await t`insert into galet.liens (a, b) values (${id}, ${i.de}), (${i.de}, ${id}) on conflict do nothing`;
    });
    return moi(id);
  }

  async function appeler(req: Request, p: { id: string; nom: string }) {
    const c = await corps(req);
    const message = uuid(c.id), vers = uuid(c.vers);
    await sql`delete from galet.messages where cree < now() - interval '1 day'`;
    const [lien] = await sql`
      select d.jeton, d.jeton_test, (select count(*)::int from galet.messages
        where de = ${p.id} and cree > now() - interval '1 minute') n
      from galet.liens l join galet.personnes d on d.id = l.b where l.a = ${p.id} and l.b = ${vers}`;
    if (!lien) throw new Refus(403, "Cette personne n'est pas dans tes proches.");
    if (lien.n >= 30) throw new Refus(429, "Doucement : trop de messages d'un coup.");
    const cree = await sql`
      insert into galet.messages (id, de, vers) values (${message}, ${p.id}, ${vers}) on conflict do nothing returning id`;
    if (!cree.length) throw new Refus(409, "Message déjà envoyé.");
    let prevenu = false;
    if (lien.jeton) {
      const r = await reveiller({ jeton: lien.jeton, test: lien.jeton_test, de: p.id, nom: p.nom, message });
      prevenu = r === "envoye";
      if (r === "perime") await sql`update galet.personnes set jeton = null where id = ${vers} and jeton = ${lien.jeton}`;
    }
    return json({ prevenu }, 201);
  }

  async function deposer(req: Request, p: string, message: string, rang: number, dernier: boolean) {
    if (!(rang >= 0 && rang < 200)) throw new Refus(400, "Message trop long.");
    if (Number(req.headers.get("content-length") ?? 0) > 16384) throw new Refus(413, "Morceau trop gros.");
    const voix = new Uint8Array(await req.arrayBuffer());
    if (voix.length > 16384) throw new Refus(413, "Morceau trop gros.");
    const [m] = await sql`select 1 from galet.messages where id = ${message} and de = ${p}`;
    if (!m) throw new Refus(404, "Message introuvable.");
    // Un même morceau peut arriver deux fois si le réseau hésite.
    await sql`insert into galet.morceaux (message, rang, dernier, voix) values (${message}, ${rang}, ${dernier}, ${voix})
      on conflict do nothing`;
    return new Response(null, { status: 204 });
  }

  /** Attend la suite si elle n'est pas encore arrivée : la voix sort pendant que l'autre parle. */
  async function ecouter(p: string, message: string, apres: number, attente: number) {
    const fin = Date.now() + Math.min(Math.max(attente, 0), 20) * 1000;
    while (true) {
      const [m] = await sql`select 1 from galet.messages where id = ${message} and vers = ${p}`;
      if (!m) throw new Refus(404, "Message introuvable.");
      const morceaux = await sql`
        select rang, dernier, translate(encode(voix, 'base64'), E'\n', '') voix from galet.morceaux
        where message = ${message} and rang > ${apres} order by rang limit 20`;
      if (morceaux.length || Date.now() >= fin) return json({ morceaux });
      await new Promise((r) => setTimeout(r, pause));
    }
  }

  async function router(req: Request): Promise<Response> {
    const url = new URL(req.url);
    const [, a, b, c] = url.pathname.replace(/^(\/functions\/v1)?\/galet/, "").split("/");
    const route = `${req.method} ${a ?? ""}`;
    if (route === "GET sante") {
      await sql`select 1 from galet.personnes limit 1`;
      return json({ ok: true });
    }
    if (route === "POST personnes") return inscrire(req);

    const p = await qui(req);
    switch (route) {
      case "GET moi":
        return moi(p.id);
      case "PATCH moi":
        await sql`update galet.personnes set nom = ${texte((await corps(req)).nom, 30)} where id = ${p.id}`;
        return moi(p.id);
      case "DELETE moi":
        await sql`delete from galet.personnes where id = ${p.id}`;
        return new Response(null, { status: 204 });
      case "PUT jeton": {
        const d = await corps(req);
        const jeton = texte(d.jeton, 400).toLowerCase();
        if (!/^[0-9a-f]+$/.test(jeton)) throw new Refus(400, "Jeton invalide.");
        await sql`update galet.personnes set jeton = ${jeton}, jeton_test = ${d.test === true} where id = ${p.id}`;
        return new Response(null, { status: 204 });
      }
      case "DELETE jeton":
        await sql`update galet.personnes set jeton = null where id = ${p.id}`;
        return new Response(null, { status: 204 });
      case "POST invitations":
        return inviter(p.id);
      case "POST liens":
        return relier(req, p.id);
      case "DELETE liens": {
        const autre = uuid(b);
        await sql.begin(async (t) => {
          await t`delete from galet.liens where (a = ${p.id} and b = ${autre}) or (a = ${autre} and b = ${p.id})`;
          await t`delete from galet.messages where (de = ${p.id} and vers = ${autre}) or (de = ${autre} and vers = ${p.id})`;
        });
        return moi(p.id);
      }
      case "POST messages":
        return appeler(req, p);
      case "PUT messages":
        return deposer(req, p.id, uuid(b), /^\d{1,3}$/.test(c ?? "") ? Number(c) : -1, url.searchParams.get("dernier") === "1");
      case "GET messages":
        if (b) {
          return ecouter(p.id, uuid(b), /^\d{1,3}$/.test(url.searchParams.get("apres") ?? "") ? Number(url.searchParams.get("apres")) : -1, Number(url.searchParams.get("attente")) || 0);
        }
        return json({
          messages: await sql`select id, de, extract(epoch from now() - cree)::int age from galet.messages
            where vers = ${p.id} and cree > now() - interval '1 day' order by cree limit 100`,
        });
      case "DELETE messages": // écouté par l'un, ou annulé par l'autre
        await sql`delete from galet.messages where id = ${uuid(b)} and (vers = ${p.id} or de = ${p.id})`;
        return new Response(null, { status: 204 });
    }
    throw new Refus(404, "Adresse inconnue.");
  }

  return async (req: Request): Promise<Response> => {
    try {
      return await router(req);
    } catch (e) {
      if (e instanceof Refus) return json({ erreur: e.message }, e.statut);
      console.error(e);
      return json({ erreur: "Le serveur a eu un problème. Réessaie." }, 500);
    }
  };
}
