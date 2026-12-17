// Stripe → Supabase. Endpoint URL: https://marebook.com/.netlify/functions/stripe-webhook
// Events to send: checkout.session.completed, customer.subscription.created, customer.subscription.updated, customer.subscription.deleted
import { json, stripe, upsertSub } from "./_billing.mjs";

const tierOf = (sub) => (sub.metadata && sub.metadata.tier) || "";

async function record(st, sub) {
  const m = sub.metadata || {};
  const price = sub.items.data[0] && sub.items.data[0].price;
  await upsertSub({
    stripe_subscription: sub.id,
    stripe_customer: typeof sub.customer === "string" ? sub.customer : sub.customer.id,
    user_id: m.user_id || null,
    barn_id: m.barn_id || null,
    kind: m.kind || "plan",
    tier: tierOf(sub),
    status: sub.status,
    interval: price && price.recurring ? price.recurring.interval : null,
    quantity: sub.items.data[0] ? sub.items.data[0].quantity : 1,
    current_period_end: sub.current_period_end ? new Date(sub.current_period_end * 1000).toISOString() : null,
    cancel_at_period_end: !!sub.cancel_at_period_end,
    updated_at: new Date().toISOString()
  });
}

export default async (req) => {
  if (req.method !== "POST") return json({ error: "POST only" }, 405);
  let st; try { st = stripe(); } catch (e) { return json({ error: e.message }, 501); }
  const secret = process.env.STRIPE_WEBHOOK_SECRET; if (!secret) return json({ error: "STRIPE_WEBHOOK_SECRET missing" }, 501);

  const sig = req.headers.get("stripe-signature") || "", raw = await req.text();
  let event; try { event = st.webhooks.constructEvent(raw, sig, secret); } catch (e) { return json({ error: "Bad signature: " + e.message }, 400); }

  try {
    const o = event.data.object;
    if (event.type === "checkout.session.completed" && o.mode === "subscription" && o.subscription) {
      const sub = await st.subscriptions.retrieve(o.subscription);
      // Checkout metadata is the source of truth if the subscription lost it.
      if (!sub.metadata || !sub.metadata.tier) await st.subscriptions.update(sub.id, { metadata: o.metadata || {} });
      await record(st, { ...sub, metadata: { ...(o.metadata || {}), ...(sub.metadata || {}) } });
    } else if (/^customer\.subscription\.(created|updated|deleted)$/.test(event.type)) {
      await record(st, o);
    }
  } catch (e) {
    return json({ error: e.message }, 500);   // Stripe retries on 5xx
  }
  return json({ received: true });
};
