# Phase 1 – Foundation: database design

Agreed 7 December 2026 (decisions in section 6). First migration: `supabase/migrations/20261207000001_platform_foundation.sql`.
Sources: `docs/BUILD_PLAN.md`, the WASPS structure in `supabase/reference/`, and the WASRA One code (`sql/012`–`014`).

---

## 1. The main problem: names that clash

The platform lives in the **WASRA Supabase**, next to WASRA One, which must keep working untouched until switch-over. Three WASPS names already exist there with a different meaning:

| Name | In WASPS | In WASRA One |
|---|---|---|
| `members` | The member table (FAL, preferred name, fixed bay …) | A read-only **view** over `memberT` |
| `user_profiles` | Staff roles incl. `read_only`, has `display_name` | Staff roles `admin`, `organiser`, `sign_in` (no `display_name`) |
| `current_staff_role()` | Reads WASPS `user_profiles` | Reads WASRA `user_profiles` |

**Proposal:** build the whole platform in its **own schema called `platform`** inside the WASRA Supabase.

- Nothing WASRA One uses in `public` is touched. No name clashes, now or later.
- The new app reads `platform.*` only. It reads `memberT`, `PaidT`, `ClubT` and the key/locker/issue tables **read-only**, to copy them across.
- At switch-over, WASRA One is retired and the old `public` tables can be archived.
- One-off setup for Paul: in the WASRA project, Settings → API → **Exposed schemas**, add `platform`.

## 2. Tables in `platform`

**Organisers, venues, settings**
- `organisers`: WASRA (association) plus WASPS, Kala RBA, Subiaco, Donnybrook (clubs). Links to `ClubT.CLUBID`. Holds name, short code, logo, colours, report footer text, payment provider and account reference (no secret keys in the database).
- `venues`: Whiteman Park, Donnybrook. `organiser_venues` says which organisers use which venue, so notices and issues can be shown per venue.
- `venue_bays`: bay number and flags per venue (paper-preferred, 90m block, safety buffer, wheelchair access, active).
- `organiser_features`: which parts each organiser switches on (allocation, Meyton, online entry, payments, championship, visitors, WA Police form).
- `organiser_settings`: allocation rules that are hard-coded today (bays used, detail count, visitor bays 17–20, paper bays, 90m block, buffer bay), plus the season and championship rules (from `score_seasons`).

**People (the single member register)**
- `people`: one row per person, unique `wasra_number`. First, middle, surname, preferred name, sex, is_active. Filled from `memberT`; WASPS adds preferred name.
- `people_private` (admin only): date of birth, email, phone, firearms authority number and status. Kept separate so ordinary staff and members never see it.
- `club_memberships`: person, organiser, home club yes/no, membership type, class, from/to. Members can belong to several clubs.
- `financial_years` and `association_membership`: replaces `PaidT` and the hard-coded `FKFYID = 3`. Per person per year: member type, paid, NIF signed, T&Cs, card printed.
- `club_membership_periods`: WASPS `membership_periods` (renewal status, championship eligible, may shoot, fee paid), now per organiser.
- `credentials`: card and QR values used at sign-in.
- `bay_locks` (admin only): replaces `FIXED_BAYS` and the hard-coded bays in `process_member_import`. Phase 1 supports one bay per person; Phase 2 adds bay sets, scopes and rotation.

**Logins and roles**
- `staff_roles`: login, organiser, role (`admin`, `organiser`, `sign_in`, `read_only`). One login can be admin at WASPS and organiser at WASRA. Replaces both `user_profiles` tables.
- `register_permissions`: keys, lockers and issues at view, edit or report, per organiser or venue. Replaces `register_access` and `portal_user_scope`.
- `member_accounts`: a member's login linked to their person record. One per person, issued from the platform only.
- Helper `platform.has_role(organiser, roles[])` used by every security rule.

**Events and the night itself** (WASPS tables, with an organiser and venue added)
- `events`: adds `organiser_id` and `venue_id`. **Drops "one event per date"**, because several organisers can run events on the same day. Multi-day events come in Phase 2.
- `entries` (was `weekly_entries`), `entry_submissions`, `bay_assignments`, `volunteer_assignments`, `sign_ins`, `visitors`, `event_visitors`, `class_mappings`.
- Detail numbers are checked against the event's own detail count, not a fixed limit of 4. States need more.

**Scores and championship**
- `scores`, `score_seasons` (now per organiser), and the championship standings as in WASPS. Legacy `championship_scores` is not carried over; 2027 starts fresh.

