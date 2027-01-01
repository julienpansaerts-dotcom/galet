import postgres from "npm:postgres@3.4.5";
import { apns } from "./apns.ts";
import { serveur } from "./app.ts";

const env = (nom: string) => {
  const v = Deno.env.get(nom);
  if (!v) throw new Error(`${nom} manquant`);
  return v;
};

const sql = postgres(env("SUPABASE_DB_URL"), { max: 3, prepare: false, idle_timeout: 20 });
Deno.serve(serveur(
  sql,
  apns({ equipe: env("APNS_TEAM_ID"), id: env("APNS_KEY_ID"), p8: env("APNS_KEY_P8"), app: env("GALET_BUNDLE_ID") }),
));
