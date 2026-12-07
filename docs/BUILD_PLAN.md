# WASRA Platform – Build Plan

Everything agreed so far for the new association and club app. Written 7 December 2026; WASRA One code reviewed 7 December 2026.
Keep this file in the repo (`docs/BUILD_PLAN.md`) and update it as decisions change.

---

## 1. Where things live

| Thing | Location | Notes |
|---|---|---|
| **New platform code** | GitHub **Walther22/wasra-platform** | **All new work goes here** (decided 7 Dec: the platform is built here, not by growing the WASRA One repo). Holds the WASPS code with full history. Currently public; the plan was private. |
| **WASPS app (live, backup)** | GitHub **WaspsIsBest/wasps-sign-in**, its own Vercel project and its own Supabase project | **Do not change.** Stays live during the parallel run and is the fallback. Walther22 has read access. |
| **Database for the platform** | The existing **WASRA One Supabase project** (Free plan now) | Move to **Pro before going live** (Free pauses after 7 idle days and has no daily backups). |
| **WASRA One app code** | GitHub **Walther22/https-ttxtxhqgkgihhscerdgf.supabase.co** (rename to e.g. `wasra-one` later). `Walther22/SignInApp` is empty and not used. | Vite + React "member-portal", plain JavaScript, calls Supabase directly. SQL in `sql/012`–`014`. **Do not change during the parallel run**; its features are ported into wasra-platform. |
| FlyPaul443 | Another club's GitHub account | **Not involved.** Never give it access to WASRA or WASPS repos. |

**First job in the new chat:** copy the WASPS code, with full history, from WaspsIsBest/wasps-sign-in into Walther22/wasra-platform, and add this file as `docs/BUILD_PLAN.md`.

---

## 2. The big decisions

1. **One app, one database, one repo** for WASRA and all clubs. Each club is its own area inside it.
2. **Organisers:** WASRA (state events) plus the clubs: **WASPS, Kalamunda (Kala RBA), Subiaco, Donnybrook**. Each organiser has its own admins, settings, logo, colours, payment account and report branding.
3. **Venues:** **Whiteman Park** first (WASPS, Kalamunda, Subiaco and WASRA run events there). Donnybrook has its own range.
4. **One member register for all of WASRA.** A member has one login and sees their own club's events, **all WASRA state events**, and open events at other clubs. Members can belong to more than one club, with one marked as their home club.
5. **Clubs switch on the parts they use** (allocation, Meyton, online entry and payment, championships, etc.), because not every club runs the same way.
6. **Parallel run:** the WASPS app and the new platform run side by side for a couple of weeks. WASPS stays the master during that time. A **copy step** brings WASPS data (members, events, entries, scores) into the platform and can be re-run, so nothing is entered twice. Then switch over: final copy, point the WASPS address at the new app, and keep the old app read-only for a while. Target: before the 2027 season starts on 1 February.
7. **Scores start fresh on 1 January 2027** in the new app. The 2026 scores stay in the WASPS app. They can be copied across later as a one-off step if year-on-year analysis is wanted (same table structure).
8. **Member logins have not been issued yet** (only the public entry form is in use). **Do not send member invites from the WASPS app.** Issue first logins from the new platform so each member only ever has one. Staff logins (admins and organisers) are set up fresh.

---

## 3. What is already in the WASRA One Supabase

| Table | What it is | Plan |
|---|---|---|
| `members` | wasra_number, first_name, surname, middle_name, club_no, is_active | **Confirmed 7 Dec: this is a VIEW, not a table.** WASRA One's `012` created it as a read-only view over `memberT` (id = wasra_number = MEMID, is_active always true). So **`memberT` is the real member data today.** The platform builds a proper register **table** (new name, e.g. `people`), filled from `memberT` and kept in step during the parallel run; `members` stays as WASRA One's view until switch-over. **Becomes the single member register.** Merge with the WASPS `members` table (which adds preferred_name and a class). Add email and phone (admin-only), and club memberships as their own list. |
| `memberT` | Raw Access import (MEMID, names, DOB as text, Sex, Club No). **The actual member data today.** | Source for the register. WASRA One already treats **MEMID as the WASRA number** (keys, lockers and sign-in all look members up by it). Has a foreign key from Club No to ClubT. Row 2 is an empty leftover. |
| `ClubT` | CLUBID, Club_Name, Incorporated, MCID | **Becomes the organiser list.** Add WASRA as an organiser. |
| `PaidT` | Payments by financial year (FKFYID), member type, NIF signed, TRA/WASRA T&Cs, card printed | Gives **current-member status** for state event entry. There is no financial-year table: the portal hard-codes the current year as **FKFYID = 3**. The platform needs a financial-year table instead. Dates and Y/N are stored as text (tidy later). |
| `SignInT`, `OfficialRoleT` | Range sign-ins and duty officials by session date. Practice sign-in scans the membership-card QR code into `SignInT` (FKMemID, SessionDate, IsCurrentMember flag). | **Merge with event sign-on** so there is one attendance record. Likely the source for the WA Police form. |
| `user_profiles` | user_id, role (admin, organiser, sign_in), is_active. `current_staff_role()` reads it; role admin gives full register access. | **Clash:** the WASPS app has a table with the same name but different roles (admin, organiser). Merge into **roles per organiser** (e.g. admin at WASPS, organiser at WASRA, register access only) and keep WASRA One's current access working. |
| `portal_user_scope` | user_id, club_no | Club logins: restrictive row-level security limits `memberT` and `PaidT` to that club, blocks `SignInT` and member edits, and gives Notifications at report level. Already limits a login to one club. Extend it into club-level admin access. |
| `register_access`, `register_people` | Per-person access per register: lockers and keys = view or edit; issues = report, view or edit. Admins always edit. | Keep. Fold into the roles model. |
| `register_keys`, `key_assignments`, `app_key_register`, `app_key_history` | Keys | **Bring into the platform** (see section 4). |
| `lockers`, `locker_assignments`, `app_locker_register`, `app_locker_history` | Lockers | **Bring into the platform.** |
| `venue_issues`, `app_venue_issues` | Venue issue reports (photo, priority, status, resolution) | **Bring into the platform** as part of venue notifications. |

