-- GORENIE EXAM: initial production schema.
-- Run in Supabase SQL Editor. Never expose the service_role key to the browser.
begin;
create extension if not exists pgcrypto;

create table if not exists public.gorenie_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Студент' check (char_length(display_name) between 1 and 40),
  role text not null default 'user' check (role in ('user','admin')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.gorenie_handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$ begin
  insert into public.gorenie_profiles(id, display_name)
  values (new.id, coalesce(nullif(new.raw_user_meta_data->>'display_name',''), split_part(new.email,'@',1)))
  on conflict (id) do nothing;
  return new;
end; $$;
drop trigger if exists gorenie_on_auth_user_created on auth.users;
create trigger gorenie_on_auth_user_created after insert on auth.users
for each row execute procedure public.gorenie_handle_new_user();

create or replace function public.gorenie_set_updated_at()
returns trigger language plpgsql as $$ begin new.updated_at = now(); return new; end; $$;
drop trigger if exists gorenie_profiles_updated_at on public.gorenie_profiles;
create trigger gorenie_profiles_updated_at before update on public.gorenie_profiles
for each row execute procedure public.gorenie_set_updated_at();

create table if not exists public.gorenie_topics (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null,
  title text unique not null,
  sort_order integer not null default 0,
  theory_content text,
  created_at timestamptz not null default now()
);

create table if not exists public.gorenie_questions (
  id text primary key,
  topic_id uuid not null references public.gorenie_topics(id) on delete restrict,
  question_text text not null check (char_length(question_text) between 8 and 2000),
  question_type text not null check (question_type in ('single','multi','term','matching')),
  options jsonb,
  correct_answer jsonb not null,
  accepted_answers text[] not null default '{}',
  matching_pairs jsonb,
  explanation text not null,
  source_lecture text not null,
  source_page text,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint question_options_shape check (
    (question_type in ('single','multi') and jsonb_typeof(options)='array' and jsonb_array_length(options)>=2)
    or (question_type in ('term','matching'))
  ),
  constraint question_matching_shape check (question_type <> 'matching' or jsonb_typeof(matching_pairs)='array')
);
create index if not exists questions_topic_published_idx on public.gorenie_questions(topic_id,is_published);
create index if not exists questions_type_published_idx on public.gorenie_questions(question_type,is_published);

create table if not exists public.gorenie_exam_attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  mode text not null check (mode in ('exam','training','terms','marathon','mistakes','gorenie_favorites')),
  total_questions integer not null check (total_questions > 0),
  correct_questions integer not null default 0 check (correct_questions >= 0),
  score numeric(5,2) not null default 0 check (score between 0 and 100),
  status text not null default 'in_progress' check (status in ('in_progress','completed','abandoned')),
  started_at timestamptz not null default now(),
  completed_at timestamptz
);
create index if not exists attempts_user_date_idx on public.gorenie_exam_attempts(user_id,started_at desc);

create table if not exists public.gorenie_attempt_answers (
  id uuid primary key default gen_random_uuid(),
  attempt_id uuid not null references public.gorenie_exam_attempts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  question_id text not null references public.gorenie_questions(id) on delete restrict,
  answer jsonb,
  is_correct boolean not null,
  answered_at timestamptz not null default now(),
  unique(attempt_id,question_id)
);
create index if not exists attempt_answers_user_idx on public.gorenie_attempt_answers(user_id,answered_at desc);

create table if not exists public.gorenie_question_progress (
  user_id uuid not null references auth.users(id) on delete cascade,
  question_id text not null references public.gorenie_questions(id) on delete cascade,
  attempts integer not null default 0,
  correct_attempts integer not null default 0,
  consecutive_correct integer not null default 0,
  is_mastered boolean not null default false,
  needs_review boolean not null default false,
  last_answered_at timestamptz,
  primary key(user_id,question_id)
);
create index if not exists question_progress_user_mastered_idx on public.gorenie_question_progress(user_id,is_mastered);

create table if not exists public.gorenie_favorites (
  user_id uuid not null references auth.users(id) on delete cascade,
  question_id text not null references public.gorenie_questions(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(user_id,question_id)
);

create table if not exists public.gorenie_exam_sessions (
  attempt_id uuid primary key references public.gorenie_exam_attempts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  payload jsonb not null,
  updated_at timestamptz not null default now()
);
create index if not exists exam_sessions_user_idx on public.gorenie_exam_sessions(user_id);

create or replace function public.gorenie_is_admin()
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.gorenie_profiles where id=auth.uid() and role='admin'); $$;

