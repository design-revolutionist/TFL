-- 5.6 community
create table leagues (
  id uuid primary key default gen_random_uuid(), season_id uuid not null references seasons,
  name text not null, kind text not null check (kind in ('public','private')),
  category text not null default 'general' check (category in ('general','supporter','school','university','workplace')),
  owner_id uuid references profiles on delete set null, max_members int check (max_members > 1),
  created_at timestamptz not null default now()
);
create table league_members (
  league_id uuid not null references leagues on delete cascade,
  team_id uuid not null references fantasy_teams on delete cascade, joined_at timestamptz not null default now(),
  primary key (league_id, team_id)
);
create table league_invitations (
  id uuid primary key default gen_random_uuid(), league_id uuid not null references leagues on delete cascade,
  code_hash text not null unique, expires_at timestamptz, revoked_at timestamptz
);
create table head_to_head_matches (
  id uuid primary key default gen_random_uuid(), league_id uuid not null references leagues on delete cascade,
  gameweek_id uuid not null references gameweeks,
  team_a uuid not null references fantasy_teams on delete cascade,
  team_b uuid not null references fantasy_teams on delete cascade,
  check (team_a <> team_b), unique (league_id, gameweek_id, team_a), unique (league_id, gameweek_id, team_b)
);
create table achievements (id uuid primary key default gen_random_uuid(), code text not null unique, criteria jsonb not null default '{}');
create table manager_achievements (
  user_id uuid not null references profiles on delete cascade, achievement_id uuid not null references achievements,
  season_id uuid not null references seasons, awarded_at timestamptz not null default now(),
  primary key (user_id, achievement_id, season_id)
);

-- 5.7 commercial (inactive until a later milestone)
create table sponsors (id uuid primary key default gen_random_uuid(), name text not null unique, website text, logo_path text);
create table sponsorship_campaigns (
  id uuid primary key default gen_random_uuid(), sponsor_id uuid not null references sponsors,
  season_id uuid references seasons, gameweek_id uuid references gameweeks, name text not null,
  starts_at timestamptz not null, ends_at timestamptz not null, check (starts_at < ends_at)
);
create table advertisements (
  id uuid primary key default gen_random_uuid(), campaign_id uuid not null references sponsorship_campaigns,
  placement text not null, image_path text not null, target_url text not null, active boolean not null default false
);
create table subscription_plans (
  id uuid primary key default gen_random_uuid(), code text not null unique,
  price numeric(12,2) not null check (price >= 0), currency char(3) not null default 'TZS',
  active boolean not null default false
);
create table subscriptions (
  id uuid primary key default gen_random_uuid(), user_id uuid references profiles on delete set null,
  plan_id uuid not null references subscription_plans, status text not null default 'pending',
  starts_at timestamptz, ends_at timestamptz
);
create table payments (
  id uuid primary key default gen_random_uuid(), subscription_id uuid references subscriptions,
  provider text not null, provider_reference text not null, amount numeric(12,2) not null check (amount > 0),
  currency char(3) not null default 'TZS', status text not null default 'pending',
  created_at timestamptz not null default now(), unique (provider, provider_reference)
);

-- 5.8 administration
create table platform_settings (key text primary key, value jsonb not null, is_public boolean not null default false, updated_at timestamptz not null default now());
create table feature_flags (key text primary key, enabled boolean not null default false, description text);
create table audit_logs (
  id uuid primary key default gen_random_uuid(), actor_id uuid, action text not null, entity text not null,
  entity_id uuid, old_data jsonb, new_data jsonb, created_at timestamptz not null default now()
);
create table admin_actions (
  id uuid primary key default gen_random_uuid(), admin_id uuid references profiles on delete set null,
  action text not null, justification text not null check (length(justification) >= 10),
  created_at timestamptz not null default now()
);
create table system_jobs (
  id uuid primary key default gen_random_uuid(), job_type text not null, idempotency_key text not null unique,
  status text not null default 'queued', payload jsonb, run_at timestamptz not null default now()
);
create table system_errors (id uuid primary key default gen_random_uuid(), source text not null, message text not null, context jsonb, created_at timestamptz not null default now());
create table notifications (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references profiles on delete cascade,
  category text not null, message_key text not null, params jsonb not null default '{}',
  read_at timestamptz, created_at timestamptz not null default now()
);
create table notification_preferences (
  user_id uuid not null references profiles on delete cascade, category text not null,
  channel text not null check (channel in ('in_app','email','sms','push')), enabled boolean not null default false,
  primary key (user_id, category, channel)
);
create table announcements (
  id uuid primary key default gen_random_uuid(), title_en text not null, title_sw text not null,
  body_en text not null, body_sw text not null, published_at timestamptz
);
create table support_tickets (
  id uuid primary key default gen_random_uuid(), user_id uuid references profiles on delete set null,
  subject text not null, body text not null, status text not null default 'open', created_at timestamptz not null default now()
);

-- Audit trail is append-only.
create function forbid_change() returns trigger language plpgsql as $$
begin raise exception '% is append-only', tg_table_name; end $$;
create trigger audit_immutable before update or delete on audit_logs for each row execute function forbid_change();
