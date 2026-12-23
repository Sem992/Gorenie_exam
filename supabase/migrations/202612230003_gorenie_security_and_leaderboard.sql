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
