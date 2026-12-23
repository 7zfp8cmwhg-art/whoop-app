/* Worker-Test ohne Cloudflare: node tests/worker/run.mjs  (KV und Netz sind nachgestellt) */
import fs from "fs"; import os from "os"; import path from "path"; import { fileURLToPath, pathToFileURL } from "url";
const src = path.join(path.dirname(fileURLToPath(import.meta.url)), "../../worker/src/index.js");
const tmp = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "atlas-w-")), "w.mjs"); fs.copyFileSync(src, tmp);
const w = (await import(pathToFileURL(tmp))).default;
const PUB = "Bearer atlas-pub-9m3xR7q2";
let writes = 0;
const kv = () => { const m = new Map(), md = new Map(); return { m,
  get: async (k) => (m.has(k) ? m.get(k) : null), getWithMetadata: async (k) => ({ value: m.has(k) ? m.get(k) : null, metadata: md.get(k) || null }),
  put: async (k, v, o) => { writes++; m.set(k, v); md.set(k, (o || {}).metadata || null); }, delete: async (k) => { m.delete(k); },
  list: async ({ prefix }) => ({ keys: [...m.keys()].filter((k) => k.startsWith(prefix)).map((name) => ({ name })), list_complete: true }) }; };
let net = () => { throw new Error("kein Netz"); }; globalThis.fetch = async (u, o) => net(String(u), o);
const J = (o, s = 200) => new Response(JSON.stringify(o), { status: s });
const call = async (env, method, p, { body, tok, auth = PUB, ip = "1.1.1.1" } = {}) => {
  const h = { "CF-Connecting-IP": ip }; if (auth) h.Authorization = auth; if (tok) h["X-Atlas-Token"] = tok;
  const r = await w.fetch(new Request("https://w.test" + p, { method, headers: h, body: body ? JSON.stringify(body) : undefined }), env);
  return { s: r.status, j: await r.clone().json().catch(() => null) }; };
let ok = 0, bad = 0; const ck = (n, c, d) => { if (c) ok++; else { bad++; console.log("FEHLER", n, d === undefined ? "" : JSON.stringify(d)); } };
const E = () => ({ WHOOP_KV: kv(), CLIENT_ID: "c", CLIENT_SECRET: "s", ANTHROPIC_API_KEY: "a" });

