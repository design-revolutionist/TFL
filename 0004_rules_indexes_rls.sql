-- Squad composition, checked at commit so a whole transfer can happen inside one transaction.
create function assert_squad(p_ids uuid[], p_season uuid) returns void language plpgsql as $$
declare n int; gk int; df int; md int; fw int; worst int; players int; cap int;
begin
  select count(*), count(*) filter (where position='GK'), count(*) filter (where position='DEF'),
         count(*) filter (where position='MID'), count(*) filter (where position='FWD'), count(distinct player_id)
    into n, gk, df, md, fw, players
    from player_registrations where id = any(p_ids) and season_id = p_season;
  if n <> 15 or cardinality(p_ids) <> 15 or players <> 15 then raise exception 'squad needs 15 different players from this season'; end if;
  if (gk, df, md, fw) <> (2, 5, 5, 3) then raise exception 'squad needs 2 GK, 5 DEF, 5 MID, 3 FWD'; end if;
  select max(c) into worst from (select count(*) c from player_registrations where id = any(p_ids) group by club_id) x;
  select max_per_club into cap from seasons where id = p_season;
  if worst > cap then raise exception 'too many players from one club'; end if;
end $$;

create function check_team() returns trigger language plpgsql as $$
declare t uuid := coalesce(new.team_id, old.team_id); s uuid;
begin
  select season_id into s from fantasy_teams where id = t;
  if s is null then return null; end if; -- team was deleted
  perform assert_squad(array(select registration_id from team_players where team_id = t), s);
  return null;
end $$;
create constraint trigger team_rules after insert or update or delete on team_players
  deferrable initially deferred for each row execute function check_team();

create function check_gameweek_squad() returns trigger language plpgsql as $$
declare q gameweek_squads; d int; m int; f int; g int; starters int; c int; v int;
begin
  if tg_table_name = 'gameweek_squads' then select * into q from gameweek_squads where id = new.id;
  else select * into q from gameweek_squads where id = coalesce(new.squad_id, old.squad_id); end if;
  if q.id is null or q.submitted_at is null then return null; end if;
  perform assert_squad(array(select registration_id from gameweek_squad_players where squad_id = q.id), q.season_id);
  select count(*), count(*) filter (where r.position='GK'), count(*) filter (where r.position='DEF'),
         count(*) filter (where r.position='MID'), count(*) filter (where r.position='FWD')
    into starters, g, d, m, f
    from gameweek_squad_players p join player_registrations r on r.id = p.registration_id
    where p.squad_id = q.id and p.is_starter;
  if starters <> 11 or g <> 1 or format('%s-%s-%s', d, m, f) <> q.formation then
    raise exception 'starting XI does not match formation %', q.formation; end if;
  select count(*) filter (where is_captain), count(*) filter (where is_vice) into c, v
    from gameweek_squad_players where squad_id = q.id;
  if c <> 1 or v <> 1 then raise exception 'exactly one captain and one vice-captain required'; end if;
  return null;
end $$;
create constraint trigger squad_rules after insert or update on gameweek_squads
  deferrable initially deferred for each row execute function check_gameweek_squad();
create constraint trigger squad_player_rules after insert or update or delete on gameweek_squad_players
  deferrable initially deferred for each row execute function check_gameweek_squad();

-- Deadline lock, judged by the database clock.
create function enforce_deadline() returns trigger language plpgsql as $$
declare gw uuid; d timestamptz; st gameweek_status;
begin
  if tg_table_name = 'gameweek_squads' then gw := coalesce(new.gameweek_id, old.gameweek_id);
  else select gameweek_id into gw from gameweek_squads where id = coalesce(new.squad_id, old.squad_id); end if;
  select deadline_at, status into d, st from gameweeks where id = gw;
  -- gw is null only during a cascading delete (account removal)
  if gw is not null and (st <> 'open' or clock_timestamp() >= d) then raise exception 'gameweek is locked'; end if;
  return coalesce(new, old);
end $$;
create trigger squads_deadline before insert or update on gameweek_squads for each row execute function enforce_deadline();
create trigger squad_players_deadline before insert or update or delete on gameweek_squad_players for each row execute function enforce_deadline();

-- The only way to create a team: the server sets the prices, never the browser.
create function create_fantasy_team(p_user uuid, p_season uuid, p_name text, p_ids uuid[])
returns uuid language plpgsql as $$
declare cost numeric; cap numeric; t uuid;
begin
  perform assert_squad(p_ids, p_season);
  if exists (select 1 from player_registrations where id = any(p_ids) and (status <> 'active' or not eligible)) then
    raise exception 'squad contains an ineligible player'; end if;
  perform 1 from player_registrations where id = any(p_ids) for share;
  select sum(price) into cost from player_registrations where id = any(p_ids);
  select budget into cap from seasons where id = p_season;
  if cost > cap then raise exception 'over budget: % of %', cost, cap; end if;
  insert into fantasy_teams (user_id, season_id, name, bank) values (p_user, p_season, p_name, cap - cost) returning id into t;
  insert into team_players select t, id, price from player_registrations where id = any(p_ids);
  return t;
end $$;
revoke execute on function create_fantasy_team from public;

create index on seasons (competition_id);
create index on player_registrations (season_id, position, price);
create index on player_registrations (club_id);
create index on fixtures (gameweek_id);
create index on fixtures (season_id, kickoff_at);
create index on player_statistics (registration_id);
create index on gameweek_squads (gameweek_id);
create index on transfers (team_id, gameweek_id);
create index on player_gameweek_points (gameweek_id, registration_id);
create index on league_members (team_id);
create index on notifications (user_id, created_at desc);
create index on audit_logs (entity, entity_id, created_at desc);

-- Deny by default. Milestone 03 adds the role-aware policies that open access.
do $$ declare r record; begin
  for r in select tablename from pg_tables where schemaname = 'public' loop
    execute format('alter table public.%I enable row level security', r.tablename);
  end loop;
end $$;
