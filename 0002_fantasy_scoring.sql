-- 5.4 fantasy management
create table fantasy_teams (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references profiles on delete cascade,
  season_id uuid not null references seasons, name text not null check (length(name) between 3 and 40),
  bank numeric(6,1) not null check (bank >= 0), created_at timestamptz not null default now(),
  unique (user_id, season_id), unique (id, season_id)
);
create table team_players (
  team_id uuid not null references fantasy_teams on delete cascade,
  registration_id uuid not null references player_registrations,
  purchase_price numeric(5,1) not null check (purchase_price > 0),
  primary key (team_id, registration_id)
);
create table gameweek_squads (
  id uuid primary key default gen_random_uuid(), team_id uuid not null, season_id uuid not null,
  gameweek_id uuid not null,
  formation text not null check (formation in ('3-4-3','3-5-2','4-3-3','4-4-2','4-5-1','5-3-2','5-4-1')),
  submitted_at timestamptz,
  unique (team_id, gameweek_id),
  foreign key (team_id, season_id) references fantasy_teams (id, season_id) on delete cascade,
  foreign key (gameweek_id, season_id) references gameweeks (id, season_id)
);
create table gameweek_squad_players (
  squad_id uuid not null references gameweek_squads on delete cascade,
  registration_id uuid not null references player_registrations,
  is_starter boolean not null, bench_order int check (bench_order between 1 and 4),
  is_captain boolean not null default false, is_vice boolean not null default false,
  price_at_submission numeric(5,1) not null,
  primary key (squad_id, registration_id), unique (squad_id, bench_order),
  check (is_starter = (bench_order is null)),
  check (not (is_captain and is_vice)), check (not (is_captain or is_vice) or is_starter)
);
create table transfers (
  id uuid primary key default gen_random_uuid(), team_id uuid not null references fantasy_teams on delete cascade,
  gameweek_id uuid not null references gameweeks, out_registration_id uuid not null references player_registrations,
  in_registration_id uuid not null references player_registrations,
  sale_price numeric(5,1) not null, purchase_price numeric(5,1) not null,
  points_cost int not null default 0 check (points_cost >= 0), created_at timestamptz not null default now(),
  check (out_registration_id <> in_registration_id)
);
create table player_price_history (
  id uuid primary key default gen_random_uuid(), registration_id uuid not null references player_registrations,
  old_price numeric(5,1) not null, new_price numeric(5,1) not null, changed_at timestamptz not null default now()
);
create table chips (
  id uuid primary key default gen_random_uuid(), season_id uuid not null references seasons,
  code text not null check (code in ('wildcard','bench_boost','triple_captain','free_hit')),
  uses int not null default 1 check (uses > 0), first_gameweek int, last_gameweek int,
  unique (season_id, code)
);
create table chip_activations (
  id uuid primary key default gen_random_uuid(), chip_id uuid not null references chips,
  team_id uuid not null references fantasy_teams on delete cascade, gameweek_id uuid not null references gameweeks,
  created_at timestamptz not null default now(),
  unique (team_id, gameweek_id)
);

-- 5.5 scoring
create table scoring_rule_sets (
  id uuid primary key default gen_random_uuid(), season_id uuid not null references seasons,
  version int not null, published_at timestamptz, unique (season_id, version)
);
create table scoring_rules (
  id uuid primary key default gen_random_uuid(), rule_set_id uuid not null references scoring_rule_sets,
  code text not null, position player_position, points numeric(5,2) not null,
  per int not null default 1 check (per > 0),
  unique nulls not distinct (rule_set_id, code, position)
);
create table scoring_runs (
  id uuid primary key default gen_random_uuid(), fixture_id uuid not null references fixtures,
  rule_set_id uuid not null references scoring_rule_sets, version int not null default 1,
  input_hash text not null, verified_input jsonb not null,
  status text not null default 'provisional' check (status in ('provisional','final','superseded','failed')),
  calculated_at timestamptz not null default now(),
  unique (fixture_id, version), unique (fixture_id, rule_set_id, input_hash)
);
create unique index one_live_run on scoring_runs (fixture_id) where status in ('provisional','final');
create table player_gameweek_points (
  id uuid primary key default gen_random_uuid(), scoring_run_id uuid not null references scoring_runs,
  registration_id uuid not null references player_registrations, gameweek_id uuid not null references gameweeks,
  points numeric(6,2) not null, breakdown jsonb not null,
  unique (scoring_run_id, registration_id)
);
create table team_gameweek_points (
  id uuid primary key default gen_random_uuid(), squad_id uuid not null references gameweek_squads on delete cascade,
  version int not null default 1, points numeric(7,2) not null, transfer_cost int not null default 0,
  breakdown jsonb not null, is_final boolean not null default false, created_at timestamptz not null default now(),
  unique (squad_id, version)
);
create table points_adjustments (
  id uuid primary key default gen_random_uuid(), squad_id uuid not null references gameweek_squads on delete cascade,
  points numeric(7,2) not null, reason text not null check (length(reason) >= 10),
  created_by uuid references profiles on delete set null, created_at timestamptz not null default now()
);
