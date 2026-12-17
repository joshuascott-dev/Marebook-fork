// Opens Stripe's hosted billing portal (change card, switch plan, cancel, invoices).
// POST {barnId?:uuid}  — barn owners manage the barn's plan; vets and stallion owners manage their own.
import { json, stripe, siteUrl, caller, isOwner, findSub } from "./_billing.mjs";

export default async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  let st; try { st = stripe(); } catch (e) { return json({ error: e.message }, 501); }
  const user = await caller(req); if (!user) return json({ error: "Sign in first" }, 401);
  let body = {}; try { body = await req.json(); } catch {}

  let sub = null;
  const barnId = String(body.barnId || "");
  if (/^[0-9a-f-]{36}$/i.test(barnId)) {
    if (!(await isOwner(barnId, user.id))) return json({ error: "Only the barn's owner can manage its billing" }, 403);
    sub = await findSub(`barn_id=eq.${barnId}&kind=eq.plan`);
  }
  if (!sub) sub = await findSub(`user_id=eq.${user.id}`);
  if (!sub || !sub.stripe_customer) return json({ error: "No billing on file yet" }, 404);

  const portal = await st.billingPortal.sessions.create({ customer: sub.stripe_customer, return_url: siteUrl() + "/#plans" });
  return json({ url: portal.url });
};
