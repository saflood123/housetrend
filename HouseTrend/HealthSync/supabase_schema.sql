-- Supabase / PostgREST schema for HouseTrend's health-sync data.
-- Run this once in the Supabase SQL editor (Project → SQL Editor → New query)
-- after creating the project. Safe to re-run in full any time this file
-- changes (e.g. a new table gets added) — every statement is idempotent:
-- `create table if not exists` and `drop policy if exists` + `create policy`
-- pairs won't error on objects that already exist.
--
-- This replaces the three Databricks tables (main.health_gold.daily_metrics,
-- main.zwift_gold.activity_summary, main.health_gold.ml_insights) and the
-- Unity Catalog volume file-drop used for raw Strava stream uploads.
--
-- Security: `user_id` is `uuid` and every policy checks `auth.uid() = user_id`,
-- where auth.uid() is the verified identity from the request's Supabase session
-- token (SupabaseAuthManager exchanges the Apple identity token for this session
-- right at sign-in — see AuthManager.onSignIn / HealthSyncRootView). That's a real
-- step up from an earlier version of this schema, which used a `text` user_id
-- and a fully permissive policy trusting whatever the client claimed — anyone
-- holding the anon key (extractable from the shipped binary) could have read or
-- written any other user's rows. Now only the actual signed-in user can touch
-- their own rows; requests without a valid session are rejected.

-- MARK: - Daily health metrics (steps, heart rate, weight, macros, etc.)

create table if not exists health_daily_metrics (
    user_id      uuid not null references auth.users(id),
    sample_type  text not null,
    unit         text not null,
    metric_date  date not null,
    total        double precision,
    avg          double precision,
    min          double precision,
    max          double precision,
    sample_count integer not null default 1,
    app_version  text,
    updated_at   timestamptz not null default now(),
    primary key (user_id, sample_type, metric_date)
);

alter table health_daily_metrics enable row level security;

drop policy if exists "health_daily_metrics_owner" on health_daily_metrics;
create policy "health_daily_metrics_owner" on health_daily_metrics
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- MARK: - Zwift / cycling / running activity summaries

create table if not exists zwift_activity_summary (
    activity_id   text primary key,
    user_id       uuid not null references auth.users(id),
    activity_ts   timestamptz not null,
    duration_s    integer not null,
    distance_m    double precision not null,
    avg_watts     double precision,
    p95_watts     double precision,
    max_watts     double precision,
    activity_type text not null,
    created_at    timestamptz not null default now()
);

alter table zwift_activity_summary enable row level security;

drop policy if exists "zwift_activity_summary_owner" on zwift_activity_summary;
create policy "zwift_activity_summary_owner" on zwift_activity_summary
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- MARK: - ML-derived insights (training load, RHR trend, correlations)
--
-- NOTE: this table is populated by an external ML pipeline that isn't part
-- of the HouseTrend iOS repo. Dropping Databricks means that pipeline needs
-- to be repointed at this table separately — that's tracked as a known gap,
-- not handled here. Whatever writes to this table now needs to do so as the
-- row's own user (or via the service_role key, which bypasses RLS entirely —
-- fine for a trusted server-side job, never for the client app).

create table if not exists ml_insights (
    user_id         uuid not null references auth.users(id),
    computed_at     date not null,
    insight_type    text not null,
    insight_text    text,
    model_ready     boolean not null default false,
    data_confidence text,
    paired_days     integer,
    atl             double precision,
    ctl             double precision,
    metric_value    double precision,
    primary key (user_id, computed_at, insight_type)
);

alter table ml_insights enable row level security;

drop policy if exists "ml_insights_owner" on ml_insights;
create policy "ml_insights_owner" on ml_insights
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- MARK: - Raw Strava activity stream uploads (replaces the Unity Catalog volume drop)

create table if not exists strava_raw_uploads (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid not null references auth.users(id),
    filename    text not null,
    payload     jsonb not null,
    uploaded_at timestamptz not null default now()
);

alter table strava_raw_uploads enable row level security;

drop policy if exists "strava_raw_uploads_owner" on strava_raw_uploads;
create policy "strava_raw_uploads_owner" on strava_raw_uploads
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- MARK: - Gym sessions (full detail, including exercises/sets, as JSONB)
--
-- zwift_activity_summary above only fits flat cardio-style entries (one
-- duration/distance/watts per row) — gym sessions have nested exercises and
-- sets, so the whole GymExercise array is stored as JSONB rather than
-- normalizing into separate tables (consistent with strava_raw_uploads using
-- the same JSONB-blob approach for structured data in this schema).

create table if not exists gym_sessions (
    id           uuid primary key,
    user_id      uuid not null references auth.users(id),
    session_date timestamptz not null,
    duration_min double precision not null default 0,
    name         text not null default '',
    exercises    jsonb not null,
    updated_at   timestamptz not null default now()
);

alter table gym_sessions enable row level security;

drop policy if exists "gym_sessions_owner" on gym_sessions;
create policy "gym_sessions_owner" on gym_sessions
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- MARK: - App development task backlog
--
-- Personal backlog of feature/bug ideas for the HouseTrend app itself — not
-- app-runtime data. Kept under the same owner-only RLS as every other table
-- here (not an open table) so only the signed-in user can read or write it.

create table if not exists app_dev_tasks (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid not null references auth.users(id),
    title       text not null,
    description text not null default '',
    status      text not null default 'todo', -- 'todo' | 'in_progress' | 'done'
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);

alter table app_dev_tasks enable row level security;

drop policy if exists "app_dev_tasks_owner" on app_dev_tasks;
create policy "app_dev_tasks_owner" on app_dev_tasks
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- MARK: - Shopping list (Tasks module)

create table if not exists app_shopping_list (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid not null references auth.users(id),
    name        text not null,
    is_checked  boolean not null default false,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);

alter table app_shopping_list enable row level security;

drop policy if exists "app_shopping_list_owner" on app_shopping_list;
create policy "app_shopping_list_owner" on app_shopping_list
    for all using (auth.uid() = user_id) with check (auth.uid() = user_id);