{ const env = E();
  const a = await call(env, "POST", "/auth/register", { body: { email: "Max@x.de", password: "geheim1" } }), t = a.j.token;
  ck("Konto anlegen", a.s === 200 && t);
  ck("Login richtig", (await call(env, "POST", "/auth/login", { body: { email: "max@x.de", password: "geheim1" } })).s === 200);
  let last; for (let i = 0; i < 11; i++) last = await call(env, "POST", "/auth/login", { body: { email: "max@x.de", password: "falsch" + i }, ip: "9.9.9.9" });
  ck("Passwort raten: nach 10 Fehlversuchen gesperrt", last.s === 429 && last.j.error === "rate_limited", last);
  ck("Sperre trifft auch das richtige Passwort von derselben IP", (await call(env, "POST", "/auth/login", { body: { email: "max@x.de", password: "geheim1" }, ip: "9.9.9.9" })).s === 429);
  ck("Andere IP kommt weiter rein", (await call(env, "POST", "/auth/login", { body: { email: "max@x.de", password: "geheim1" }, ip: "2.2.2.2" })).s === 200);
  const w0 = writes; await call(env, "POST", "/auth/login", { body: { email: "max@x.de", password: "x" }, ip: "9.9.9.9" });
  ck("Gesperrt schreibt nichts mehr in den Speicher", writes === w0, writes - w0);
  // WHOOP: persoenliche Daten
  await env.WHOOP_KV.put("tokens", JSON.stringify({ access_token: "A", refresh_token: "R", expires_at: Date.now() + 9e6 }));
  net = (u) => (/cycle\?/.test(u) ? J({ records: [{ id: 1, start: "2026-12-20", score: { strain: 9 } }] }) : /oauth2\/token/.test(u) ? J({ access_token: "N", refresh_token: "R", expires_in: 3600 }) : J({ records: [] }));
  for (const p of ["/data", "/plan"]) ck(p + ": oeffentlicher Schluessel reicht nicht", (await call(env, "GET", p)).s === 401);
  ck("/exchange ohne Login gesperrt", (await call(env, "POST", "/exchange", { body: { code: "x", redirect_uri: "y" } })).s === 401);
  ck("/exchange mit Login verbindet", (await call(env, "POST", "/exchange", { body: { code: "x", redirect_uri: "y" }, tok: t })).s === 200);
  ck("/data fuer den Besitzer", (await call(env, "GET", "/data", { tok: t })).j.cycle.score.strain === 9);
  const f = (await call(env, "POST", "/auth/register", { body: { email: "fremd@x.de", password: "geheim1" }, ip: "3.3.3.3" })).j.token;
  ck("/data fuer ein fremdes Konto gesperrt", (await call(env, "GET", "/data", { tok: f })).s === 401);
  ck("Fremdes Konto kann WHOOP nicht ersetzen", (await call(env, "POST", "/exchange", { body: { code: "x", redirect_uri: "y" }, tok: f })).s === 403);
  env.APP_SECRET = "kurz"; ck("/plan mit geheimem APP_SECRET (Kurzbefehl)", (await call(env, "GET", "/plan", { auth: "Bearer kurz" })).s === 200);
  // Stand: Revision und fremder Zugriff
  ck("Stand hochladen", (await call(env, "POST", "/state", { tok: t, body: { build: "109-2026-12-23a", state: { _srev: 1, days: {} } } })).s === 200);
  ck("Alte Revision abgelehnt", (await call(env, "POST", "/state", { tok: t, body: { build: "109-2026-12-23a", state: { _srev: 1, days: {} } } })).s === 409);
  ck("Alte App-Version abgelehnt", (await call(env, "POST", "/state", { tok: t, body: { build: "108-2026-12-19d", state: { _srev: 5, days: {} } } })).j.error === "stale_build");
  ck("Stand ohne Login gesperrt", (await call(env, "GET", "/state")).s === 401);
  ck("Fremde Sicherung gesperrt", (await call(env, "GET", "/state/backups?k=bak:max@x.de:1", { tok: f })).s === 403);
}
{ const env = E();   // echte Form der USDA-Antwort (SR Legacy, 23.12.2026)
  net = () => J({ foods: [{ description: "CROISSANTS, APPLE", foodNutrients: [{ nutrientId: 1062, nutrientNumber: "268", value: 1060 }, { nutrientId: 1008, nutrientNumber: "208", value: 254 }, { nutrientId: 1003, nutrientNumber: "203", value: 7.4 }, { nutrientId: 1005, nutrientNumber: "205", value: 37.1 }, { nutrientId: 1004, nutrientNumber: "204", value: 8.7 }, { nutrientId: 1090, nutrientNumber: "304", value: 13 }] }] });
  const r = await call(env, "GET", "/foodsearch?q=apple"), i = r.j.items[0];
  ck("USDA-Suche liefert Treffer mit Werten", i && i.per100.kcal === 254 && i.per100.p === 7.4 && i.per100.c === 37.1 && i.per100.f === 8.7 && i.mi100.mag === 13, r.j);
  net = () => J({ stop_reason: "max_tokens", content: [{ type: "thinking", thinking: "…" }, { type: "text", text: "Ja, 8 Stunden" }] });
  const c = await call(env, "POST", "/coach", { body: { messages: [{ role: "user", content: "Hi" }], snapshot: {} } });
  ck("Coach: Denk-Block uebersprungen, abgeschnittene Antwort markiert", c.j.reply === "Ja, 8 Stunden …", c.j);
  net = () => J({ content: [] }); ck("Coach: leere Antwort ist ein Fehler", (await call(env, "POST", "/coach", { body: { messages: [{ role: "user", content: "Hi" }] } })).s === 502);
}
console.log("Worker: " + ok + " ok, " + bad + " Fehler"); process.exit(bad ? 1 : 0);