-- Atomically records an answer, updates the consecutive-correct streak and review status.
create or replace function public.gorenie_create_exam_attempt(p_mode text, p_total_questions integer)
returns uuid language plpgsql security definer set search_path=public
as $$
declare v_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_mode not in ('exam','training','terms','marathon','mistakes','gorenie_favorites') then raise exception 'Invalid mode'; end if;
  if p_total_questions < 1 or p_total_questions > 1000 then raise exception 'Invalid question count'; end if;
  insert into public.gorenie_exam_attempts(user_id,mode,total_questions,status)
  values(auth.uid(),p_mode,p_total_questions,'in_progress') returning id into v_id;
  return v_id;
end; $$;
revoke all on function public.gorenie_create_exam_attempt(text,integer) from public;
grant execute on function public.gorenie_create_exam_attempt(text,integer) to authenticated;

-- Correctness is computed inside PostgreSQL; clients cannot submit a forged is_correct flag.
create or replace function public.gorenie_submit_question_answer(
  p_attempt_id uuid, p_question_id text, p_answer jsonb
) returns boolean language plpgsql security definer set search_path=public
as $$
declare
  v_correct boolean := false;
  v_attempt_mode text;
  v_q record;
  v_submitted integer[];
  v_expected integer[];
  v_answer_text text;
  v_pair jsonb;
  v_idx integer;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select mode into v_attempt_mode from public.gorenie_exam_attempts
    where id=p_attempt_id and user_id=auth.uid() and status='in_progress';
  if not found then raise exception 'Attempt not found or not active'; end if;
  select question_type,correct_answer,accepted_answers,matching_pairs
    into v_q from public.gorenie_questions where id=p_question_id and is_published=true;
  if not found then raise exception 'Question not found or not published'; end if;

  if v_q.question_type in ('single','multi') then
    select coalesce(array_agg(value::integer order by value::integer),array[]::integer[])
      into v_submitted from jsonb_array_elements_text(coalesce(p_answer,'[]'::jsonb)) as e(value);
    select coalesce(array_agg(value::integer order by value::integer),array[]::integer[])
      into v_expected from jsonb_array_elements_text(v_q.correct_answer) as e(value);
    v_correct := v_submitted = v_expected;
  elsif v_q.question_type='term' then
    v_answer_text := lower(replace(regexp_replace(trim(coalesce(p_answer #>> '{}','')), '\s+', ' ', 'g'),'ё','е'));
    select exists(
      select 1 from unnest(v_q.accepted_answers) as a(value)
      where lower(replace(regexp_replace(trim(a.value), '\s+', ' ', 'g'),'ё','е'))=v_answer_text
    ) into v_correct;
  elsif v_q.question_type='matching' then
    v_correct := jsonb_typeof(p_answer)='object';
    if v_correct then
      for v_pair,v_idx in
        select value,(ordinality-1)::integer
        from jsonb_array_elements(v_q.matching_pairs) with ordinality as x(value,ordinality)
      loop
        if (p_answer ->> v_idx::text) is distinct from (v_pair ->> 'right') then
          v_correct := false; exit;
        end if;
      end loop;
    end if;
  end if;

  insert into public.gorenie_attempt_answers(attempt_id,user_id,question_id,answer,is_correct)
  values(p_attempt_id,auth.uid(),p_question_id,p_answer,v_correct)
  on conflict(attempt_id,question_id) do nothing;
  if not found then return v_correct; end if;

  insert into public.gorenie_question_progress(user_id,question_id,attempts,correct_attempts,consecutive_correct,is_mastered,needs_review,last_answered_at)
  values(auth.uid(),p_question_id,1,case when v_correct then 1 else 0 end,case when v_correct then 1 else 0 end,v_correct,false,now())
  on conflict(user_id,question_id) do update set
    attempts=public.gorenie_question_progress.attempts+1,
    correct_attempts=public.gorenie_question_progress.correct_attempts+case when v_correct then 1 else 0 end,
    consecutive_correct=case when v_correct then public.gorenie_question_progress.consecutive_correct+1 else 0 end,
    is_mastered=case when v_correct then public.gorenie_question_progress.consecutive_correct+1>=3 else false end,
    needs_review=not v_correct,
    last_answered_at=now();
  return v_correct;
end; $$;
revoke all on function public.gorenie_submit_question_answer(uuid,text,jsonb) from public;
grant execute on function public.gorenie_submit_question_answer(uuid,text,jsonb) to authenticated;

create or replace function public.gorenie_finish_exam_attempt(p_attempt_id uuid)
returns table(correct_questions integer,total_questions integer,score numeric)
language plpgsql security definer set search_path=public
as $$
declare v_total integer; v_correct integer; v_status text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select a.total_questions,a.status into v_total,v_status
  from public.gorenie_exam_attempts a where a.id=p_attempt_id and a.user_id=auth.uid();
  if not found then raise exception 'Attempt not found'; end if;
  if v_status='completed' then
    return query select a.correct_questions,a.total_questions,a.score from public.gorenie_exam_attempts a where a.id=p_attempt_id;
    return;
  end if;
  select count(*) filter(where aa.is_correct)::integer into v_correct
  from public.gorenie_attempt_answers aa where aa.attempt_id=p_attempt_id and aa.user_id=auth.uid();
  update public.gorenie_exam_attempts set status='completed',correct_questions=coalesce(v_correct,0),
    score=round(100.0*coalesce(v_correct,0)/v_total,2),completed_at=now()
  where id=p_attempt_id and user_id=auth.uid();
  delete from public.gorenie_exam_sessions where attempt_id=p_attempt_id and user_id=auth.uid();
  return query select a.correct_questions,a.total_questions,a.score from public.gorenie_exam_attempts a where a.id=p_attempt_id;
end; $$;
revoke all on function public.gorenie_finish_exam_attempt(uuid) from public;
grant execute on function public.gorenie_finish_exam_attempt(uuid) to authenticated;

-- Public leaderboard exposes only display names and aggregate learning statistics.
create or replace view public.gorenie_leaderboard_public as
select p.id as user_id,p.display_name,
  count(*) filter(where qp.is_mastered)::integer as mastered_count,
  coalesce(round(100.0*sum(qp.correct_attempts)/nullif(sum(qp.attempts),0),1),0)::numeric as accuracy,
  (select count(*)::integer from public.gorenie_exam_attempts ea where ea.user_id=p.id and ea.mode='exam' and ea.status='completed') as exam_count
from public.gorenie_profiles p left join public.gorenie_question_progress qp on qp.user_id=p.id
group by p.id,p.display_name;

-- Enable RLS everywhere.
alter table public.gorenie_profiles enable row level security;
alter table public.gorenie_topics enable row level security;
alter table public.gorenie_questions enable row level security;
alter table public.gorenie_exam_attempts enable row level security;
alter table public.gorenie_attempt_answers enable row level security;
alter table public.gorenie_question_progress enable row level security;
alter table public.gorenie_favorites enable row level security;
alter table public.gorenie_exam_sessions enable row level security;

-- Column-level grants prevent users from self-assigning the admin role.
revoke all on public.gorenie_profiles from anon, authenticated;
grant select on public.gorenie_profiles to authenticated;
grant insert(id,display_name) on public.gorenie_profiles to authenticated;
grant update(display_name) on public.gorenie_profiles to authenticated;
grant select on public.gorenie_topics to authenticated;
grant update(theory_content) on public.gorenie_topics to authenticated;
grant select on public.gorenie_questions to authenticated;
grant insert,update,delete on public.gorenie_questions to authenticated;
grant select on public.gorenie_exam_attempts to authenticated;
grant select on public.gorenie_attempt_answers to authenticated;
grant select on public.gorenie_question_progress to authenticated;
grant select,insert,delete on public.gorenie_favorites to authenticated;
grant select,insert,update,delete on public.gorenie_exam_sessions to authenticated;
grant select on public.gorenie_leaderboard_public to authenticated;

create policy profiles_read on public.gorenie_profiles for select to authenticated using (true);
create policy profiles_insert_self on public.gorenie_profiles for insert to authenticated with check (id=auth.uid() and role='user');
create policy profiles_update_self on public.gorenie_profiles for update to authenticated using(id=auth.uid()) with check(id=auth.uid());
create policy topics_read on public.gorenie_topics for select to authenticated using(true);
create policy topics_admin_update on public.gorenie_topics for update to authenticated using(public.gorenie_is_admin()) with check(public.gorenie_is_admin());
create policy questions_read_published on public.gorenie_questions for select to authenticated using(is_published or public.gorenie_is_admin());
create policy questions_admin_write on public.gorenie_questions for all to authenticated using(public.gorenie_is_admin()) with check(public.gorenie_is_admin());
create policy attempts_own on public.gorenie_exam_attempts for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy answers_own_read on public.gorenie_attempt_answers for select to authenticated using(user_id=auth.uid());
create policy answers_own_insert on public.gorenie_attempt_answers for insert to authenticated with check(user_id=auth.uid() and exists(select 1 from public.gorenie_exam_attempts a where a.id=attempt_id and a.user_id=auth.uid()));
create policy answers_own_update on public.gorenie_attempt_answers for update to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy progress_own on public.gorenie_question_progress for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy favorites_own on public.gorenie_favorites for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
create policy sessions_own on public.gorenie_exam_sessions for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());

commit;
-- Hardening after Supabase advisor review. Run after 202612230002_gorenie_isolated_schema.
alter function public.gorenie_set_updated_at() set search_path=public;
revoke all on function public.gorenie_handle_new_user() from public,anon,authenticated;
revoke all on function public.gorenie_is_admin() from public,anon,authenticated;
create or replace function public.gorenie_is_admin()
returns boolean language sql stable security invoker set search_path=public
as $$ select exists(select 1 from public.gorenie_profiles where id=(select auth.uid()) and role='admin'); $$;
grant execute on function public.gorenie_is_admin() to authenticated;

-- The answer RPCs run as the signed-in user and remain constrained by RLS.
alter function public.gorenie_submit_question_answer(uuid,text,jsonb) security invoker;
alter function public.gorenie_finish_exam_attempt(uuid) security invoker;
revoke all on function public.gorenie_submit_question_answer(uuid,text,jsonb) from public,anon;
grant execute on function public.gorenie_submit_question_answer(uuid,text,jsonb) to authenticated;
revoke all on function public.gorenie_finish_exam_attempt(uuid) from public,anon;
grant execute on function public.gorenie_finish_exam_attempt(uuid) to authenticated;

-- Restrict admin question writes to mutations, not SELECT.
drop policy if exists gorenie_questions_admin_write on public.gorenie_questions;
create policy gorenie_questions_admin_insert on public.gorenie_questions for insert to authenticated with check(public.gorenie_is_admin());
create policy gorenie_questions_admin_update on public.gorenie_questions for update to authenticated using(public.gorenie_is_admin()) with check(public.gorenie_is_admin());
create policy gorenie_questions_admin_delete on public.gorenie_questions for delete to authenticated using(public.gorenie_is_admin());

-- Aggregate leaderboard table: expose aggregate fields only, never per-question progress.
drop view if exists public.gorenie_leaderboard_public;
create table if not exists public.gorenie_leaderboard_public(
 user_id uuid primary key references public.gorenie_profiles(id) on delete cascade,
 display_name text not null,
 mastered_count integer not null default 0,
 accuracy numeric(5,1) not null default 0,
 exam_count integer not null default 0,
 updated_at timestamptz not null default now()
);
alter table public.gorenie_leaderboard_public enable row level security;
revoke all on public.gorenie_leaderboard_public from public,anon,authenticated;
grant select on public.gorenie_leaderboard_public to authenticated;
drop policy if exists gorenie_leaderboard_read on public.gorenie_leaderboard_public;
create policy gorenie_leaderboard_read on public.gorenie_leaderboard_public for select to authenticated using(true);
create or replace function public.gorenie_refresh_public_stats()
returns trigger language plpgsql security definer set search_path=public
as $$
declare v_uid uuid;
begin
 v_uid:=coalesce(nullif(to_jsonb(new)->>'user_id','')::uuid,nullif(to_jsonb(new)->>'id','')::uuid,nullif(to_jsonb(old)->>'user_id','')::uuid,nullif(to_jsonb(old)->>'id','')::uuid);
 if v_uid is null then return new; end if;
 insert into public.gorenie_leaderboard_public(user_id,display_name,mastered_count,accuracy,exam_count,updated_at)
 select p.id,p.display_name,count(*) filter(where qp.is_mastered)::int,
  coalesce(round(sum(qp.correct_attempts)::numeric/nullif(sum(qp.attempts),0)*100,1),0),
  (select count(*)::int from public.gorenie_exam_attempts ea where ea.user_id=p.id and ea.mode='exam' and ea.status='completed'),now()
 from public.gorenie_profiles p left join public.gorenie_question_progress qp on qp.user_id=p.id
 where p.id=v_uid group by p.id,p.display_name
 on conflict(user_id) do update set display_name=excluded.display_name,mastered_count=excluded.mastered_count,accuracy=excluded.accuracy,exam_count=excluded.exam_count,updated_at=now();
 return new;
end $$;
revoke all on function public.gorenie_refresh_public_stats() from public,anon,authenticated;
drop trigger if exists gorenie_stats_profile on public.gorenie_profiles;
create trigger gorenie_stats_profile after insert or update of display_name on public.gorenie_profiles for each row execute function public.gorenie_refresh_public_stats();
drop trigger if exists gorenie_stats_progress on public.gorenie_question_progress;
create trigger gorenie_stats_progress after insert or update on public.gorenie_question_progress for each row execute function public.gorenie_refresh_public_stats();
drop trigger if exists gorenie_stats_attempt on public.gorenie_exam_attempts;
create trigger gorenie_stats_attempt after update of status,correct_questions,score on public.gorenie_exam_attempts for each row execute function public.gorenie_refresh_public_stats();
insert into public.gorenie_leaderboard_public(user_id,display_name) select id,display_name from public.gorenie_profiles on conflict(user_id) do nothing;
