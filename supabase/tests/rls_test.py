# Access-rule tests. Needs a local Postgres 16 on a unix socket in /tmp, port 5599 (see PSQL below).
# Builds two databases (fresh install, and an upgrade from schema_old.sql), then acts as owner, staff, vet,
# viewer, pending member, signed-in stranger and anonymous visitor and checks what each can and cannot do.
# Run: python3 supabase/tests/rls_test.py
import subprocess, json, sys, uuid, re
PSQL = ["psql", "-h", "/tmp", "-p", "5599", "-U", "postgres", "-X", "-q", "-At", "-v", "ON_ERROR_STOP=1"]
import os
S = os.path.dirname(os.path.abspath(__file__))
def admin(db, sql=None, file=None):
    cmd = PSQL + ["-d", db] + (["-f", file] if file else ["-c", sql])
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode: raise SystemExit(f"ADMIN FAILED: {r.stderr[-1500:]}")
    return r.stdout.strip()
def as_(db, who, sql, headers=None):
    """Run sql as an API role. who = None for anon, else a user uuid. Returns (ok, output-or-error)."""
    role = "anon" if who is None else "authenticated"
    claims = json.dumps({"sub": who, "role": role} if who else {"role": role})
    pre = f"begin; select set_config('request.jwt.claims', '{claims}', true); "
    if headers: pre += f"select set_config('request.headers', '{json.dumps(headers)}', true); "
    pre += f"set local role {role}; "
    r = subprocess.run(PSQL + ["-d", db, "-c", pre + sql.rstrip(';') + "; commit;"], capture_output=True, text=True)
    out = "\n".join(l for l in r.stdout.strip().splitlines() if l and not l.startswith('{"') and l != claims)
    return (r.returncode == 0, out if r.returncode == 0 else r.stderr.strip().splitlines()[0] if r.stderr.strip() else "error")
results = []
def check(name, cond, detail=""):
    results.append((name, bool(cond))); print(("PASS " if cond else "FAIL ") + name + (("  -> " + str(detail)[:160]) if not cond else ""))

