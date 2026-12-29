create extension if not exists pgcrypto;

create type app_role as enum ('guest','manager','moderator','data_operator','super_admin');
create type player_position as enum ('GK','DEF','MID','FWD');
create type gameweek_status as enum ('draft','open','locked','provisional','final','archived');
create type match_status as enum ('scheduled','live','half_time','completed','postponed','abandoned','cancelled','suspended');
create type verification_status as enum ('pending','verified','rejected');

-- 5.1 identity
create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null check (username ~ '^[A-Za-z0-9_]{3,30}$'),
  full_name text, avatar_path text, country char(2) not null default 'TZ',
  language text not null default 'sw' check (language in ('en','sw')),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create unique index profiles_username_ci on profiles (lower(username));
create table user_roles (
  user_id uuid not null references profiles on delete cascade, role app_role not null,
  granted_by uuid references profiles on delete set null, created_at timestamptz not null default now(),
  primary key (user_id, role)
);
create table user_preferences (
  user_id uuid primary key references profiles on delete cascade,
  theme text not null default 'light' check (theme in ('light','dark')),
  updated_at timestamptz not null default now()
);
create table account_links (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references profiles on delete cascade,
  provider text not null check (provider in ('email','phone')), linked_at timestamptz not null default now(),
  unique (user_id, provider)
);
create table user_consents (
  id uuid primary key default gen_random_uuid(), user_id uuid not null references profiles on delete cascade,
  consent_type text not null, document_version text not null, granted boolean not null,
  created_at timestamptz not null default now()
);

-- 5.2 competition
create table competitions (
  id uuid primary key default gen_random_uuid(), code text not null unique, name text not null,
  country char(2), created_at timestamptz not null default now()
);
create table seasons (
  id uuid primary key default gen_random_uuid(), competition_id uuid not null references competitions,
  code text not null, starts_on date, ends_on date,
  budget numeric(6,1) not null default 100 check (budget > 0),
  max_per_club int not null default 3 check (max_per_club > 0),
  free_transfers int not null default 1, extra_transfer_cost int not null default 4,
  is_test boolean not null default false, created_at timestamptz not null default now(),
  unique (competition_id, code)
);
create table gameweeks (
  id uuid primary key default gen_random_uuid(), season_id uuid not null references seasons,
  number int not null check (number > 0), opens_at timestamptz not null,
  deadline_at timestamptz not null, closes_at timestamptz not null,
  status gameweek_status not null default 'draft', created_at timestamptz not null default now(),
  unique (season_id, number), unique (id, season_id),
  check (opens_at < deadline_at and deadline_at < closes_at)
);

-- 5.3 football
create table clubs (
  id uuid primary key default gen_random_uuid(), name text not null unique, short_name text not null,
  logo_path text, created_at timestamptz not null default now()
);
create table players (
  id uuid primary key default gen_random_uuid(), full_name text not null, display_name text not null,
  birth_date date, photo_path text, created_at timestamptz not null default now()
);
create table player_registrations (
  id uuid primary key default gen_random_uuid(), player_id uuid not null references players,
  season_id uuid not null references seasons, club_id uuid not null references clubs,
  position player_position not null, shirt_number int check (shirt_number between 1 and 99),
  price numeric(5,1) not null check (price > 0),
  status text not null default 'active' check (status in ('active','ended')),
  eligible boolean not null default true, registered_on date not null default current_date, ended_on date,
  unique (id, season_id)
);
create unique index one_active_registration on player_registrations (player_id, season_id) where status = 'active';
create table data_sources (
  id uuid primary key default gen_random_uuid(), name text not null unique,
  kind text not null check (kind in ('api','csv','manual')), permission_note text
);
create table fixtures (
  id uuid primary key default gen_random_uuid(), season_id uuid not null references seasons,
  gameweek_id uuid, home_club_id uuid not null references clubs, away_club_id uuid not null references clubs,
  kickoff_at timestamptz, status match_status not null default 'scheduled',
  home_score int check (home_score >= 0), away_score int check (away_score >= 0), venue text,
  source_id uuid references data_sources, external_ref text,
  unique (source_id, external_ref), unique (id, season_id),
  foreign key (gameweek_id, season_id) references gameweeks (id, season_id),
  check (home_club_id <> away_club_id)
);
create table data_imports (
  id uuid primary key default gen_random_uuid(), source_id uuid not null references data_sources,
  file_hash text, status verification_status not null default 'pending', raw jsonb,
  imported_by uuid references profiles on delete set null, created_at timestamptz not null default now(),
  unique (source_id, file_hash)
);
create table match_events (
  id uuid primary key default gen_random_uuid(), fixture_id uuid not null references fixtures,
  registration_id uuid not null references player_registrations,
  event_type text not null check (event_type in ('goal','assist','own_goal','yellow','red','penalty_won','penalty_missed','penalty_saved','substitution')),
  minute int check (minute between 0 and 130), source_id uuid not null references data_sources,
  external_ref text, unique (source_id, external_ref)
);
create table player_statistics (
  id uuid primary key default gen_random_uuid(), fixture_id uuid not null references fixtures,
  registration_id uuid not null references player_registrations,
  minutes int not null default 0 check (minutes between 0 and 130),
  goals int not null default 0 check (goals >= 0), assists int not null default 0 check (assists >= 0),
  goals_conceded int not null default 0 check (goals_conceded >= 0), saves int not null default 0 check (saves >= 0),
  penalties_won int not null default 0, penalties_missed int not null default 0, penalties_saved int not null default 0,
  cbi int not null default 0 check (cbi >= 0), yellow_cards int not null default 0 check (yellow_cards between 0 and 2),
  red_cards int not null default 0 check (red_cards between 0 and 1), own_goals int not null default 0,
  bonus int not null default 0 check (bonus between 0 and 3),
  source_id uuid not null references data_sources, data_import_id uuid references data_imports,
  status verification_status not null default 'pending',
  unique (fixture_id, registration_id)
);
create table statistic_verifications (
  id uuid primary key default gen_random_uuid(), statistic_id uuid not null references player_statistics,
  verified_by uuid references profiles on delete set null, decision verification_status not null,
  note text, created_at timestamptz not null default now()
);

-- A player's statistics must belong to one of the two clubs, in the same season.
create function check_participation() returns trigger language plpgsql as $$
begin
  if not exists (select 1 from fixtures f join player_registrations r on r.season_id = f.season_id
     and r.club_id in (f.home_club_id, f.away_club_id)
     where f.id = new.fixture_id and r.id = new.registration_id) then
    raise exception 'player is not part of this fixture';
  end if;
  return new;
end $$;
create trigger stats_participation before insert or update on player_statistics for each row execute function check_participation();
create trigger events_participation before insert or update on match_events for each row execute function check_participation();
