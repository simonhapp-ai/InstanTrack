# InstanTrack

**You train. We remember everything.**

InstanTrack is a native iOS workout tracker built around *training continuity*: open an
exercise and last time is already there – weights, reps and a sensible next step –
no matter which plan, gym, exercise or machine you use today. Logging a set is one tap,
switching exercises gives an honest estimated starting weight, and everything is stored
locally first and synced to Supabase in the background.

This is the first MVP draft. See [Known limitations](#known-limitations).

## What's in the MVP

| Area | What works |
|---|---|
| Workout core | Focus picker (Push/Pull/Legs/Upper/Lower/Full Body/Muscle/Free), personalised exercise suggestions, **last performance + best recent + progression suggestion** on the exercise screen, one-tap set logging with auto-prepared next set, quick actions (Repeat, ±step, ±1 kg), quick text entry (`80 x 10`), rest timer, pause/resume, summary |
| Switching & conversion | Alternatives per exercise, own history first, otherwise seeded conversion rules / conversion groups, always labelled as an estimate and editable, personal correction learning |
| History & progress | Workout history, workout detail, exercise history (heaviest set and estimated 1RM kept separate), charts for body weight (+7-day average), top weight, volume, estimated 1RM |
| Data | SwiftData local cache + outbox, Supabase Postgres with RLS, last-write-wins sync, offline-first |
| Accounts | E-mail + password (Supabase Auth), persistent session, sign-out, account deletion, **Demo mode** without any backend |
| System | Live Activity + Dynamic Island with quick actions (App Intents), home-screen widget, HealthKit (steps, active energy, body mass – read only), daily reminder |
| Nutrition | Daily totals, recent foods, barcode scanner (VisionKit) → Open Food Facts, search, quick add, manual entry, AI text input with deterministic fallback. Unknown nutrients stay unknown |
| AI | `gemini-parser` Supabase Edge Function (food parsing, exercise alternatives) with structured output and validation on server *and* client |
| Onboarding | First-launch introduction (3 pages that show the core loop + unit/goal choice) |

## Architecture

```
InstanTrack/                  iOS app (SwiftUI, Swift 6, iOS 17+)
  App/                        entry point, AppModel (auth phase, routing), SessionServices (per-user DI)
  Core/Persistence/           SwiftData cache (CachedRecord), outbox (SyncQueueItem), LocalStore, demo seed
  Core/Workout/               WorkoutService (single source of truth), repositories, insights
  Core/DesignSystem, Utilities
  Features/                   Onboarding, Auth, Home, Workout, Exercise, History, Progress, Nutrition, Settings
  Services/                   Supabase auth, Sync, Gemini, OpenFoodFacts, Barcode, HealthKit, LiveActivity, Analytics, Notifications
InstanTrackWidgets/           widget + Live Activity (WidgetKit/ActivityKit)
Shared/Intents/               App Intents compiled into app *and* widget; they forward to WorkoutService
Packages/InstanTrackKit/      pure domain logic + models + exercise library (testable with `swift test`)
supabase/                     migrations, RLS tests, gemini-parser Edge Function
scripts/                      seed generator
```

Key decisions:

* **Local-first.** Every tap writes to SwiftData synchronously and returns. The outbox
  uploads later; nothing waits for the network.
* **One record table locally.** `CachedRecord` stores the exact Postgres row JSON of every
  entity (plus indexed columns). Uploads send the current row; pulls store server rows as-is.
* **Single source of truth.** `WorkoutService` is used by SwiftUI, the Live Activity, the
  widget and App Intents (`WorkoutIntentBridge`). There is no workout logic in the extension.
* **Deterministic engines** (history, progression, conversion, recommendation, nutrition,
  rolling average) live in `InstanTrackKit` and have no UI or network dependencies.
* **AI is optional.** Rules decide the UI; Gemini only interprets ambiguous text, its output
  is validated twice, and the app keeps working when it's unavailable.

## Setup

### Requirements

* Xcode 27 (Swift 6.4) – the project uses file-system synchronized groups (Xcode 16+)
* Node 22.18+ (for tooling and tests); no Docker needed

### 1. App configuration

```bash
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Fill in `SUPABASE_URL` and the **publishable** key (`sb_publishable_…`), and your Apple
team id for device builds. `Config/Local.xcconfig` is git-ignored. Leave it empty to run
the app in Demo mode only. The app refuses `sb_secret_` keys at runtime.

App name, bundle id, App Group and URL scheme live in `Config/Base.xcconfig` only.

### 2. Supabase

The project needs the migrations applied and the Edge Function deployed. With the
Supabase CLI via `npx` (no global install):

```bash
npx supabase login
```

```bash
npx supabase link --project-ref YOUR-PROJECT-REF
```

```bash
npx supabase db push --linked
```

(Supabase CLI 3.x: plain `db push` targets a local stack; `--remote` currently can't read the
keychain login, `--linked` works.) Alternatively paste the files in `supabase/migrations/` (in order) into the SQL editor.

Migrations:

| File | Content |
|---|---|
| `…01_core_schema.sql` | tables, indexes, sync trigger (server `synced_at` cursor + last-write-wins + conflict log) |
| `…02_row_level_security.sql` | grants + RLS policies (SELECT/INSERT/UPDATE/DELETE, `auth.uid() = user_id`, parent ownership checks) |
| `…03_exercise_library_seed.sql` | **generated** by `npm run gen:seed` from the app's JSON library |
| `…04_account_lifecycle.sql` | profile on sign-up, `delete_my_account()` |
| `…05_service_role_grants.sql` | table grants for `service_role` (newer projects don't grant them by default) |

Tables: `profiles`, `exercises`, `custom_exercises`, `workout_sessions`, `workout_exercises`,
`set_logs`, `food_products`, `food_entries`, `body_weight_entries`, `conversion_rules`,
`user_conversion_preferences`, `sync_metadata`, `sync_conflicts`.

### 3. Gemini Edge Function

```bash
cp supabase/functions/.env.example supabase/functions/.env
```

Put your key from Google AI Studio into `GEMINI_API_KEY`, then:

```bash
npx supabase secrets set --env-file supabase/functions/.env
```

```bash
npx supabase functions deploy gemini-parser --use-api
```

(`--use-api` bundles server-side, so no Docker is needed.)

* Models are configured centrally via secrets – change them without redeploying:
  `GEMINI_MODEL` (default `gemini-3.1-flash-lite`) and `GEMINI_FALLBACK_MODEL` (default
  `gemini-2.5-flash-lite`, used once when the primary is overloaded, out of quota or stalls
  longer than `GEMINI_PRIMARY_TIMEOUT_MS`, default 4.5 s). Measured on 2026-11-30 with a
  free-tier key: `gemini-3.8-flash` (newest stable Flash) answered 503 "high demand" / 429 quota,
  `gemini-3.1-flash-lite` ~1.7–3.7 s, `gemini-2.5-flash-lite` ~0.6–0.8 s. `thinkingLevel` is only
  sent to Gemini 3 models. If key or quota is missing, the app falls back to deterministic parsing.
* Auth via `@supabase/server` (`auth: 'user'`), fixed tasks only (no generic proxy), input ≤ 500
  chars, per-user rate limit, timeout + retry with backoff, JSON schema output, server-side
  validation. The key never leaves the server.

### 4. Capabilities

* **HealthKit** (read: steps, active energy, body mass). Asked in context from Settings, never at launch.
* **App Groups** (`group.com.simonhapp.instantrack`) for the widget snapshot.
* **Live Activities** (`NSSupportsLiveActivities`).
* Camera usage for barcode scanning.

With your own team, Xcode registers these automatically (automatic signing).

### Open Food Facts

Barcode lookup and search use the public API directly via `URLSession`
(`world.openfoodfacts.org`), with timeout, retry, rate-limit and not-found handling.
Missing nutrients stay empty and can be entered manually. Data is ODbL licensed.

## Build & test

```bash
xcodebuild -project InstanTrack.xcodeproj -scheme InstanTrack -destination 'platform=iOS Simulator,name=iPhone 17' build
```

```bash
xcodebuild test -project InstanTrack.xcodeproj -scheme InstanTrack -destination 'platform=iOS Simulator,name=iPhone 17'
```

```bash
cd Packages/InstanTrackKit && swift test
```

```bash
npm install && npm run test:rls && npm run test:functions
```

`npm run test:remote` talks to the project in `.env` and creates (then deletes) two
temporary users – run it deliberately after schema or function changes.

| Suite | Count | Covers |
|---|---|---|
| `InstanTrackKitTests` (`swift test`) | 68 | lastPerformance, suggestNextWeight, calculateVolume, convertWeight, rankExercises, calculateDailyNutrition, calculateRollingAverage, Gemini validation (valid/malformed/missing/invalid), parsers, library, row encoding vs. SQL columns, secret scan |
| `InstanTrackTests` (simulator) | 26 | WorkoutService, outbox/offline/retry/coalescing/LWW, analytics privacy, **full acceptance flow** (bench → switch with conversion → finish → sync → next workout) |
| RLS (`npm run test:rls`) | 15 | real migrations in embedded Postgres (PGlite): own data only, no cross-user reads/writes, parent ownership, LWW, service role, account deletion |
| Edge Function (`npm run test:functions`) | 18 | request validation, schema, result validation, rate limit, retry/timeout, model fallback, thinking-level handling, key handling |
| Remote smoke (`npm run test:remote`) | 11 | **against the real project**: creates 2 temporary confirmed users, app-format upserts, idempotency, null clearing, LWW, cursor pull, RLS between users, `gemini-parser` with a real JWT, account deletion – then removes both users |

## Security

* The app contains only the Supabase URL and **publishable** key; RLS does access control.
* `SUPABASE_SECRET_KEY` and `GEMINI_API_KEY` live only in git-ignored `.env` files / function secrets.
* HealthKit values are never uploaded and never used for analytics; analytics is local and DEBUG-only
  with an allow-list of property keys.
* Logs never contain passwords, tokens, e-mail addresses, health or food values.

## Known limitations

* `GEMINI_API_KEY` is not set yet: `gemini-parser` answers `ai_unavailable` and the app falls back to
  deterministic parsing until the secret is added (see "Gemini Edge Function").
* Sign in with Apple and magic links are not implemented yet (e-mail + password only).
* Pull uses a `synced_at` cursor with `gt` – rows sharing the exact microsecond across a page
  boundary could be skipped (very unlikely; fine for the MVP).
* Interactive Live Activity buttons may require unlocking, as documented by Apple.
* Units: weights are stored in kg; pounds are display/input conversion only.
* Food search uses the Open Food Facts full-text endpoint (rate-limited); results vary in quality.
* The `gemini-parser` per-user rate limit is per function instance (best effort).

## Next steps

1. Add `GEMINI_API_KEY`, then run the cloud acceptance flow on a device.
2. Sign in with Apple.
3. Workout templates / repeat last workout in one tap.
4. Conversion rules tuned with real usage data (`user_conversion_preferences`).
5. TipKit hints in the workout screen, Siri shortcuts for "log 80 by 10".
