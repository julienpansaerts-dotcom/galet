import { assert, assertEquals } from "jsr:@std/assert@1.0.13";
import postgres from "npm:postgres@3.4.5";
import { apns } from "./apns.ts";
import { type Appel, type Reveil, serveur } from "./app.ts";

const options = { sanitizeOps: false, sanitizeResources: false };
const sql = postgres(Deno.env.get("DATABASE_URL")!, { max: 4 });
const appels: Appel[] = [];
let reponse: Awaited<ReturnType<Reveil>> = "envoye";
const s = serveur(sql, (a) => (appels.push(a), Promise.resolve(reponse)), 20);

async function req(methode: string, chemin: string, secret?: string, corps?: unknown) {
  const binaire = corps instanceof Uint8Array;
  const r = await s(new Request(`https://x/galet/${chemin}`, {
    method: methode,
    headers: secret ? { "x-galet": secret } : {},
    body: corps === undefined ? undefined : binaire ? corps as BodyInit : JSON.stringify(corps),
  }));
  const t = await r.text();
  return { statut: r.status, c: t ? JSON.parse(t) : undefined };
}
const cle = btoa("k".repeat(32));
const personne = async (nom: string) => (await req("POST", "personnes", undefined, { nom, cle })).c as { id: string; secret: string };
async function couple() {
  const a = await personne("Ana"), b = await personne("Ben");
  const { c } = await req("POST", "invitations", a.secret);
  const r = await req("POST", "liens", b.secret, { code: `${c.code.slice(0, 4)}-${c.code.slice(4).toLowerCase()}` });
  assertEquals(r.c.proches, [{ id: a.id, nom: "Ana", cle }]);
  return { a, b, code: c.code as string };
}

Deno.test("s'inscrire, inviter, se relier", options, async () => {
  const { a, b, code } = await couple();
  assertEquals((await req("GET", "moi", a.secret)).c.proches[0].id, b.id);
  const c = await personne("Cleo");
  assertEquals((await req("POST", "liens", c.secret, { code })).statut, 404, "un code ne sert qu'une fois");
  const mien = (await req("POST", "invitations", c.secret)).c.code;
  assertEquals((await req("POST", "liens", c.secret, { code: mien })).statut, 404, "pas soi-même");
  assertEquals((await req("GET", "moi", "x".repeat(44))).statut, 401);
  assertEquals((await req("POST", "personnes", undefined, { nom: " ", cle })).statut, 400);
  assertEquals((await req("POST", "personnes", undefined, { nom: "A", cle: "court" })).statut, 400);
});

Deno.test("un message : réveil, voix en direct, effacement", options, async () => {
  const { a, b } = await couple(), id = crypto.randomUUID();
  assertEquals((await req("POST", "messages", a.secret, { id, vers: b.id })).c, { prevenu: false }, "pas encore de jeton");
  assertEquals((await req("PUT", "jeton", b.secret, { jeton: "AB12", test: true })).statut, 204);
  const id2 = crypto.randomUUID();
  appels.length = 0;
  assertEquals((await req("POST", "messages", a.secret, { id: id2, vers: b.id })).c, { prevenu: true });
  assertEquals(appels, [{ jeton: "ab12", test: true, de: a.id, nom: "Ana", message: id2 }]);
  assertEquals((await req("POST", "messages", a.secret, { id: id2, vers: b.id })).statut, 409);

  // B écoute avant que A ait fini : la réponse attend le premier morceau.
  const attente = req("GET", `messages/${id2}?attente=5`, b.secret);
  await new Promise((r) => setTimeout(r, 80));
  const voix = crypto.getRandomValues(new Uint8Array(9000));
  assertEquals((await req("PUT", `messages/${id2}/0`, a.secret, voix)).statut, 204);
  const { c } = await attente;
  assertEquals(c.morceaux.length, 1);
  assertEquals(Uint8Array.from(atob(c.morceaux[0].voix), (x) => x.charCodeAt(0)), voix);
  await req("PUT", `messages/${id2}/1?dernier=1`, a.secret, new Uint8Array([1]));
  await req("PUT", `messages/${id2}/1?dernier=1`, a.secret, new Uint8Array([1]));
  assertEquals((await req("GET", `messages/${id2}?apres=0`, b.secret)).c.morceaux, [{ rang: 1, dernier: true, voix: "AQ==" }]);
  assertEquals((await req("GET", `messages/${id2}?apres=1`, b.secret)).c.morceaux, []);

  assertEquals((await req("GET", "messages", b.secret)).c.messages.map((m: { id: string }) => m.id).sort(), [id, id2].sort());
  assertEquals((await req("DELETE", `messages/${id2}`, b.secret)).statut, 204);
  assertEquals((await req("GET", `messages/${id2}`, b.secret)).statut, 404);
});