The `app_…` names are **views**, not duplicate tables: `app_venue_issues`, `app_key_register`, `app_key_history`, `app_locker_register` and `app_locker_history` sit over the real tables and join member names. Writes go through functions (`assign_key`, `return_key`, `assign_locker`, `return_locker`), which allow only one open assignment per item.

**Rule:** during the parallel run, don't change anything WASRA One reads or writes: `memberT`, `PaidT`, `SignInT`, `ClubT`, `members`, `user_profiles`, `register_access`, `register_people`, `portal_user_scope`, the key, locker and issue tables, and their functions. Add new tables alongside instead.

---

## 4. Features carried over from WASRA One

- **Key register and assignments:** assigned to members from the shared register, with history kept on each key. Managed by WASRA admins or whoever is nominated.
- **Locker register and assignments:** same approach.
- **Venue notifications (Whiteman Park):** notices and issue reports visible to **every club using the venue**. Club admins can post and respond. Issues are reported with a photo and tracked to resolved. Clubs at other venues (e.g. Donnybrook) only see their own venue.
  - **Today (from the code):** issue reports only, with no notices. Each has title, description, category, free-text location, priority (low, normal, urgent), status (open, in progress, resolved), a photo in the private `venue-issue-photos` bucket, and resolution notes. There is **no venue field**, so everyone sees every issue. Access: report = report and see own reports; view = see all; edit = action them.
  - **New:** add a venue to each issue (and the photo rules), add posted notices, and limit both by venue.
- **Keys today:** key type and number, deposit, condition on issue and return, notes. **Lockers today:** number, location, notes. Both can be held by a member (by WASRA number) or a named non-member.

---

## 5. Features carried over from the WASPS app (already built and live)

- Sign-on and attendance; public online entry form (WASPS uses **Square** for payment); member logins limited to entry and score lookup.
- Weekly bay and volunteer allocation (ported from the Python script). WASPS-specific rules are currently hard-coded and must move into per-club settings:
  - 20 bays, 4 details, **visitor bays 17–20**
  - **fixed bays for certain members** (`FIXED_BAYS` in `lib/event-allocation/rules.ts`), which become medical bay locks (section 7)
  - paper-preferred bays, the 90m block, a safety buffer bay
- WEIDs stored in Supabase; start lists for **Meyton** (StartNr = WEID, SportpassID = WASRA number); WEID export for Access.
- **Scores table** (`028_scores.sql`): one score per entry per detail; sources are `meyton`, `manual` and `access`.
- **Meyton import:** CSV or xlsx exported via a LibreOffice Base query. Columns are matched by name: StartNr, SportpassID, TotalRing01 or TotalRing, Rangliste (e.g. `261203WD2` gives the detail) and Zeitstempel. Duplicates keep the highest score; unmatched rows are flagged.
- **Manual score entry** by detail, in bay order (90m scores with inners).
- **Results page:** weekly results plus club monthly averages by class (chart and table).
- **Weekly results PDF** (`029_weekly_report.sql`, `lib/scores/weekly-report.ts`), matching the club's Access report:
  - logos (club and sponsor), Event Date, Place, Competitor shown as first name plus the first 2 letters of the surname, details 1–4 (0 if not shot), Championship Y/N, Score
  - placed by **best score in class**; a tie on best goes to the next best score, and so on; full ties share a place, shown as "=5"
  - Y/N comes from the entry's championship flag; **50m paper is always N**
  - class order (to confirm): Modified, F Open, Benchrest, Sporter, with 90m after 50m
  - footer with the F-Class note, "All Results Are Provisional", the date and page numbers
  - **Pick date** to run any night's report
- **My scores** (members): average, last-5 average, best, consistency, monthly chart against the club average, place each night, championship position.
- **Championship:** 2027 season runs 1 Feb – 30 Nov; best 10 scores at 50m (electronic only), best 5 at 90m, dual = both added together, only entries marked for the championship count. Settings are in `score_seasons`.
- Design: WASPS is black and yellow with the WASPS logo. Each organiser gets its own branding.
- Later (2027): member dual-class entries.

