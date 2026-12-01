# InstanTrack – engineering rules

Product thesis: *You train. We remember everything.* The app must feel like a fast personal
training assistant, never like a database.

## Non-negotiables

1. **Local first.** A set is saved to SwiftData before anything else. Never `await` the network
   before updating the UI. Sync happens via the outbox (`LocalStore` → `SyncEngine`).
2. **Single source of truth.** All workout mutations go through `WorkoutService`. SwiftUI, the
   Live Activity, the widget and App Intents (`Shared/Intents`, via `WorkoutIntentBridge`) must
   not duplicate workout logic.
3. **Core UX beats features.** Logging a set = 1–2 taps. Last performance is visible without
   navigation. No unnecessary modals, confirmations or spinners in the workout flow.
4. **Conversion is an estimate.** Own history of the target exercise always wins. Estimated
   values are labelled as such and always editable.
5. **No invented data.** Unknown nutrition values stay `nil`/"unknown". Gemini never produces
   nutrition values or training data; its output is validated before use.
6. **AI is optional.** Everything works without Gemini; deterministic rules decide the UI.
7. **The app knows your general strength and endurance.** `StrengthProfileBuilder` (InstanTrackKit)
   turns history, benchmarks and the experience level into a profile and applies it to every
   exercise. Priority for starting weights: own history → conversion from today's set → strength
   profile. Always show the source (aus deinem Training / aus deinen Angaben / geschätzt).
8. **UI language is German.** Exercise names via `ExerciseDefinition.title` (German `display_name`),
   never `.name` (stable English key) in views.
9. **Apple Health: only steps and sleep** for now (asked in onboarding). Ask before adding types.

## Security

* iOS app: Supabase URL + **publishable** key only (from `Config/Local.xcconfig`, git-ignored).
  Never put `sb_secret_…`/service-role keys or `GEMINI_API_KEY` into Swift, Info.plist, the
  widget, logs or git. `.env` files are git-ignored; `SecurityScanTests` scans the repo.
* Every user table has RLS (`auth.uid() = user_id`) – add policies + RLS tests for new tables.
* HealthKit data stays on device: no upload, no analytics. Analytics properties are allow-listed.
* Logs: no passwords, tokens, e-mails, health/food/body values (`AppLog`, `privacy: .private`).

## Data & sync

* Domain types in `InstanTrackKit` are also the Supabase row format (snake_case `CodingKeys`).
  Changing a field = change the type, the migration and the RLS tests together.
* Client generates UUIDs; uploads are idempotent upserts on `id`; deletes are soft (`deleted_at`).
* Payloads go through `SyncCoding.encodeRow`, which sends every column (cleared optionals as
  explicit `null` – PostgREST upserts only touch columns present). New row fields need
  `CodingKeys: CaseIterable` entries; `SupabaseRowTests` checks them against the migration.
* `updated_at` (client) decides last-write-wins; `synced_at` (server trigger) is the pull cursor.
* Schema changes only as new files in `supabase/migrations/` – never edit applied migrations,
  never create tables in the dashboard. Regenerate the seed with `npm run gen:seed` after editing
  `Resources/exercise_library.json` or `conversion_rules.json`.
* Edge Functions use `npm:@supabase/server@1` with `withSupabase({ auth: 'user' })` – see the
  `supabase-server` skill. No legacy anon/service-role keys.
* Gemini: model + fallback come from secrets (`GEMINI_MODEL`, `GEMINI_FALLBACK_MODEL`); quota
  errors (429) are never retried on the same model. Re-measure latency before changing defaults.

## Code style

* Swift 6, app targets default to `MainActor` isolation; mark pure/network types `nonisolated`.
* Feature folders, small services behind protocols, dependency injection via `SessionServices`.
  No god objects, no third-party dependencies beyond `supabase-swift` without a strong reason.
* Pure logic goes into `InstanTrackKit` with XCTest coverage.
* UI: native SwiftUI, semantic colors, Dynamic Type, VoiceOver labels, ≥44 pt targets, spring
  animations only where they guide attention, respect Reduce Motion.
