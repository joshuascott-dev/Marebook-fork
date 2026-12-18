# Marebook

Mare, foal and stallion records with a breeding calendar that runs itself.

- `index.html` — the whole app (single file).
- `netlify.toml` — Netlify publishes this folder as-is; no build step.
- `netlify/functions/read-card.mjs` — reads management-card photos and PDFs with Claude. Set `ANTHROPIC_API_KEY` in Netlify → Site configuration → Environment variables. Once Supabase is on, also set `SUPABASE_URL` and `SUPABASE_ANON_KEY` there so only signed-in members can use it.
- `netlify/functions/checkout.mjs`, `billing-portal.mjs`, `stripe-webhook.mjs` — Stripe subscriptions. See **Billing** below.
- `supabase/schema.sql` then `supabase/stripe.sql` — run in the Supabase SQL editor.

## Billing (Stripe)
Plans: Bronze $14.99, Silver $29.99, Gold $59.99, Platinum $99.99 per barn; Veterinary $89.99 per vet; Stallion listing $9.99. Yearly = 10 × monthly. There is no free tier: a barn with no live subscription keeps its records but cannot add horses.

1. **Stripe dashboard → Product catalog.** Create six products, each with a monthly and a yearly recurring price: Bronze (14.99 / 149), Silver (29.99 / 299), Gold (59.99 / 599), Platinum (99.99 / 999), Veterinary (89.99 / 899), Stallion listing (9.99 / 99). Copy the twelve `price_…` IDs.
2. **Stripe → Developers → Webhooks → Add endpoint:** `https://marebook.com/.netlify/functions/stripe-webhook`, events `checkout.session.completed`, `customer.subscription.created`, `customer.subscription.updated`, `customer.subscription.deleted`. Copy the signing secret.
3. **Stripe → Settings → Billing → Customer portal:** turn on, allow switching between the plan prices, cancelling, updating payment method.
4. **Supabase → SQL editor:** run `supabase/stripe.sql`. **Settings → API:** copy the service role key.
5. **Netlify → Site configuration → Environment variables:**
   `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `SITE_URL=https://marebook.com`, optionally `STRIPE_TRIAL_DAYS` (e.g. 14; a free trial on a barn's first plan, card taken up front), and the twelve prices:
   `STRIPE_PRICE_BRONZE_MONTH`, `STRIPE_PRICE_BRONZE_YEAR`, `STRIPE_PRICE_SILVER_MONTH`, `STRIPE_PRICE_SILVER_YEAR`, `STRIPE_PRICE_GOLD_MONTH`, `STRIPE_PRICE_GOLD_YEAR`, `STRIPE_PRICE_PLATINUM_MONTH`, `STRIPE_PRICE_PLATINUM_YEAR`, `STRIPE_PRICE_VET_MONTH`, `STRIPE_PRICE_VET_YEAR`, `STRIPE_PRICE_LISTING_MONTH`, `STRIPE_PRICE_LISTING_YEAR`.
6. Redeploy, then set `billing: true` in `config.js` and deploy again.

Test first with `sk_test_…` keys and test-mode prices (card 4242 4242 4242 4242), then swap in live keys and live price IDs.

How it works: Choose/Upgrade opens Stripe Checkout; the webhook writes the subscription into `public.subscriptions`; the app reads that table (row-level security: barn members see their barn's plan, a user sees their own). Horse limits are enforced when adding a mare. The Vet portal is gated on a live Veterinary subscription. "Manage billing" opens Stripe's hosted portal. Stud-fee and shipment payments (Stripe Connect payouts to stallion owners) are not in this version.

Outside the Claude artifact host, the app runs in demo mode: it loads a sample barn and changes are not saved. The Supabase backend in the build plan adds logins and saving.


## Platform ownership (from the Marebook Platform & Ownership Checklist)
| Piece | Target | Today |
|---|---|---|
| Business | Texas LLC: Hixson Group Enterprises LLC, d/b/a Marebook | In place |
| Source code | GitHub, owned by Marebook | This repo |
| Domain | Cloudflare Registrar (marebook.com) | Not yet pointed |
| Website hosting | Vercel or Netlify | Netlify (marebook.netlify.app) |
| App | Flutter: iOS, Android, web | Web preview (this file) |
| Backend, auth, database | Supabase (PostgreSQL) | Device storage in the preview |
| Push notifications | Firebase | Calendar file and in-app alerts |
| Payments | Stripe (subscriptions, stallion shipments) | Plan picker and payment-portal placeholder |
| Store accounts | Apple Developer ($99/yr), Google Play ($25 once) | Not yet |

See CHANGELOG.md for what changed in each version.
