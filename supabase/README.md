# Turning on real accounts (Supabase)

1. Create a Supabase project (name: marebook, region: US Central/East). The owner should be a Marebook company email.
2. In the project's **SQL Editor**, run `schema.sql`. It's safe to run again.
3. **Authentication → URL Configuration**: set Site URL to `https://marebook.netlify.app` (later `https://marebook.com`) and add it to Redirect URLs.
4. **Project Settings → API**: copy the Project URL and the `anon` public key into `config.js`:
   ```js
   window.MAREBOOK_CONFIG = { supabaseUrl: "https://xxxx.supabase.co", supabaseAnonKey: "eyJ…" };
   ```
5. Push. Netlify redeploys, and the site switches from on-device preview to real accounts.
6. Make yourself a site admin so you can see sign-ups:
   ```sql
   insert into site_admins select id from auth.users where email = 'you@example.com';
   ```

## How it's put together
| Table | What it holds |
|---|---|
| `barns` | Each customer's barn, with a 10-character join code the owner can reset |
| `barn_members` | Who belongs to which barn, with a role. A new request is `Pending` and opens nothing until an owner approves it. Owner, Barn manager, Staff, Vet and Trainer can edit; Viewer is read-only |
| `docs` | Every record (mares, foals, stallions, tasks, costs, settings), one row each, synced live to every phone |
| `docs_audit` | Who added, changed or deleted each record, written by a database trigger |
| `signups` | Public sign-ups and Contact us messages, readable by site admins only, rate-limited per address |
| storage `media` | Photos, videos and documents, in one folder per barn. **Private**: read through one-hour signed links |

Stallion listings are readable by everyone, so Stallion Search works across barns and on the public site, and so are the files a listed stallion's record points at. Set `unlisted: true` on a stallion to hide him and his files.

Helper functions live in the `private` schema, which the API does not expose. The app can call only `create_barn`, `join_barn`, `set_member_role`, `reset_join_code` and `my_barns`, and only when signed in.

## Tested
The rules are exercised against Postgres 16 as owner, staff, vet, viewer, pending member, signed-in stranger and anonymous visitor, on both a fresh install and an upgrade from the previous schema (155 checks). Among them:
- Outsiders and pending members can't read or write a barn's records or files.
- Wrong join codes lock out after five tries an hour; nobody can approve themselves or edit memberships directly.
- Vets can't see costs, in records or in the audit trail. Viewers can't edit or upload.
- Only owners change roles, reset the code or rename the barn. A barn always keeps one owner.
- The audit trail can't be edited or deleted.
- The public forms accept five messages an hour from one address and refuse oversized or forged rows.

In Supabase, also turn on **Authentication → Leaked password protection** and require email confirmation.