def scenario(db, label, existing):
    """existing: dict with barn/owner when the database was upgraded from the old schema."""
    print(f"\n=== {label} ===")
    U = {k: str(uuid.uuid4()) for k in "A B V P X Y".split()}
    for k, v in U.items(): admin(db, f"insert into auth.users(id, email, raw_user_meta_data) values ('{v}', '{k.lower()}@test.example', '{{\"contact\":\"User {k}\"}}')")
    A, B, V, P, X, Y = (U[k] for k in "A B V P X Y".split())
    # --- structure ---
    check("old public helper functions are gone", admin(db, "select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and proname in ('is_member','can_write','is_owner','member_role','is_site_admin','audit_docs')") == "0")
    check("anon cannot execute any private function except the two media checks", admin(db, "select coalesce(string_agg(p.proname, ',' order by p.proname),'') from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='private' and has_function_privilege('anon', p.oid, 'execute')") == "barn_of,is_listed_stud_media")
    check("anon cannot execute any public barn action", admin(db, "select count(*) from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('create_barn','join_barn','set_member_role','reset_join_code','my_barns') and has_function_privilege('anon', p.oid, 'execute')") == "0")
    check("API roles have no USAGE on the private schema", admin(db, "select has_schema_privilege('anon','private','usage')::text || has_schema_privilege('authenticated','private','usage')::text") == "falsefalse")
    check("every public table has row-level security on", admin(db, "select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname in ('public','private') and c.relkind='r' and not c.relrowsecurity") == "0")
    check("media bucket is private", admin(db, "select public::text from storage.buckets where id='media'") == "false")
    if existing:
        check("upgrade: old 6-character code was replaced by a 10-character one", admin(db, f"select char_length(join_code) from barns where id='{existing['barn']}'") == "10")
        ok, out = as_(db, existing['owner'], f"select count(*) from docs where barn_id='{existing['barn']}'")
        check("upgrade: existing owner still reads the barn's records", ok and out == "2", out)
        ok, out = as_(db, existing['staff'], f"select count(*) from docs where barn_id='{existing['barn']}'")
        check("upgrade: existing staff member keeps access (not turned Pending)", ok and out == "2", out)
    # --- create barn ---
    ok, barn = as_(db, A, "select create_barn('Alpha Ranch')"); check("owner creates a barn", ok and len(barn) == 36, barn)
    ok, out = as_(db, None, "select create_barn('x')"); check("anon cannot create a barn", not ok, out)
    ok, out = as_(db, A, "select role || '|' || char_length(join_code) from my_barns() where name='Alpha Ranch'"); check("owner sees 10-character code via my_barns", ok and out == "Owner|10", out)
    code = admin(db, f"select join_code from barns where id='{barn}'")
    check("code uses only unambiguous characters", re.fullmatch(r"[A-HJ-NP-Z2-9]{10}", code), code)
    # --- records ---
    pub, hid, priv = f"{barn}/studpic.jpg", f"{barn}/hiddenstud.jpg", f"{barn}/coggins.pdf"
    ok, out = as_(db, A, f"""insert into docs(barn_id, coll, id, data) values
      ('{barn}','mares','m1','{{"name":"Dolly"}}'), ('{barn}','expenses','e1','{{"amount":500,"receipt":{{"id":"{barn}/receipt.jpg"}}}}'),
      ('{barn}','studs','s1','{{"name":"Ace","photos":[{{"id":"{pub}"}}]}}'), ('{barn}','studs','s2','{{"name":"Hidden","unlisted":"true","photos":[{{"id":"{hid}"}}]}}')""")
    check("owner writes records", ok, out)
    admin(db, f"insert into storage.objects(bucket_id, name) values ('media','{pub}'),('media','{hid}'),('media','{priv}'),('media','{barn}/receipt.jpg')")
    # --- stranger and anon ---
    ok, out = as_(db, X, f"select coalesce(string_agg(coll || ':' || id, ',' order by id),'') from docs where barn_id='{barn}'"); check("signed-in stranger sees only the listed stallion", ok and out == "studs:s1", out)
    ok, out = as_(db, None, f"select coalesce(string_agg(coll || ':' || id, ',' order by id),'') from docs"); check("anon sees only listed stallions", ok and "mares" not in out and "expenses" not in out and "s2" not in out and "s1" in out, out)
    ok, out = as_(db, X, f"insert into docs(barn_id, coll, id, data) values ('{barn}','mares','evil','{{}}')"); check("stranger cannot write into the barn", not ok, out)
    ok, out = as_(db, None, f"insert into docs(barn_id, coll, id, data) values ('{barn}','mares','evil','{{}}')"); check("anon cannot write", not ok, out)
    ok, out = as_(db, X, f"update docs set data='{{\"name\":\"pwned\"}}' where barn_id='{barn}' returning id"); check("stranger cannot change the public stallion listing", ok and out == "", out)
    ok, out = as_(db, X, f"delete from docs where barn_id='{barn}' returning id"); check("stranger cannot delete records", ok and out == "", out)
    ok, out = as_(db, X, f"select count(*) from barns where id='{barn}'"); check("stranger cannot read the barn or its code", ok and out == "0", out)
    ok, out = as_(db, X, f"select count(*) from barn_members where barn_id='{barn}'"); check("stranger cannot list members", ok and out == "0", out)
    ok, out = as_(db, X, f"select count(*) from docs_audit where barn_id='{barn}'"); check("stranger cannot read the audit trail", ok and out == "0", out)
    ok, out = as_(db, None, "select count(*) from barns"); check("anon cannot read barns at all", not ok, out)
    ok, out = as_(db, X, f"insert into barn_members(barn_id, user_id, role) values ('{barn}','{X}','Owner')"); check("nobody can insert a membership directly", not ok, out)
    ok, out = as_(db, X, f"select private.is_member('{barn}')"); check("private helpers cannot be called by name", not ok, out)
    ok, out = as_(db, X, "select count(*) from private.join_attempts"); check("attempt log is unreadable", not ok, out)
    # --- storage ---
    ok, out = as_(db, None, "select coalesce(string_agg(name, ',' order by name),'') from storage.objects"); check("anon can read only the listed stallion's photo", ok and out == pub, out)
    ok, out = as_(db, X, f"select coalesce(string_agg(name, ',' order by name),'') from storage.objects where name like '{barn}/%'"); check("stranger can read only the listed stallion's photo", ok and out == pub, out)
    ok, out = as_(db, A, f"select count(*) from storage.objects where name like '{barn}/%'"); check("owner reads all four of the barn's files", ok and out == "4", out)
    ok, out = as_(db, X, f"insert into storage.objects(bucket_id, name) values ('media','{barn}/evil.jpg')"); check("stranger cannot upload into the barn", not ok, out)
    ok, out = as_(db, X, f"insert into storage.objects(bucket_id, name) values ('media','not-a-barn/evil.jpg')"); check("upload to a made-up folder is refused", not ok, out)
    ok, out = as_(db, X, f"delete from storage.objects where name like '{barn}/%' returning name"); check("stranger cannot delete the barn's files", ok and out == "", out)
    # --- joining ---
    for i in range(5):
        ok, out = as_(db, Y, f"select coalesce(join_barn('WRONG{i}AAAA')::text, 'none')"); 
        if i == 0: check("wrong code returns nothing", ok and out == "none", out)
    ok, out = as_(db, Y, f"select coalesce(join_barn('{code}')::text, 'none')"); check("sixth try within the hour is locked out, even with the right code", not ok and "Too many" in out, out)
    ok, out = as_(db, B, f"select join_barn('{code[:5].lower()}-{code[5:].lower()}', 'Staff')"); check("right code (typed lower-case with a dash) files a request", ok and out == barn, out)
    ok, out = as_(db, V, f"select join_barn('{code}', 'Vet')"); check("vet files a request", ok and out == barn, out)
    ok, out = as_(db, P, f"select join_barn('{code}', 'Owner')"); check("asking for Owner is downgraded to a Staff request", ok and admin(db, f"select role || '|' || requested_role from barn_members where user_id='{P}'") == "Pending|Staff", out)
    ok, out = as_(db, B, f"select coalesce(string_agg(coll || ':' || id, ',' order by id),'') from docs where barn_id='{barn}'"); check("pending member sees nothing but the public listing", ok and out == "studs:s1", out)
    ok, out = as_(db, B, f"insert into docs(barn_id, coll, id, data) values ('{barn}','tasks','t0','{{}}')"); check("pending member cannot write", not ok, out)
    ok, out = as_(db, B, f"select count(*) from storage.objects where name='{priv}'"); check("pending member cannot read the barn's files", ok and out == "0", out)
    ok, out = as_(db, B, f"select role || '|' || name || '|' || coalesce(join_code,'hidden') from my_barns() where barn_id='{barn}'"); check("pending member sees the barn's name and status, not its code", ok and out == "Pending|Alpha Ranch|hidden", out)
    ok, out = as_(db, B, f"select count(*) from barn_members where barn_id='{barn}'"); check("pending member sees only their own request", ok and out == "1", out)
    ok, out = as_(db, B, f"select set_member_role('{barn}','{B}','Owner')"); check("pending member cannot approve themselves", not ok, out)
    ok, out = as_(db, B, f"update barn_members set role='Owner' where user_id='{B}'"); check("membership rows cannot be edited directly", not ok, out)
    ok, out = as_(db, A, f"select count(*) from barn_members where barn_id='{barn}' and role='Pending'"); check("owner sees three waiting requests", ok and out == "3", out)
    ok, out = as_(db, A, f"select set_member_role('{barn}','{B}','Superuser')"); check("unknown roles are refused", not ok, out)
    ok, out = as_(db, A, f"select set_member_role('{barn}','{B}','Staff'); select set_member_role('{barn}','{V}','Vet')"); check("owner approves staff and vet", ok, out)
    ok, out = as_(db, A, f"delete from barn_members where barn_id='{barn}' and user_id='{P}' returning 1"); check("owner declines a request", ok and out == "1", out)
    # --- roles ---
    ok, out = as_(db, B, f"select count(*) from docs where barn_id='{barn}'"); check("staff reads all four records", ok and out == "4", out)
    ok, out = as_(db, B, f"insert into docs(barn_id, coll, id, data) values ('{barn}','tasks','t1','{{\"title\":\"Tease\",\"mareId\":\"m1\"}}')"); check("staff writes a task", ok, out)
    ok, out = as_(db, V, f"select coalesce(string_agg(coll, ',' order by coll),'') from docs where barn_id='{barn}'"); check("vet reads records but not costs", ok and "expenses" not in out and "mares" in out, out)
    ok, out = as_(db, V, f"select count(*) from docs_audit where barn_id='{barn}' and coll='expenses'"); check("vet cannot see costs in the audit trail", ok and out == "0", out)
    ok, out = as_(db, B, f"select count(*) from docs_audit where barn_id='{barn}'"); check("audit trail recorded the writes", ok and int(out) >= 4, out)
    ok, out = as_(db, B, f"update docs_audit set label='x' where barn_id='{barn}'"); check("audit trail cannot be edited", not ok, out)
    ok, out = as_(db, B, f"delete from docs_audit where barn_id='{barn}'"); check("audit trail cannot be deleted", not ok, out)
    ok, out = as_(db, B, f"insert into storage.objects(bucket_id, name) values ('media','{barn}/new.jpg')"); check("staff uploads into their barn", ok, out)
    ok, out = as_(db, B, f"select count(*) from storage.objects where name='{priv}'"); check("staff reads the barn's documents", ok and out == "1", out)
    ok, out = as_(db, B, f"select set_member_role('{barn}','{B}','Owner')"); check("staff cannot promote themselves", not ok, out)
    ok, out = as_(db, B, f"select reset_join_code('{barn}')"); check("staff cannot reset the join code", not ok, out)
    ok, out = as_(db, B, f"update barns set name='Renamed' where id='{barn}' returning 1"); check("staff cannot rename the barn", ok and out == "", out)
    ok, out = as_(db, A, f"update barns set name='Alpha Ranch LLC' where id='{barn}' returning 1"); check("owner renames the barn", ok and out == "1", out)
    ok, out = as_(db, A, f"update barns set join_code='AAAAAAAAAA' where id='{barn}'"); check("even the owner cannot hand-pick a join code", not ok, out)
    ok, new = as_(db, A, f"select reset_join_code('{barn}')"); check("owner resets the code and the old one stops working", ok and new != code and as_(db, X, f"select coalesce(join_barn('{code}')::text,'none')")[1] == "none", new)
    ok, out = as_(db, A, f"select set_member_role('{barn}','{B}','Viewer')"); 
    ok, out = as_(db, B, f"insert into docs(barn_id, coll, id, data) values ('{barn}','tasks','t2','{{}}')"); check("viewer cannot write", not ok, out)
    ok, out = as_(db, B, f"insert into storage.objects(bucket_id, name) values ('media','{barn}/v.jpg')"); check("viewer cannot upload", not ok, out)
    ok, out = as_(db, B, f"select count(*) from docs where barn_id='{barn}'"); check("viewer can still read", ok and int(out) >= 4, out)
    ok, out = as_(db, A, f"select set_member_role('{barn}','{A}','Staff')"); check("the last owner cannot demote themselves", not ok, out)
    ok, out = as_(db, A, f"delete from barn_members where barn_id='{barn}' and user_id='{B}' returning 1")
    ok2, out2 = as_(db, B, f"select count(*) from docs where barn_id='{barn}' and coll <> 'studs'"); check("a removed member loses access at once", ok and out == "1" and out2 == "0", out2)
    # --- limits ---
    ok, out = as_(db, A, f"insert into docs(barn_id, coll, id, data) values ('{barn}','mares','big', jsonb_build_object('x', repeat('a', 500000)))"); check("oversized records are refused", not ok, out)
    for i in range(9): as_(db, X, f"select create_barn('b{i}')")
    okA, _ = as_(db, X, "select create_barn('b10')"); okB, out = as_(db, X, "select create_barn('b11')"); check("one person cannot own more than 10 barns", okA and not okB, out)
    # --- public forms ---
    H = {"x-forwarded-for": "203.0.113.9, 10.0.0.1"}
    oks = [as_(db, None, "insert into signups(kind, data) values ('inquiry', '{\"name\":\"n\"}')", H)[0] for _ in range(6)]
    check("contact form: five an hour from one address, the sixth is refused", oks == [True]*5 + [False], oks)
    ok, out = as_(db, None, "insert into signups(kind, data) values ('inquiry', '{\"name\":\"n\"}')", {"x-forwarded-for": "198.51.100.7"}); check("a different address is not blocked", ok, out)
    ok, out = as_(db, None, "insert into signups(kind, data) values ('inquiry', jsonb_build_object('m', repeat('a', 9000)))", {"x-forwarded-for": "198.51.100.8"}); check("oversized messages are refused", not ok, out)
    ok, out = as_(db, None, "insert into signups(kind, data, created_at) values ('inquiry', '{}', '2001-01-01')", {"x-forwarded-for": "198.51.100.10"}); check("the public cannot backdate or forge message fields", not ok, out)
    ok, out = as_(db, None, "select count(*) from signups"); check("anon cannot read sign-ups", not ok, out)
    ok, out = as_(db, X, "select count(*) from signups"); check("a non-admin member cannot read sign-ups", ok and out == "0", out)
    admin(db, f"insert into site_admins values ('{A}')")
    ok, out = as_(db, A, "select count(*) from signups"); check("a site admin reads sign-ups", ok and int(out) >= 6, out)
    ok, out = as_(db, A, "select src from signups limit 1"); check("the address hash is not exposed, even to admins", not ok, out)

