import { readFileSync, readdirSync } from 'node:fs';
import pg from 'pg';
import { afterAll, beforeAll, beforeEach, afterEach, describe, expect, it } from 'vitest';

const base = process.env.TEST_PG ?? 'postgres://postgres:postgres@127.0.0.1:5432';
let db: pg.Client, season: string, user: string, gw: string;
let pool: { id: string; position: string; club: number }[] = [];
const one = async (sql: string, p: unknown[] = []) => (await db.query(sql, p)).rows[0];

beforeAll(async () => {
  const admin = new pg.Client(`${base}/postgres`); await admin.connect();
  await admin.query('drop database if exists tfl_test'); await admin.query('create database tfl_test'); await admin.end();
  db = new pg.Client(`${base}/tfl_test`); await db.connect();
  await db.query(readFileSync('supabase/test-support/auth_stub.sql', 'utf8'));
  for (const f of readdirSync('supabase/migrations').sort()) await db.query(readFileSync(`supabase/migrations/${f}`, 'utf8'));
  const comp = (await one("insert into competitions(code,name) values('TEST','Test League') returning id")).id;
  season = (await one("insert into seasons(competition_id,code,is_test) values($1,'DEV',true) returning id", [comp])).id;
  user = (await one('insert into auth.users values(gen_random_uuid()) returning id')).id;
  await db.query("insert into profiles(id,username) values($1,'test_manager')", [user]);
  gw = (await one("insert into gameweeks(season_id,number,opens_at,deadline_at,closes_at,status) values($1,1,now()-interval '1 day',now()+interval '1 day',now()+interval '3 days','open') returning id", [season])).id;
  for (let c = 0; c < 6; c++) {
    const club = (await one('insert into clubs(name,short_name) values($1,$1) returning id', [`Test Club ${c}`])).id;
    for (const position of ['GK', 'DEF', 'DEF', 'MID', 'MID', 'FWD']) {
      const pl = (await one("insert into players(full_name,display_name) values('Fictional Player','Fictional') returning id")).id;
      const id = (await one('insert into player_registrations(player_id,season_id,club_id,position,price) values($1,$2,$3,$4,6) returning id', [pl, season, club, position])).id;
      pool.push({ id, position, club: c });
    }
  }
});
afterAll(() => db.end());
beforeEach(() => db.query('begin'));
afterEach(() => db.query('rollback'));

function squad(limit = 3) {
  const need: Record<string, number> = { GK: 2, DEF: 5, MID: 5, FWD: 3 }, used: Record<number, number> = {};
  return pool.filter((p) => {
    if (!need[p.position] || (used[p.club] ?? 0) >= limit) return false;
    need[p.position]--; used[p.club] = (used[p.club] ?? 0) + 1; return true;
  }).map((p) => p.id);
}
const make = async (ids = squad()) => (await one('select create_fantasy_team($1,$2,$3,$4) id', [user, season, 'Simba wa Test', ids])).id;
const commitCheck = () => db.query('set constraints all immediate');

async function submit(formation = '4-4-2', sameCaptain = false) {
  const team = await make();
  const s = (await one('insert into gameweek_squads(team_id,season_id,gameweek_id,formation,submitted_at) values($1,$2,$3,$4,now()) returning id', [team, season, gw, formation])).id;
  const start: Record<string, number> = { GK: 1, DEF: 4, MID: 4, FWD: 2 }; let bench = 0, n = 0;
  for (const id of squad()) {
    const pos = pool.find((p) => p.id === id)!.position;
    const starter = start[pos]-- > 0; if (starter) n++;
    await db.query('insert into gameweek_squad_players values($1,$2,$3,$4,$5,$6,6)',
      [s, id, starter, starter ? null : ++bench, starter && n === 1, starter && n === (sameCaptain ? 99 : 2)]);
  }
  await commitCheck(); return s;
}

describe('schema', () => {
  it('has RLS on every public table', async () => {
    const r = await one("select count(*)::int total, count(*) filter (where not rowsecurity)::int open from pg_tables where schemaname='public'");
    expect(r).toEqual({ total: 53, open: 0 });
  });
  it('hides rows from a signed-in user until policies exist', async () => {
    await db.query('set local role authenticated');
    expect((await db.query('select * from profiles')).rowCount).toBe(0);
  });
  it('blocks self-assigned admin', async () => {
    await db.query('set local role authenticated');
    await expect(db.query("insert into user_roles(user_id,role) values($1,'super_admin')", [user])).rejects.toThrow(/row-level security/);
  });
  it('rejects a duplicate username in another case', async () => {
    const id = (await one('insert into auth.users values(gen_random_uuid()) returning id')).id;
    await expect(db.query("insert into profiles(id,username) values($1,'TEST_MANAGER')", [id])).rejects.toThrow(/username/);
  });
});
describe('squad rules', () => {
  it('accepts a legal squad and banks the change', async () => {
    const t = await make(); await commitCheck();
    expect((await one('select bank from fantasy_teams where id=$1', [t])).bank).toBe('10.0');
  });
  it('rejects 14 players', async () => { await expect(make(squad().slice(1))).rejects.toThrow(/15 different/); });
  it('rejects four from one club', async () => { await expect(make(squad(4))).rejects.toThrow(/one club/); });
  it('rejects over budget', async () => {
    await db.query('update player_registrations set price=7');
    await expect(make()).rejects.toThrow(/over budget/);
  });
  it('accepts a matching XI', async () => { await expect(submit()).resolves.toBeTruthy(); });
  it('rejects a wrong formation', async () => { await expect(submit('3-4-3')).rejects.toThrow(/formation/); });
  it('requires a vice-captain', async () => { await expect(submit('4-4-2', true)).rejects.toThrow(/vice-captain/); });
  it('locks changes after the deadline', async () => {
    const s = await submit();
    await db.query("update gameweeks set deadline_at=now()-interval '1 minute' where id=$1", [gw]);
    await expect(db.query("update gameweek_squads set formation='4-3-3' where id=$1", [s])).rejects.toThrow(/locked/);
  });
  it('lets an account be deleted after the deadline', async () => {
    await submit(); await db.query("update gameweeks set status='locked'");
    await db.query('delete from auth.users where id=$1', [user]); await commitCheck();
    expect((await db.query('select 1 from gameweek_squads')).rowCount).toBe(0);
  });
  it('keeps a team out of another season\'s league', async () => {
    const t = await make();
    const other = (await one("insert into seasons(competition_id,code) select competition_id,'NEXT' from seasons where id=$1 returning id", [season])).id;
    const l = (await one("insert into leagues(season_id,name,kind) values($1,'Other','public') returning id", [other])).id;
    await expect(db.query('insert into league_members(league_id,team_id) values($1,$2)', [l, t])).rejects.toThrow(/season mismatch/);
  });
});
