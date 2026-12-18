// Matches a photo of a horse against the barn's horse photos with Claude and returns the best match.
// Same env vars as read-card.mjs: ANTHROPIC_API_KEY (required), MAREBOOK_AI_MODEL, SUPABASE_URL, SUPABASE_ANON_KEY.

const TYPES = ["image/jpeg", "image/png", "image/webp"];
const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

async function signedIn(req) {
  const url = process.env.SUPABASE_URL, key = process.env.SUPABASE_ANON_KEY;
  if (!url || !key) return true;
  const auth = req.headers.get("authorization") || "";
  if (!/^Bearer\s+\S+/.test(auth)) return false;
  const r = await fetch(url.replace(/\/$/, "") + "/auth/v1/user", { headers: { apikey: key, authorization: auth } });
  return r.ok;
}

const img = (p) => ({ type: "image", source: { type: "base64", media_type: p.mediaType, data: p.data } });

export default async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  const apiKey = process.env.ANTHROPIC_API_KEY;
  if (!apiKey) return json({ error: "Photo matching isn't configured" }, 501);
  if (!(await signedIn(req))) return json({ error: "Sign in first" }, 401);

  let body;
  try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
  const q = body?.query, horses = Array.isArray(body?.horses) ? body.horses.slice(0, 40) : [];
  const ok = (p) => p && typeof p.data === "string" && p.data.length < 1_500_000 && TYPES.includes(p.mediaType);
  if (!ok(q)) return json({ error: "Send a JPG, PNG or WebP" }, 400);
  if (!horses.length || !horses.every((h) => ok(h) && typeof h.n === "number")) return json({ error: "No horse photos to compare against" }, 400);
  if (JSON.stringify(body).length > 5_500_000) return json({ error: "Too many photos; try again with fewer horses" }, 413);

  const content = [{ type: "text", text: "Photo to identify:" }, img(q)];
  for (const h of horses) { content.push({ type: "text", text: `Horse #${h.n}${h.hint ? " (" + String(h.hint).slice(0, 80) + ")" : ""}:` }, img(h)); }
  content.push({ type: "text", text: `You are identifying an individual horse. Compare the first photo against each numbered horse photo. Judge by the things that identify an individual: coat colour and shade, face and leg white markings (blaze, star, snip, socks), whorls, mane and tail colour, body build, brands or scars. Ignore background, lighting, tack, blankets and the angle of the shot.
Reply with only JSON: {"match": <horse number or null>, "confidence": <0-100>, "why": "<one short sentence naming the markings that decided it>", "alternates": [<up to 2 other horse numbers that are possible>]}.
Use null and a low confidence when no horse is a convincing match, or when the photo does not show a horse. Never guess from coat colour alone when two horses share it.` });

  const r = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: { "x-api-key": apiKey, "anthropic-version": "2023-06-01", "content-type": "application/json" },
    body: JSON.stringify({ model: process.env.MAREBOOK_AI_MODEL || "claude-sonnet-5-5", max_tokens: 400, messages: [{ role: "user", content }] }),
  });
  if (!r.ok) return json({ error: "Couldn't compare the photos", status: r.status }, 502);
  const out = await r.json();
  const text = (out.content || []).filter((c) => c.type === "text").map((c) => c.text).join("");
  const start = text.indexOf("{"), end = text.lastIndexOf("}");
  try {
    const p = JSON.parse(text.slice(start, end + 1));
    const num = (v) => (Number.isInteger(v) && horses.some((h) => h.n === v) ? v : null);
    return json({ match: num(p.match), confidence: Math.max(0, Math.min(100, Math.round(+p.confidence || 0))), why: String(p.why || "").slice(0, 300), alternates: (Array.isArray(p.alternates) ? p.alternates : []).map(num).filter((v) => v !== null && v !== p.match).slice(0, 2) });
  } catch { return json({ error: "Couldn't read the answer" }, 502); }
};
