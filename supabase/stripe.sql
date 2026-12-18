-- Marebook billing · run once in the Supabase SQL editor after schema.sql.
-- Stripe writes this table through netlify/functions/stripe-webhook.mjs with the service role key.
-- The app only ever reads it.

create table if not exists public.subscriptions (
  stripe_subscription text primary key,
  stripe_customer     text not null,
  user_id             uuid references auth.users(id) on delete set null,
  barn_id             uuid references public.barns(id) on delete cascade,
  kind                text not null check (kind in ('plan','vet','listing')),
  tier                text not null,
  status              text not null,
  interval            text,
  quantity            int not null default 1,
  current_period_end  timestamptz,
  cancel_at_period_end boolean not null default false,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now()
);
create index if not exists subscriptions_barn on public.subscriptions(barn_id);
create index if not exists subscriptions_user on public.subscriptions(user_id);

alter table public.subscriptions enable row level security;

drop policy if exists "members read barn subscription" on public.subscriptions;
create policy "members read barn subscription" on public.subscriptions for select to authenticated
  using ((barn_id is not null and private.is_member(barn_id)) or user_id = auth.uid());

-- Nobody writes from the browser.
revoke insert, update, delete on public.subscriptions from anon, authenticated;
grant select on public.subscriptions to authenticated;

-- The plan a barn is on right now: the newest live subscription, else 'none' (no free tier).
create or replace function public.barn_tier(b uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce((
    select tier from public.subscriptions
    where barn_id = b and kind = 'plan' and status in ('active','trialing','past_due')
    order by updated_at desc limit 1
  ), 'none');
$$;
revoke execute on function public.barn_tier(uuid) from public, anon;
grant execute on function public.barn_tier(uuid) to authenticated;
