-- Initial Supabase schema scaffold. Not applied to a Supabase project.
create extension if not exists pgcrypto;
create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 display_name text not null default 'Студент',
 role text not null default 'user' check (role in ('user','admin')),
 created_at timestamptz not null default now()
);
create table if not exists public.topics (
 id uuid primary key default gen_random_uuid(),
 slug text unique not null,
 title text not null,
 sort_order integer not null default 0
);
create table if not exists public.questions (
 id text primary key,
 topic_id uuid references public.topics(id) on delete set null,
 question_text text not null,
 question_type text not null check (question_type in ('single','multi','term','matching')),
 options jsonb,
 correct_answer jsonb not null,
 accepted_answers text[] not null default '{}',
 explanation text not null,
 source_lecture text,
 source_page text,
 is_published boolean not null default false,
 created_at timestamptz not null default now()
);
create table if not exists public.question_progress (
 user_id uuid not null references auth.users(id) on delete cascade,
 question_id text not null references public.questions(id) on delete cascade,
 attempts integer not null default 0,
 consecutive_correct integer not null default 0,
 is_mastered boolean not null default false,
 last_answered_at timestamptz,
 primary key (user_id, question_id)
);
create table if not exists public.favorites (
 user_id uuid not null references auth.users(id) on delete cascade,
 question_id text not null references public.questions(id) on delete cascade,
 created_at timestamptz not null default now(),
 primary key (user_id, question_id)
);
create table if not exists public.exam_attempts (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 mode text not null,
 total_questions integer not null check (total_questions > 0),
 correct_questions integer not null default 0,
 score numeric(5,2) not null default 0,
 started_at timestamptz not null default now(),
 completed_at timestamptz
);
alter table public.profiles enable row level security;
alter table public.topics enable row level security;
alter table public.questions enable row level security;
alter table public.question_progress enable row level security;
alter table public.favorites enable row level security;
alter table public.exam_attempts enable row level security;
create policy "Profiles readable" on public.profiles for select using (true);
create policy "Own profile insert" on public.profiles for insert with check (auth.uid() = id);
create policy "Own profile update" on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);
create policy "Authenticated read topics" on public.topics for select to authenticated using (true);
create policy "Read published questions" on public.questions for select to authenticated using (is_published = true);
create policy "Own progress only" on public.question_progress for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "Own favorites only" on public.favorites for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
create policy "Own attempts only" on public.exam_attempts for all to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);
-- Add server-verified admin policies before enabling question management.
-- Never expose the Supabase service_role key in browser code.
