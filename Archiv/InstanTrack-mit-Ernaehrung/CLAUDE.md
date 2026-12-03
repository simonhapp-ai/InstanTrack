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

* The plan setup (and the tap onboarding) asks **"Was willst du trainieren?" first** (`TrainingDiscipline`: Kraftsport,
  Calisthenics, Laufen, Hyrox, Ausdauer, Mobility, Teamsport-Athletik; tap order = priority), then place + equipment
  (`AvailableEquipment`, strength vs. cardio/Hyrox stations). The sports live on `profiles.disciplines` and
  `training_plans.disciplines` – changing them in the profile offers `rebuildPlan`, so profile and plan never disagree.
* `PlanGenerator` (InstanTrackKit) builds the plan from goals, days, minutes, equipment, injuries and an optional
  `PlanSplit` (Arnold, PPL, upper/lower, full body; unsuitable splits fall back to the recommendation). Weight training
  only = the classic path; any other mix goes through `SportWeekBuilder` (days per sport by priority, no same family
  twice in a row, long run last; Hyrox = simulation + strength + runs) and `SportSessionBuilder` (blocks with time/
  distance, intensity and paces from the 5-km time). Session days have `PlannedWorkout.blocks` instead of exercises.
* Sessions are run in `SportSessionView` (timed blocks count down, intervals switch to recovery on their own) and saved
  as `SportActivity` (`sport_activities`, via `WorkoutService.logSportActivity`) – they count for calories, calendar
  and the week. Strength and calisthenics stay in `workout_sessions`. A table that is not live yet is skipped by the
  pull (PGRST205) and its rows wait in the outbox.
* `WeekPlanner` re-plans one week (holiday, travel, little time) into `TrainingPlan.weekOverrides`; the goals are never
  changed – they only set priorities. Free text is parsed on device by `WeekWishParser`. Read the plan for a date via
  `plan.forWeek(of:)` / `plan.day(on:)` (display only – always save the base plan).
* Live Activity: weight/reps ± and "Satz fertig" run as `LiveActivityIntent`s through `WorkoutIntentBridge`; the rest
  timer comes from `WorkoutActivityState.restStartedAt/restSeconds`, `staleDate` = end of rest shows "Bereit";
  "Ändern" deep-links to `instantrack://workout/edit`. Keep the lock-screen layout ≤ 160 pt.

## First run & sheets

* First run, in this order: `WelcomeView` (logo slams onto a blurred floor with shadow, dust ring, shake and a
  heavy haptic – only on the very first launch, later the end state; Reduce Motion fades) → "Bereit zum Loslegen" →
  privacy consent as a **system alert** (`PrivacyPolicy.version`; bump after a material change, fill in
  `PrivacyPolicy.controller` before release) → onboarding → profile photo → **account last** ("Sichere deinen
  Fortschritt": Apple, Google, e-mail or "Ohne Konto weiter"). The draft is stashed (`stashOnboarding`) before a
  sign-in so a failed sign-in never jumps to the login screen. No icon bullet lists on these screens.
* The voice onboarding is a guided conversation: `OnboardingQuestion` bundles (basics → goal → training → time &
  equipment → strength → endurance → limitations), each answer parsed with its question as context
  (`GuidedOnboarding`), live green field chips, the microphone runs the whole time (one recognition segment per
  question), the card hops after 5 s of silence and a tap moves on. Typing fallback uses the same questions.
* Permissions are explained before iOS asks (microphone + speech before the voice onboarding, camera on the photo
  step). Photos always via `PhotosPicker` (no library permission). Profile photos stay on the device (`ProfilePhotoStore`).
* One-time tab intros: `TabIntro`; first steps: `FirstStep` + `.firstStepBadge(_:)` (derive "done" from data where possible).
* **Every sheet has a button on the right**: viewers get `.doneButton()` ("Fertig"), editors "Abbrechen" left + save right.

## Navigation (from the UI sketch)

Tabs: Home · Plan · Verstehen · Fortschritt. Home toolbar: food + 7-day progress (left), profile
(right). Settings live in the profile. The body map (`MuscleMapView` + `BodyMapShapes.swift`) is a native
2D vector athlete in SwiftUI (no SceneKit) with **21 fine muscles** (`DetailMuscle`: upper/mid/lower chest,
front/side/rear delts, traps, mid back, lats, lower back, forearms …) in **9 grid areas** (`BodyZone`).
Top bar "Gesamt | Oben | Unten"; swiping (or the button) turns the body; a tap on an area zooms in, the
figure slides aside and the area's muscles appear next to it; tapping one shows only that muscle (the others fade),
the chevron goes one level up, a tap beside the body goes back to the whole body. Colours = the strength profile
(no legend, no week colouring – the week's sets show in the muscle detail). Each fine muscle takes its strength from its own movement families.

## One strength source

* Input is always an exercise + a metric (benchmark, logged set) → `StrengthProfileBuilder` → every exercise.
  Every weighted exercise shows **two metrics** (`ExerciseStrength`): the 1RM as one number and the column
  **"8–12 Wdh. ≈ X kg"** (the 12-rep max on a real step – you manage 8–12 for sure); a known best set is shown
  as it is, its 1RM and 8–12 weight are added. Never below `ExerciseDefinition.minimumLoad` (empty bar, 2 kg
  dumbbell, one stack plate). A known lift moves related families strongly and distant ones a little
  (`affinity`, weighted with the experience prior); reps in reserve count as reps. `StrengthRealismTests`
  keep typical people in realistic gym numbers – extend them when touching standards.
* New exercises calibrate themselves: after the first set the logger shows "0 · 1–2 · 3+ hätte ich noch
  geschafft" (`WorkoutService.calibrate`), stored as `rir` – no pop-up, optional.
* Building a training yourself: `TrainingEntryView` ("Eintragen", Home/Plan/Fortschritt) – dictated or picked,
  parsed on the device by `WorkoutDictation` (no AI), saved via `WorkoutService.logManualWorkout` or started via
  `startWorkout(dictated:)`.
* Lock screen compares **the same set of the last workout** (`compareLabel/compareText`: "Letztes Mal",
  "Satz 1 heute", "Start · geschätzt") → "Heute" with the step to beat it. Body map, bubbles, profile and start weights read the
  same `workout.strengthProfile` – never compute strength anywhere else.
* The voice/typed onboarding parses German number words (`GermanNumbers`) and every value is visible and
  editable on the question card (manual values win). `OnboardingStrengthTransferTests` guards that the
  onboarding preview equals the account.

## UI building blocks

* Screens are `ScrollView` + `CardSection`/`CardRow`, choices are `SegmentTiles`/`TileChoice`/`ChoiceChip`.
  Remaining `List`/`Form` screens use `.themedList()` until they are rebuilt.
* Food search uses the new Open Food Facts search (`search.openfoodfacts.org`); hits without nutrition values
  load them by barcode on tap.

Debug screenshots without tapping: launch with `-uiPreview home|plan|understand|progress|profile|week|nutrition|nutrition-history|calendar|workout|onboarding|week-adjust|week-adjust-preview|plan-adapted|plan-sports|plan-setup|sport-session|welcome|login|intro-<plan|understand|progress>|entry`
(onboarding stages: `onboarding-tap|anchors|voice|voicedemo|confirm|final|photo|account`, `tap` starts on the sport step; body map: `understand[-<zone>[-<muscle>]]`, e.g. `understand-chest-upperChest`; profile pages: `profile-goal|personal|settings`).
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
