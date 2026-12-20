-- RLS tests for the filter-originals bucket (migration 20261220100000). Standalone: it brings its own helpers
-- and fixtures and rolls everything back. Run by staging_migration_check.sh.

\set ON_ERROR_STOP on
\set QUIET on
set client_min_messages = notice;

begin;

-- ---------------------------------------------------------------------------
-- Test helpers (schema "test" is created and dropped inside the transaction)
-- ---------------------------------------------------------------------------
create schema test;
grant usage on schema test to public;

create function test.assert(cond boolean, msg text) returns void
language plpgsql as $$
begin
  if cond is not true then
    raise exception 'FAIL: %', msg;
  end if;
  raise notice 'ok   - %', msg;
end $$;

-- Run a statement as the current role; true when it raised (optionally a given SQLSTATE).
create function test.throws(stmt text, expected_state text default null) returns boolean
language plpgsql as $$
begin
  execute stmt;
  return false;
exception when others then
  if expected_state is null or sqlstate = expected_state then
    return true;
  end if;
  raise exception 'unexpected SQLSTATE % (%) for: %', sqlstate, sqlerrm, stmt;
end $$;

create function test.count(q text) returns bigint
language plpgsql as $$
declare n bigint;
begin
  execute 'select count(*) from (' || q || ') s' into n;
  return n;
end $$;

create function test.affected(stmt text) returns bigint
language plpgsql as $$
declare n bigint;
begin
  execute stmt;
  get diagnostics n = row_count;
  return n;
end $$;

-- Switch identity: role 'postgres' (superuser), 'anon', 'service_role', or
-- 'authenticated' with the given user id as the JWT subject.
create function test.become(who text, uid uuid default null) returns void
language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims',
    case when uid is null then '' else json_build_object('sub', uid, 'role', who)::text end,
    true);
  if who <> 'postgres' then
    execute format('set local role %I', who);
  end if;
end $$;


\set a     '''a0000000-0000-0000-0000-000000000001'''
\set adm   '''a0000000-0000-0000-0000-0000000000ad'''
\set fact  '''f0000000-0000-0000-0000-000000000001'''

select test.become('postgres');
insert into auth.users (id, email) values (:a, 'a@example.test'), (:adm, 'admin@example.test');
update public.profiles set role = 'admin' where id = :adm;
insert into public.filter_categories (id, name, is_active) values ('c0000000-0000-0000-0000-000000000001', 'Active', true);
insert into public.filters (id, category_id, name, asset_path, thumbnail_path, is_active)
values (:fact, 'c0000000-0000-0000-0000-000000000001', 'Live filter', :fact || '/asset.webp', :fact || '/thumb.webp', true);
insert into storage.objects (bucket_id, name) values
  ('filter-assets', :fact || '/asset.webp'),
  ('filter-originals', :fact || '/original-aa.png');

\echo '== filter-originals =='
select test.assert((select count(*) from storage.buckets where id = 'filter-originals' and not public and file_size_limit = 8388608
                    and allowed_mime_types @> array['image/png','image/webp']) = 1, 'bucket is private, 8 MiB, PNG/WebP only');

select test.become('authenticated', :a);
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'filter-assets'$$) = 1, 'a customer still reads the optimised asset of a live filter');
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'filter-originals'$$) = 0, 'a customer can NOT read an original, even of a live filter');
select test.assert(test.throws($$insert into storage.objects (bucket_id, name) values ('filter-originals', 'f0000000-0000-0000-0000-000000000001/original-evil.png')$$, '42501'), 'a customer cannot add an original');
select test.assert(test.affected($$delete from storage.objects where bucket_id = 'filter-originals'$$) = 0, 'a customer cannot delete an original');
select test.assert(test.affected($$update storage.objects set name = 'x' where bucket_id = 'filter-originals'$$) = 0, 'a customer cannot modify an original');

select test.become('anon');
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'filter-originals'$$) = 0, 'anon sees no originals');

select test.become('authenticated', :adm);
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'filter-originals'$$) = 1, 'an admin can read the original');
select test.assert(test.affected($$insert into storage.objects (bucket_id, name) values ('filter-originals', 'f0000000-0000-0000-0000-000000000001/original-bb.webp')$$) = 1, 'an admin can add an original');
select test.assert(test.affected($$update storage.objects set name = 'f0000000-0000-0000-0000-000000000001/original-aa-NEW.png' where bucket_id = 'filter-originals'$$) = 0, 'even an admin cannot overwrite or rename an original through the client API');
select test.assert(test.affected($$delete from storage.objects where bucket_id = 'filter-originals'$$) = 0, 'even an admin cannot delete an original through the client API');

select test.become('service_role');
select test.assert(test.count($$select 1 from storage.objects where bucket_id = 'filter-originals'$$) = 2, 'the backend (service role) sees both originals');
select test.assert(test.affected($$delete from storage.objects where bucket_id = 'filter-originals' and name like '%bb.webp'$$) = 1, 'only the backend can delete (when a filter is deleted)');

\echo ''
\echo 'ALL FILTER-ORIGINALS RLS TESTS PASSED'
rollback;
