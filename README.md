# InstanTrack

**You train. We remember everything.**

InstanTrack is a native iOS workout tracker built around *training continuity*: open an
exercise and last time is already there – weights, reps and a sensible next step –
no matter which plan, gym, exercise or machine you use today. Logging a set is one tap,
switching exercises gives an honest estimated starting weight, and everything is stored
locally first and synced to Supabase in the background.

This is the first MVP draft. See [Known limitations](#known-limitations).

## What's in the MVP

The UI is German and follows the hand-drawn layout: **Home · Plan · Verstehen · Fortschritt**,
profile button top right, food tracking and 7-day progress top left.

| Area | What works |
|---|---|
| **Strength & endurance profile** (core) | From a few benchmark lifts (or just the experience level) and your logged sets the app estimates your strength per movement family (bench, squat, hinge, rows, …) and applies it to **every** exercise – including ones you never did (e.g. bench 80×8 → incline dumbbell press ≈ 24 kg/hand × 10). Endurance from 5 km time / push-ups / pull-ups / plank (VO2max estimate, easy pace, rep targets). Sources are always shown (history / your input / estimated) |
| Onboarding | Choose: **speak for 20 s** (on-device `SFSpeechRecognizer` de-DE, waveform + live text; only the text ≤ 500 chars is used – parsed on device by `OnboardingTextParser`, or by the `onboarding_profile` AI task when signed in) → "Habe ich dich richtig verstanden?" with editable chips; or **tap 4 steps** (goal & experience · place, days, limitations · optional strength anchors with live profile · result). Also captured: focus (Oberkörper, Beine & Po, Core, Haltung), equipment at home / on the road, minutes per session and the split – by tap or from the spoken text; the result shows the week the app built. The result shows the strength body map with example start weights, "Woher kommen deine Werte?", optional Apple Health (steps + sleep) and **"Meinen Plan starten"** (local, plan generated, straight to Home) |
| Plan | Deterministic, evidence-based generator: 1–3 days full body, 4 upper/lower, 5 upper/lower + PPL, 6 PPL×2 – or the user's split (**Arnold split**, PPL, upper/lower, full body); weekly effective sets per muscle inside the experience target (6–10 … 12–16, secondary muscles count ½), junk volume trimmed, compounds before isolation; equipment filter, injuries, preferences, sub-goals. Big LOS button starts today's workout with everything pre-filled |
| Adapted weeks | **"Woche anpassen"**: type or dictate what is different ("Urlaub: nur 2× ins Gym, sonst Calisthenics, Klimmzugstange im Park") or tap Gym / Körpergewicht / Pause per day, this or next week. `WeekPlanner` keeps the goals (e.g. Fokus Oberkörper + Maximalkraft): heavy lifts stay on gym days, focus muscles first and as often as possible, body-weight variants of the same movement, extra focus work where time is left, low-priority work dropped first. Preview: share of the usual volume for the focus, sets per muscle before → this week, the new days with swaps and why. Stored on the plan (synced), used by LOS, Home and the month calendar |
| Workout core | Last performance + "Heute empfohlen" (double progression with the planned rep range) without navigation, **one tap = the prepared set** (button shows the values), inline steppers, quick text entry, rest timer with target (non-blocking, haptic when ready), inline **PR badge** + haptic, "Gerät besetzt?" alternatives with converted start weight inline (1 tap), one-tap finish → rewarding summary (PRs, week ring, streak, volume comparison, milestones) |
| Motivation | Tasteful, non-blocking: food streak 🔥 and 7-day trend arrow (up/steady/down) top left on Home, calorie/protein/training rings, a small coach with context-based tips on Home and Nutrition (never in the set logger), weekly training streak |
| Verstehen | Native **2D vector body map** in SwiftUI: Vorne ↔ Hinten as a 3D card flip (also by swiping), Oben/Unten zoom with tilt, generous tap targets, VoiceOver per muscle group, Reduce Motion cross-fades; tapping a muscle focuses it (figure slides and turns to the free side) and opens an in-map bubble: strength as **% of the biological limit for the body-weight class** (2 × intermediate standard; an average well-trained lifter ≈ 70 %), the three main exercises with estimated start weights + source, and an edit button for more precise data (reference lifts + body weight); weekly volume heat map (0 / 1–5 / 6–10 / 10+ sets) with a focus card (sets, recovery, key exercises with personal start weights). The same component shows strength tiers in onboarding and profile. Search with articles and a short Gemini answer; 12 articles with category illustrations and interactive mini diagrams (`::: visual …` blocks) |
| Fortschritt | Multi-exercise charts (top weight / est. 1RM / volume), **manual history entry** for past training, body weight with 7-day average, workout history; 7-day sheet |
| Profile | Current program (goal, until date), personal data, strength & endurance, bio-age calculator, settings, privacy, sign out, delete account |
| Data | SwiftData local cache + outbox, Supabase Postgres with RLS, last-write-wins sync, offline-first; local profile without account |
| System | Live Activity + Dynamic Island: workout timer, **rest countdown** ("Bereit für Satz N" when it ends), weight ± and reps ±, "Satz fertig", next exercise and **"Ändern" (opens the app at the set)** – all through App Intents into the one `WorkoutService`; home-screen widget, HealthKit **steps + sleep only** (read), daily reminder |
| Nutrition | Top level: type what you ate ("250 g Magerquark und 1 Banane"), scan, search, **re-log a recent food with one tap** (recent foods as buttons with hanging *proteinreich / kohlenhydratreich / fettreich* tags); tapping the today hero opens the **history** (week strip, day vs. that day's goal, entries per meal); quick add, manual entry, AI text input with deterministic fallback |
| Calories & macros | **Calculated by the app from the desired body weight** (most people don't know a calorie target): Mifflin-St Jeor × 1.2 + steps above 3 000 (Apple Health automatically, or typed) + logged training minutes + extra activity, then −0.5 %/week body weight to lose or +0.25 %/week to gain; protein 2.2 g/kg (losing) or 1.8 g/kg, fat ≥ 0.8 g/kg / 25 %, carbs the rest. "Dein Bedarf heute" shows every term; own numbers in the profile override it. Manual steps stay on the device |
| Month calendar | The streak badge opens "Dein Monat": per day an **orange dot for food and a blue dot for training** – filled = reached, half = tracked but off target, hollow = today still open, faint = missed; tap a day for details. Fed automatically from the food log, workouts and the plan |
| AI | `gemini-parser` Edge Function: food parsing, exercise alternatives, short explanations – structured output, validated on server *and* client |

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
| `…03_exercise_library_seed.sql` | first library seed (generated) |
| `…04_account_lifecycle.sql` | profile on sign-up, `delete_my_account()` |
| `…05_service_role_grants.sql` | table grants for `service_role` (newer projects don't grant them by default) |
| `…06_fitness_profile_and_plans.sql` | onboarding fields on `profiles`, `training_plans` (+ RLS) |
| `…07_content_update.sql` | **generated**: German exercise names, equipment needs, 10 home exercises, `articles` |
| `…08_content_update.sql` | **generated**: cleaned-up library (`is_retired`, muscle mapping, rep targets), conservative conversion rules (German), 12 rewritten articles |

Tables: `profiles`, `exercises`, `custom_exercises`, `workout_sessions`, `workout_exercises`,
`set_logs`, `food_products`, `food_entries`, `body_weight_entries`, `conversion_rules`,
`user_conversion_preferences`, `training_plans`, `articles`, `sync_metadata`, `sync_conflicts`.

Content (exercise library, conversion rules, articles) lives in
`Packages/InstanTrackKit/Sources/InstanTrackKit/Resources/*.json`. After editing, generate a **new**
migration – applied migrations never change:

```bash
npm run gen:seed -- supabase/migrations/<yyyymmddhhmmss>_content_update.sql
```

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

* **HealthKit** – read **steps and sleep only** (more later). Asked in the onboarding (optional) or from Home/Settings.
* **App Groups** (`group.com.simonhapp.instantrack`) for the widget snapshot.
* **Live Activities** (`NSSupportsLiveActivities`).
* Camera usage for barcode scanning.

With your own team, Xcode registers these automatically (automatic signing).

### App icon & logo

The icon is a layered Icon Composer document (`InstanTrack/Resources/AppIcon.icon`, Liquid Glass on
iOS 26+; Xcode derives the flat icons for iOS 17/18). It is generated from one geometry together with
the flat logo (`design/app-icon/InstanTrack-logo.svg`) and the SwiftUI `LogoMark`:

```bash
npm run gen:icon
```

Previews of all variants (light, dark, tinted, clear) are in `design/app-icon/`; render them with
Xcode's `ictool` (`Icon Composer.app/Contents/Executables/ictool … --export-image`).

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

* Without `GEMINI_API_KEY` (or when Gemini is overloaded) `gemini-parser` answers `ai_unavailable` and
  the app falls back to deterministic parsing – AI is always optional.
* Sign in with Apple and magic links are not implemented yet (e-mail + password only).
* Pull uses a `synced_at` cursor with `gt` – rows sharing the exact microsecond across a page
  boundary could be skipped (very unlikely; fine for the MVP).
* Interactive Live Activity buttons may require unlocking, as documented by Apple.
* The body map is a stylised 2D vector athlete (front/back), not a medical anatomy chart; forearms and
  adductors are drawn but have no `MuscleGroup` of their own.
* Voice onboarding: without an account there is no user JWT, so the first run parses speech on the
  device (`OnboardingTextParser`); the AI task `onboarding_profile` is used when signed in.
* Strength standards and the bio-age calculator are rough population heuristics – always shown as estimates.
* UI is German only (no localisation catalog yet); weights use the German decimal comma ("82,5").
* Units: weights are stored in kg; pounds are display/input conversion only.
* Food search uses the Open Food Facts full-text endpoint (rate-limited); results vary in quality.
* The `gemini-parser` per-user rate limit is per function instance (best effort).

## Next steps

1. Run the onboarding with real values and the cloud acceptance flow on a device.
2. Sign in with Apple.
3. Workout templates / repeat last workout in one tap.
4. Conversion rules tuned with real usage data (`user_conversion_preferences`).
5. TipKit hints in the workout screen, Siri shortcuts for "log 80 by 10".