def build(db, upgrade):
    admin("postgres", f"drop database if exists {db}"); admin("postgres", f"create database {db}"); admin(db, file=f"{S}/stub.sql")
    existing = None
    if upgrade:
        admin(db, file=os.environ.get('OLD_SCHEMA', f"{S}/schema_old.sql"))
        o, st = str(uuid.uuid4()), str(uuid.uuid4())
        admin(db, f"insert into auth.users(id,email) values ('{o}','old@test.example'),('{st}','oldstaff@test.example')")
        ok, barn = as_(db, o, "select create_barn('Old Barn')"); assert ok, barn
        oc = admin(db, f"select join_code from barns where id='{barn}'"); assert len(oc) == 6
        ok, _ = as_(db, st, f"select join_barn('{oc}','Staff')"); assert ok
        ok, out = as_(db, o, f"insert into docs(barn_id,coll,id,data) values ('{barn}','mares','m','{{\"name\":\"Old\"}}'),('{barn}','expenses','e','{{}}')"); assert ok, out
        existing = {"barn": barn, "owner": o, "staff": st}
    admin(db, file=os.path.join(S, '..', 'schema.sql'))
    admin(db, file=os.path.join(S, '..', 'schema.sql'))   # must be safe to run twice
    return existing

scenario("t_fresh", "Fresh install", build("t_fresh", False))
scenario("t_upgrade", "Upgrade from the live schema", build("t_upgrade", True))
fails = [n for n, ok in results if not ok]
print(f"\n{len(results) - len(fails)} of {len(results)} checks passed"); sys.exit(1 if fails else 0)