**From WASRA One**
- `keys`, `key_assignments`, `lockers`, `locker_assignments`: as today, plus the owning organiser and venue.
- `venue_issues` with a **venue**, and new `venue_notices`. Both visible to every organiser at that venue. Photos stay in a private storage bucket.

**Copy and audit**
- `copy_runs` and `copy_issues`: each copy run, what changed and anything that needs a person to decide.
- Every copied row keeps its source id (`wasps_id`, `memid` …), so a re-run updates the same row instead of adding a second one.

## 3. The copy step (parallel run)

Two sources, both re-runnable as often as needed:

1. **WASRA One → platform** (same database): a function `platform.copy_from_wasra_one()` reads `memberT`, `PaidT`, `ClubT`, `SignInT`, keys, lockers and issues, and updates `platform`. It only reads the old tables. An admin runs it from the app, or it runs on a schedule.
2. **WASPS → platform** (different Supabase project): a script `scripts/copy-from-wasps.ts` reads members, membership periods, credentials, visitors, events, entries, bays, volunteers, sign-ins and scores from WASPS, and writes them into `platform` under the WASPS organiser. It needs each project's service key, set as environment variables on Paul's machine or in Vercel. Never in the repo.

**Matching people:** by WASRA number. `memberT` is the master for names and club. WASPS adds preferred name and firearms authority. Where the two disagree (different surname, a WASPS member missing from `memberT`), nothing is guessed: the row goes to `copy_issues` for an admin.

**Visitors** keep their V numbers. Visitor entries numbered 900000+ in WASPS are linked to visitor records.

**Scores:** only 2027 onwards, as agreed. 2026 stays in WASPS.

## 4. Security

- Every `platform` table has row-level security on. Nothing is readable without a login, except the public entry form and list of open events, which go through checked functions as WASPS does now.
- Staff see only their own organiser's data, except state events (all members) and shared venue notices.
- `people_private`, `bay_locks` reasons and WA Police details are admin only.

## 5. Order of work in Phase 1

1. Migrations folder `supabase/migrations/` that builds `platform` from empty: organisers, venues, settings, people, roles, security rules.
2. The WASRA One copy function. Fill people and organisers, then check the numbers with Paul.
3. Events, entries, sign-in, visitors, scores. Point the app's existing screens at `platform`, WASPS first.
4. The WASPS copy script. Run it against a test copy, compare totals, then the real thing.
5. Keys, lockers, issues and notices screens.
6. Paul tests a full WASPS Thursday on the platform side by side with the live app.

## 6. Decisions (Paul, 7 December 2026)

1. **Separate `platform` schema:** yes.
2. **`memberT` and `PaidT`:** `memberT` holds every WASRA number issued, from 1 to the latest upload, including numbers with no name. Current members are the ones with a `PaidT` row for the current financial year. So:
   - only `memberT` rows **with a name** become people; numbers without a name are not copied;
   - "current member" comes from `PaidT` for the current year, not from `memberT`;
   - `memberT` is the master for names. Where a WASPS member's number has no name in `memberT`, or the names differ, it goes to `copy_issues` for an admin.
3. **First staff logins** (all admin, attached the first time each signs in with a confirmed email):
   - WASRA: president@wasra.au, treasurer@wasra.au
   - WASPS: captain@wasps.club

## 7. Notes

- **Card number = MEMID + 60000.** `people.wasra_number` is the number on the card (and in WASPS); `people.memid` is `memberT.MEMID`, used to match WASRA One (`memberT`, `PaidT`). See migration 006.
- **WASPS copy** (migration 005) is loaded through `platform.wasps_staging`; the staged rows are personal data and are cleared after each copy. They are never stored in this repository.

- **Financial years:** `PaidT.FKFYID` has no year table. Years are created as "Year 1", "Year 2" … for an admin to rename, and year **3 is current** (as WASRA One assumes) until an admin picks another: `select platform.copy_from_wasra_one(<year id>);`.
- **Copy from WASRA One** (migration 002) reads `ClubT`, `memberT` and `PaidT` only. Every `ClubT` club becomes an organiser (inactive unless it is one of the platform clubs) so home clubs are kept. WASPS and Kalamunda are linked to `ClubT` by name; Subiaco and Donnybrook are linked by name if found, otherwise listed as an issue. `SignInT` and `OfficialRoleT` are copied with events (later migration).

- WASPS has 32 physical bays at Whiteman Park (`rules.ts`), not 20. Visitor bays 17–20 are held back.
- `lib/event-allocation/rules.ts` is in this public repo with the fixed-bay member numbers and a junior's name. These move into the admin-only `bay_locks` and settings tables in Phase 1, and are then removed from the code.
