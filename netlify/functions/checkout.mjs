// Starts a Stripe Checkout session for a plan.
// POST {tier:"bronze"|"silver"|"gold"|"platinum"|"vet"|"listing", interval:"month"|"year", barnId?:uuid}
// Mare-owner plans are per barn (caller must own it). Veterinary and stallion listings are per user.
import { TIERS, INTERVALS, json, stripe, siteUrl, priceId, caller, isOwner, findSub, customerFor, trialDays } from "./_billing.mjs";

export default async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  let st; try { st = stripe(); } catch (e) { return json({ error: e.message }, 501); }
  const user = await caller(req); if (!user) return json({ error: "Sign in first" }, 401);

  let body; try { body = await req.json(); } catch { return json({ error: "Bad request" }, 400); }
  const tier = String(body.tier || ""), interval = INTERVALS.includes(body.interval) ? body.interval : "month";
  const t = TIERS[tier]; if (!t) return json({ error: "Unknown plan" }, 400);
  const price = priceId(tier, interval); if (!price) return json({ error: `No price set for ${tier}/${interval}` }, 501);

  let barnId = null;
  if (t.kind === "plan") {
    barnId = String(body.barnId || ""); if (!/^[0-9a-f-]{36}$/i.test(barnId)) return json({ error: "Pick a barn" }, 400);
    if (!(await isOwner(barnId, user.id))) return json({ error: "Only the barn's owner can change its plan" }, 403);
  }

  // Reuse the Stripe customer from any earlier subscription, else find/create one.
  const prior = await findSub(t.kind === "plan" ? `barn_id=eq.${barnId}&kind=eq.plan` : `user_id=eq.${user.id}&kind=eq.${t.kind}`);
  const customer = await customerFor(st, user, prior && prior.stripe_customer);

  // An active subscription of this kind: send them to the portal to switch, not to a second checkout.
  if (prior && ["active", "trialing", "past_due"].includes(prior.status)) {
    const portal = await st.billingPortal.sessions.create({ customer, return_url: siteUrl() + "/#plans" });
    return json({ url: portal.url, portal: true });
  }

  const meta = { kind: t.kind, tier, barn_id: barnId || "", user_id: user.id };
  const session = await st.checkout.sessions.create({
    mode: "subscription", customer, client_reference_id: user.id,
    line_items: [{ price, quantity: 1 }],
    allow_promotion_codes: true,
    subscription_data: { metadata: meta, ...(t.kind === "plan" && trialDays() && !prior ? { trial_period_days: trialDays() } : {}) },
    metadata: meta,
    success_url: siteUrl() + "/?billing=success#plans",
    cancel_url: siteUrl() + "/?billing=cancel#plans"
  });
  return json({ url: session.url });
};
