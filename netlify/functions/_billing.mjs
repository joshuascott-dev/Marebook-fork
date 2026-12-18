// Shared helpers for the Stripe functions.
// Netlify env vars (Site configuration → Environment variables):
//   STRIPE_SECRET_KEY            sk_live_… or sk_test_…
//   STRIPE_WEBHOOK_SECRET        whsec_… from the webhook endpoint
//   SUPABASE_URL                 https://<ref>.supabase.co
//   SUPABASE_ANON_KEY            the publishable key (verifies the caller's session)
//   SUPABASE_SERVICE_ROLE_KEY    service role key (writes subscriptions; never shipped to the browser)
//   STRIPE_PRICE_<TIER>_<INTERVAL>   price IDs, e.g. STRIPE_PRICE_BRONZE_MONTH, STRIPE_PRICE_VET_YEAR
//   SITE_URL                     optional; defaults to https://marebook.com
//   STRIPE_TRIAL_DAYS            optional; free trial length for barn plans (card still taken up front). Unset = no trial.

import Stripe from "stripe";

export const TIERS = {
  bronze:   { kind: "plan",    name: "Bronze" },
  silver:   { kind: "plan",    name: "Silver" },
  gold:     { kind: "plan",    name: "Gold" },
  platinum: { kind: "plan",    name: "Platinum" },
  vet:      { kind: "vet",     name: "Veterinary" },
  listing:  { kind: "listing", name: "Stallion listing" }
};
export const INTERVALS = ["month", "year"];

export const json = (body, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

export const stripe = () => {
  const k = process.env.STRIPE_SECRET_KEY;
  if (!k) throw new Error("Billing isn't configured");
  return new Stripe(k, { apiVersion: "2024-06-20" });
};

export const trialDays = () => { const n = parseInt(process.env.STRIPE_TRIAL_DAYS || "0", 10); return n > 0 && n <= 90 ? n : 0; };
export const siteUrl = () => (process.env.SITE_URL || "https://marebook.com").replace(/\/$/, "");

export const priceId = (tier, interval) => process.env[`STRIPE_PRICE_${tier.toUpperCase()}_${interval.toUpperCase()}`] || "";

const sb = () => {
  const url = (process.env.SUPABASE_URL || "").replace(/\/$/, "");
  if (!url) throw new Error("SUPABASE_URL missing");
  return url;
};

// Who is calling? Returns {id, email, meta} or null.
export async function caller(req) {
  const auth = req.headers.get("authorization") || "";
  if (!/^Bearer\s+\S+/.test(auth)) return null;
  const r = await fetch(sb() + "/auth/v1/user", { headers: { apikey: process.env.SUPABASE_ANON_KEY || "", authorization: auth } });
  if (!r.ok) return null;
  const u = await r.json();
  return { id: u.id, email: u.email, meta: u.user_metadata || {} };
}

// Service-role REST calls (PostgREST).
async function rest(path, init = {}) {
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!key) throw new Error("SUPABASE_SERVICE_ROLE_KEY missing");
  const r = await fetch(sb() + "/rest/v1/" + path, { ...init, headers: { apikey: key, authorization: "Bearer " + key, "content-type": "application/json", ...(init.headers || {}) } });
  if (!r.ok) throw new Error(`Supabase ${r.status}: ${await r.text()}`);
  const t = await r.text();
  return t ? JSON.parse(t) : null;
}

export const isOwner = async (barnId, userId) => {
  const rows = await rest(`barn_members?barn_id=eq.${barnId}&user_id=eq.${userId}&role=eq.Owner&select=user_id`);
  return rows.length > 0;
};

export const findSub = async (where) => {
  const rows = await rest(`subscriptions?${where}&select=*`);
  return rows[0] || null;
};

export const upsertSub = (row) => rest("subscriptions?on_conflict=stripe_subscription", {
  method: "POST", headers: { prefer: "resolution=merge-duplicates,return=representation" }, body: JSON.stringify(row)
});

export const customerFor = async (st, user, existing) => {
  if (existing) return existing;
  const found = await st.customers.search({ query: `metadata['supabase_user']:'${user.id}'`, limit: 1 });
  if (found.data[0]) return found.data[0].id;
  const c = await st.customers.create({ email: user.email, name: user.meta.contact || undefined, metadata: { supabase_user: user.id, ranch: user.meta.ranch || "" } });
  return c.id;
};