---

## 6. Multi-day state events (new)

- **Event** (e.g. 2027 WASRA State Championships): run by WASRA, held at a venue, over several dates.
- **Days → sessions → matches** (the match is the unit that gets scored, e.g. "Match 1 – 50m, 2 × 25 shots") **→ relays/details and bays.**
- **Aggregates:** daily, 50m agg, 90m agg, Grand Aggregate. Ranked per class with the event's tie-break rules (X count or inners, then countback).
- **Entry:** whole event or selected matches/days; class and position per match; fee per event or per match; paid to WASRA's account.
- **Results:** match and aggregate results; printable reports in WASRA branding; scores feed members' My scores and state rankings.
- Club nights are simply a one-day, one-match event, so WASPS Thursdays keep working unchanged.
- *Need a past State Championship programme and results sheet to set up matches, aggregates and tie-breaks.*

---

## 7. Bay allocation rules (new)

**Bay mode per event**
- **Fixed per event** (WASPS nights): same bay all night; locked, visitor and paper bays as now.
- **Rotate each detail/match** (States): new bay each detail; shooters are spread so nobody repeats a bay where that can be avoided; random but repeatable; bays the venue has blocked for the event are skipped.

**Medical bay locks** (both modes)
- Stored on the member's record by admins (replaces the hard-coded `FIXED_BAYS`).
- Either a **specific bay** or **any bay from a set** (e.g. bays 1–4 for wheelchair access).
- Applies to all events, or only certain organisers or venues.
- Locked shooters are placed first and keep their bay for every detail.
- **The reason is visible to admins only**; members and start lists show nothing.
- Two locks on the same bay are flagged for an admin to resolve, never guessed.

**Draw, publish and late changes**
- **Draw:** can be re-drawn freely until published.
- **Publish:** locks the draw. **Existing assignments never move on their own after this.**
- **Late entry:** placed in free bays only, respecting locks and blocked bays; nobody else moves.
- **Withdrawal:** frees their bays; nobody else moves.
- **No room:** offer another detail, a waiting list or a reserve bay. Never bump a placed shooter.
- **Full re-draw:** admin choice only, with a warning showing how many shooters would move. Each published version is kept as history.
- **Manual move or swap** by an admin, with clash checks.

---

## 8. WA Police form (new)

- Built into the platform for **all clubs and WASRA**, replacing Paul's Python script.
- Each organiser stores its details and its **authorised persons** (admin-only).
- An admin picks the **event** and the **authorised person**; the app fills the PDF from event data (date, venue, attendees from sign-on, etc.).
- For multi-day events: one form per day or per event, whichever WA Police expects.
- Keeps a record of who produced which form and when. Licence numbers and other sensitive fields stay admin-only.
- *Need: the Python script, the blank WA Police PDF, and one filled example (personal details can be blanked out).*

---

## 9. Build order

1. **Copy** the WASPS code into Walther22/wasra-platform and add this plan as `docs/BUILD_PLAN.md`.
2. ~~**Review the WASRA One code**~~ Done 7 December 2026. Decision: build in **wasra-platform**. Still confirm with Paul **before changing any shared tables**.
3. **Get the WASPS database structure.** The first SQL files that built the WASPS database aren't in the repo, so ask Paul for a **schema-only export** of the WASPS Supabase.
4. **Phase 1 – Foundation:** a single migrations folder that builds the whole database; organisers, venues and club settings; roles per organiser; the shared member register with club memberships, email and status; WASPS set up as the first club and working as today; WASRA One keys, lockers and notifications; the **copy step** from the WASPS app for the parallel run.
5. **Phase 2:** multi-day state events, matches and aggregates; rotating bays, medical locks, publish and late entries.
6. **Phase 3:** WA Police form; bring other clubs on (start with simple settings: manual scores, results, championship); association-wide views (state rankings, cross-club results).
7. **Switch-over** before 1 February 2027.

Claude pushes finished, tested changes straight to main (Paul's decision, 7 December 2026) and tells Paul what changed. Database migrations are not run automatically: Paul runs each new file in `supabase/migrations/` in the Supabase SQL Editor, in order.

---

## 10. Still needed from Paul

- [x] Claude connected to GitHub as **Walther22**; WASPS code copied in
- [x] **WASRA One repo** found (see section 1) and reviewed
- [x] **WASRA number on the card = MEMID + 60000** (e.g. card 62348 = MEMID 2348), found 7 Dec when matching WASPS members. The platform stores the card number and keeps MEMID alongside.
- [x] WASRA One **notifications** checked in the code (no screenshot needed)
- [x] **`members` is a view** over `memberT` (checked 7 Dec)
- [ ] Make wasra-platform **private** if wanted
- [ ] **Schema-only export** of the WASPS Supabase
- [ ] WA Police **Python script, blank PDF and a filled example**
- [ ] A past **State Championship programme and results sheet**
- [ ] Confirm the weekly report **class order**, and whether 90m should be tie-broken on inners
- [ ] Move the WASRA Supabase to **Pro** before go-live