Deno.test("personne d'autre ne peut écouter, écrire ou appeler", options, async () => {
  const { a, b } = await couple(), c = await personne("Cleo"), id = crypto.randomUUID();
  assertEquals((await req("POST", "messages", c.secret, { id, vers: b.id })).statut, 403);
  await req("POST", "messages", a.secret, { id, vers: b.id });
  assertEquals((await req("GET", `messages/${id}`, c.secret)).statut, 404);
  assertEquals((await req("PUT", `messages/${id}/0`, c.secret, new Uint8Array(3))).statut, 404);
  assertEquals((await req("PUT", `messages/${id}/0`, b.secret, new Uint8Array(3))).statut, 404);
  await req("DELETE", `messages/${id}`, c.secret);
  assertEquals((await req("GET", `messages/${id}`, b.secret)).statut, 200);
});

Deno.test("limites et nettoyage", options, async () => {
  const { a, b } = await couple(), id = crypto.randomUUID();
  await req("POST", "messages", a.secret, { id, vers: b.id });
  assertEquals((await req("PUT", `messages/${id}/0`, a.secret, new Uint8Array(20000))).statut, 413);
  assertEquals((await req("PUT", `messages/${id}/200`, a.secret, new Uint8Array(2))).statut, 400);
  assertEquals((await req("PUT", `messages/${id}/abc`, a.secret, new Uint8Array(2))).statut, 400);
  await sql`update galet.messages set cree = now() - interval '25 hours' where id = ${id}`;
  for (let i = 0; i < 30; i++) assertEquals((await req("POST", "messages", a.secret, { id: crypto.randomUUID(), vers: b.id })).statut, 201);
  assertEquals((await req("POST", "messages", a.secret, { id: crypto.randomUUID(), vers: b.id })).statut, 429);
  assertEquals((await sql`select 1 from galet.messages where id = ${id}`).length, 0);
});

Deno.test("jeton périmé oublié, rupture et départ", options, async () => {
  const { a, b } = await couple();
  await req("PUT", "jeton", b.secret, { jeton: "cafe" });
  reponse = "perime";
  assertEquals((await req("POST", "messages", a.secret, { id: crypto.randomUUID(), vers: b.id })).c, { prevenu: false });
  reponse = "envoye";
  assertEquals((await sql`select jeton from galet.personnes where id = ${b.id}`)[0].jeton, null);
  assertEquals((await req("DELETE", `liens/${b.id}`, a.secret)).c.proches, []);
  assertEquals((await req("GET", "moi", b.secret)).c.proches, []);
  assertEquals((await req("GET", "messages", b.secret)).c.messages, []);
  assertEquals((await req("DELETE", "moi", a.secret)).statut, 204);
  assertEquals((await req("GET", "moi", a.secret)).statut, 401);
  assertEquals((await req("GET", "sante")).c, { ok: true });
});

Deno.test("la demande envoyée à Apple est signée et bien adressée", async () => {
  const paire = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const der = new Uint8Array(await crypto.subtle.exportKey("pkcs8", paire.privateKey));
  const p8 = `-----BEGIN PRIVATE KEY-----\n${btoa(String.fromCharCode(...der))}\n-----END PRIVATE KEY-----`;
  const vus: { url: string; h: Headers; corps: string }[] = [];
  let r = new Response(null, { status: 200 });
  const faux = ((url: string, i: RequestInit) => (vus.push({ url, h: new Headers(i.headers), corps: String(i.body) }), Promise.resolve(r))) as typeof fetch;
  const reveil = apns({ equipe: "EQUIPE", id: "CLE", p8, app: "com.x.galet" }, faux);
  const appel = { jeton: "ab", test: false, de: "1", nom: "Ana", message: "2" };
  assertEquals(await reveil(appel), "envoye");
  assertEquals(vus[0].url, "https://api.push.apple.com/3/device/ab");
  assertEquals(vus[0].h.get("apns-push-type"), "pushtotalk");
  assertEquals(vus[0].h.get("apns-topic"), "com.x.galet.voip-ptt");
  assertEquals(JSON.parse(vus[0].corps), { aps: {}, de: "1", nom: "Ana", message: "2" });
  const [x, y, z] = vus[0].h.get("authorization")!.slice(7).split(".");
  const o = (t: string) => Uint8Array.from(atob(t.replaceAll("-", "+").replaceAll("_", "/")), (c) => c.charCodeAt(0));
  assert(await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, paire.publicKey, o(z), new TextEncoder().encode(`${x}.${y}`)));
  r = Response.json({ reason: "Unregistered" }, { status: 410 });
  assertEquals(await reveil({ ...appel, test: true }), "perime");
  assert(vus[1].url.includes("sandbox"));
  r = Response.json({ reason: "InvalidProviderToken" }, { status: 403 });
  assertEquals(await reveil(appel), "echec");
});

Deno.test("fin", options, () => sql.end());
