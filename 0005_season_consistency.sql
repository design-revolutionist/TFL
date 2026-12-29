-- A team may only touch leagues, gameweeks and chips of its own season.
create function check_same_season() returns trigger language plpgsql as $$
declare s uuid; other uuid;
begin
  select season_id into s from fantasy_teams where id = new.team_id;
  if tg_table_name = 'league_members' then select season_id into other from leagues where id = new.league_id;
  else select season_id into other from gameweeks where id = new.gameweek_id; end if;
  if s is distinct from other then raise exception 'season mismatch'; end if;
  if tg_table_name = 'chip_activations' then
    if not exists (select 1 from chips where id = new.chip_id and season_id = s) then raise exception 'season mismatch'; end if;
  end if;
  return new;
end $$;
create trigger league_season before insert or update on league_members for each row execute function check_same_season();
create trigger transfer_season before insert or update on transfers for each row execute function check_same_season();
create trigger chip_season before insert or update on chip_activations for each row execute function check_same_season();
