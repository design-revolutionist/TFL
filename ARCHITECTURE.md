# TFL Architecture and Plan

## 1. Architecture
One Next.js app (modular monolith) on Vercel, Cloudflare for DNS/protection, Supabase for Auth, Postgres, Storage.
Reads go through RLS. Writes to teams, transfers, scores and roles go through server code calling Postgres functions.
The service-role key stays on the server.

## 2. Database schema
53 tables; the SQL in supabase/migrations is the authoritative definition.
Rules that protect fairness live in the database: squad shape, club limit, formation, captaincy, deadline lock.

## 3. Entity relationships (core)
```mermaid
erDiagram
  competitions ||--o{ seasons : has
  seasons ||--o{ gameweeks : has
  seasons ||--o{ player_registrations : lists
  players ||--o{ player_registrations : "registered as"
  clubs ||--o{ player_registrations : employs
  gameweeks ||--o{ fixtures : schedules
  fixtures ||--o{ player_statistics : records
  profiles ||--o{ fantasy_teams : manages
  fantasy_teams ||--o{ team_players : "current squad"
  fantasy_teams ||--o{ gameweek_squads : submits
  gameweek_squads ||--o{ gameweek_squad_players : snapshots
  fixtures ||--o{ scoring_runs : scored_by
  scoring_runs ||--o{ player_gameweek_points : produces
  leagues ||--o{ league_members : has
  fantasy_teams ||--o{ league_members : joins
```

## 4. Migration sequence
0001 identity, competition, football; 0002 fantasy, scoring; 0003 community, commercial, admin;
0004 rules, indexes, deny-all RLS; 0005 season consistency; 0006 (next) RLS policies and auth triggers.

## 5. RLS policy design (not yet implemented; everything is currently denied)
| Data | guest | manager | data_operator | moderator | super_admin |
|---|---|---|---|---|---|
| Public football data | read | read | write | read | write |
| Own profile, team, squads | none | read; writes via functions | none | none | read |
| Other managers' squads | none | read after deadline | none | read | read |
| Leagues | public read | own and public | none | moderate | manage |
| Roles, payments, audit | none | own payments | none | none | manage; audit is read-only |

## 6. Folders
src/app/(public), (manager), admin, api; src/modules/{auth,football,imports,squad,transfers,gameweek,scoring,leagues,notifications,commercial};
src/i18n/{en,sw}.json; src/config; supabase/migrations; tests/{unit,integration,e2e}

## 7. Module dependencies
auth -> everything; football -> imports, squad; squad -> transfers, gameweek; football + gameweek -> scoring -> rankings -> leagues.
The scoring engine is pure TypeScript with no database access, so it can be tested and replayed.

## 8. Security risks
| Risk | Control |
|---|---|
| Self-granted admin | No client writes to user_roles |
| Late team changes | Database clock and trigger |
| Forged prices or points | Server functions only |
| SMS OTP abuse (costs money) | Rate limits, CAPTCHA |
| Leaked service key | Server-only env var, never committed |
| Wrong statistics | Human verification, versioned scoring runs |
| Invite code guessing | Long random codes, stored hashed, rate limited |
| Personal data | Consent records, deletion flow, legal review before launch |

## 9. Milestones
As in the specification, 01 to 17, in order. Status is in DEVELOPMENT_ROADMAP.md.

## 10. Deployment needs
GitHub repo, separate staging and production Supabase projects, Vercel, domain on Cloudflare,
SMS provider for phone OTP, email sender, error monitoring, backups.
