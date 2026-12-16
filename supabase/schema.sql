create extension if not exists pgcrypto;

create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 full_name text,
 role text not null default 'student' check (role in ('admin','student')),
 target_exam text,
 target_exam_date date,
 preparation_level text check (preparation_level in ('beginner','developing','ready')),
 created_at timestamptz not null default now()
);
alter table public.profiles add column if not exists target_exam text;
alter table public.profiles add column if not exists target_exam_date date;
alter table public.profiles add column if not exists preparation_level text;
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin insert into public.profiles(id,full_name) values(new.id,coalesce(new.raw_user_meta_data->>'full_name','')) on conflict(id) do nothing; return new; end; $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_user();

create table if not exists public.question_papers (
 id uuid primary key default gen_random_uuid(),
 title text not null,
 exam_name text,
 year int,
 description text,
 status text not null default 'draft' check(status in ('draft','processing','review','published','archived')),
 question_file_path text,
 answer_key_file_path text,
 duration_minutes int not null default 60,
 total_marks numeric(8,2) not null default 1,
 negative_marks numeric(8,2) not null default 0,
 created_by uuid references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.questions (
 id uuid primary key default gen_random_uuid(),
 paper_id uuid not null references public.question_papers(id) on delete cascade,
 question_no int not null,
 prompt text not null,
 explanation text,
 subject text,
 correct_option_id text,
 extraction_confidence numeric(4,3),
 answer_confidence numeric(4,3),
 needs_review boolean not null default true,
 created_at timestamptz not null default now(),
 unique(paper_id,question_no)
);
create table if not exists public.question_options (
 id text not null,
 question_id uuid not null references public.questions(id) on delete cascade,
 option_label text not null,
 option_text text not null,
 primary key(question_id,id)
);
create table if not exists public.student_attempts (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id),
 paper_id uuid references public.question_papers(id),
 paper_title text,
 mode text not null check(mode in ('practice','exam')),
 score numeric(10,2) not null default 0,
 correct_count int not null default 0,
 attempted_count int not null default 0,
 total_questions int not null default 0,
 started_at timestamptz not null default now(),
 submitted_at timestamptz
);
create table if not exists public.student_answers (
 id uuid primary key default gen_random_uuid(),
 attempt_id uuid not null references public.student_attempts(id) on delete cascade,
 question_id uuid not null references public.questions(id),
 selected_option_id text,
 is_correct boolean not null default false,
 unique(attempt_id,question_id)
);
create index if not exists questions_paper_idx on public.questions(paper_id,question_no);
create index if not exists attempts_user_idx on public.student_attempts(user_id,submitted_at desc);

alter table public.profiles enable row level security;
alter table public.question_papers enable row level security;
alter table public.questions enable row level security;
alter table public.question_options enable row level security;
alter table public.student_attempts enable row level security;
alter table public.student_answers enable row level security;

create or replace function public.is_admin() returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.profiles where id=auth.uid() and role='admin');
$$;
drop policy if exists "profiles read self or admin" on public.profiles;
create policy "profiles read self or admin" on public.profiles for select using(id=auth.uid() or public.is_admin());
drop policy if exists "profiles update self" on public.profiles;
create policy "profiles update self" on public.profiles for update using(id=auth.uid()) with check(id=auth.uid());
drop policy if exists "published papers readable" on public.question_papers;
create policy "published papers readable" on public.question_papers for select using(status='published' or public.is_admin());
drop policy if exists "admin manage papers" on public.question_papers;
create policy "admin manage papers" on public.question_papers for all using(public.is_admin()) with check(public.is_admin());
drop policy if exists "published questions readable" on public.questions;
create policy "published questions readable" on public.questions for select using(public.is_admin() or exists(select 1 from public.question_papers p where p.id=paper_id and p.status='published'));
drop policy if exists "admin manage questions" on public.questions;
create policy "admin manage questions" on public.questions for all using(public.is_admin()) with check(public.is_admin());
drop policy if exists "published options readable" on public.question_options;
create policy "published options readable" on public.question_options for select using(public.is_admin() or exists(select 1 from public.questions q join public.question_papers p on p.id=q.paper_id where q.id=question_id and p.status='published'));
drop policy if exists "admin manage options" on public.question_options;
create policy "admin manage options" on public.question_options for all using(public.is_admin()) with check(public.is_admin());
drop policy if exists "attempts own read" on public.student_attempts;
create policy "attempts own read" on public.student_attempts for select using(user_id=auth.uid() or public.is_admin());
drop policy if exists "attempts own insert" on public.student_attempts;
create policy "attempts own insert" on public.student_attempts for insert with check(user_id=auth.uid());
drop policy if exists "attempts own update" on public.student_attempts;
create policy "attempts own update" on public.student_attempts for update using(user_id=auth.uid()) with check(user_id=auth.uid());
drop policy if exists "answers own read" on public.student_answers;
create policy "answers own read" on public.student_answers for select using(exists(select 1 from public.student_attempts a where a.id=attempt_id and (a.user_id=auth.uid() or public.is_admin())));
drop policy if exists "answers own insert" on public.student_answers;
create policy "answers own insert" on public.student_answers for insert with check(exists(select 1 from public.student_attempts a where a.id=attempt_id and a.user_id=auth.uid()));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('exam-files','exam-files',false,52428800,array['application/pdf','image/png','image/jpeg','image/webp'])
on conflict(id) do nothing;
drop policy if exists "admin upload exam files" on storage.objects;
create policy "admin upload exam files" on storage.objects for insert to authenticated with check(bucket_id='exam-files' and public.is_admin());
drop policy if exists "admin read exam files" on storage.objects;
create policy "admin read exam files" on storage.objects for select to authenticated using(bucket_id='exam-files' and public.is_admin());

-- Allow complete-question-bank learning sessions (not tied to one paper).
alter table public.student_attempts alter column paper_id drop not null;
alter table public.student_attempts add column if not exists paper_title text;