* **One coherent look (Duolingo/Yazio-like, see `DesignSystem.swift`):** brand orange from the logo
  + `Theme` tokens only, SF Rounded, flat colours (no gradients, no glow shadows), cards via
  `Card`/`cardSurface()` (2 pt outline), every control is a 3D key with a darker bottom edge:
  `.primary`, `.secondary`, `.success`, `.chunky(…)`, `.tile(selected:)`, `.chunkyCircle()`;
  progress via `ChunkyProgressBar`/`ProgressRing`. No ad-hoc button backgrounds. Animation curves come
  from `Theme.Motion` (`standard`, `focus`, `flip`, `step`), colours/radii from `Theme` – no local magic numbers.
* **Tasteful, non-blocking gamification.** Allowed: food and training streaks, daily macro/volume
  progress rings, subtle PR celebrations (short glow + haptic on a new best), milestone cards in
  the workout summary, the coach/mascot on resting/overview screens (Home, Nutrition – never in
  the set logger). Forbidden: blocking popups during a workout, extra mandatory taps, cluttered
  screens. Streak/trend/PR logic is deterministic and lives in `InstanTrackKit`.

## Energy & calendar

* Calories/macros come from `EnergyTargetEngine` (InstanTrackKit) via `EnergyService` / `session.energyGoal(on:)`:
  desired body weight → direction and pace, plus that day's steps (Health, or typed – typed wins), training
  minutes from finished workouts (≤ 180/day) and extra activity. `profile.calorieTarget` set = manual mode.
  Never read `profile.calorieTarget` directly in views – always go through `energyGoal`.
* Colour rule: **food = orange (`Theme.accent`), training = blue (`Theme.training`)** – calendar dots, rings, stats.
  Macro tags: protein green, carbs gold, fat orange (`MacroTag.color`).

## Plans & adapted weeks

* `PlanGenerator` (InstanTrackKit) builds the plan from goals, days, minutes, equipment, injuries and an optional
  `PlanSplit` (Arnold, PPL, upper/lower, full body; unsuitable splits fall back to the recommendation).
* `WeekPlanner` re-plans one week (holiday, travel, little time) into `TrainingPlan.weekOverrides`; the goals are never
  changed – they only set priorities. Free text is parsed on device by `WeekWishParser`. Read the plan for a date via
  `plan.forWeek(of:)` / `plan.day(on:)` (display only – always save the base plan).
* Live Activity: weight/reps ± and "Satz fertig" run as `LiveActivityIntent`s through `WorkoutIntentBridge`; the rest
  timer comes from `WorkoutActivityState.restStartedAt/restSeconds`, `staleDate` = end of rest shows "Bereit";
  "Ändern" deep-links to `instantrack://workout/edit`. Keep the lock-screen layout ≤ 160 pt.

## Navigation (from the UI sketch)

Tabs: Home · Plan · Verstehen · Fortschritt. Home toolbar: food + 7-day progress (left), profile
(right). Settings live in the profile. The body map (`BodyMapView` + `BodyMapShapes.swift`) is a native
2D vector athlete in SwiftUI (no SceneKit): Vorne ↔ Hinten flip (`rotation3DEffect`, swipe), Oben/Unten
zoom with tilt; modes `.weeklyVolume` (Verstehen) and `.strengthProfile` (onboarding, profile). Regions
are `BodyMapRegion` (InstanTrackKit) and map to `MuscleGroup` – every group must stay tappable.

Debug screenshots without tapping: launch with `-uiPreview home|plan|understand|progress|profile|week|nutrition|nutrition-history|calendar|workout|onboarding|week-adjust|week-adjust-preview|plan-adapted`
(onboarding stages: `onboarding-tap|anchors|voice|confirm|final`; body map: `understand-<front|back|upper|lower>[-<muscle>]`).
After every UI change render the affected previews in light **and** dark mode and look at them.

## Verify after every change

```bash
cd Packages/InstanTrackKit && swift test
xcodebuild test -project InstanTrack.xcodeproj -scheme InstanTrack -destination 'platform=iOS Simulator,name=iPhone 17'
npm run test:rls && npm run test:functions
# against the real project (creates + deletes 2 temporary users), after schema/function changes:
npm run test:remote
```

Supabase CLI 3.x: run CLI commands in the user's terminal (login token is in the keychain);
`npx supabase db push --linked --yes`, `npx supabase functions deploy <name> --use-api --yes`.
