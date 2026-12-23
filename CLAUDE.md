# InstanTrack – engineering rules

Product thesis: *Snap it. Done.* Free food, drink and micronutrient tracker of the Instan series
(sibling of **InstanTrain**, later connected to it). Tracking must be fast and fun – never a database.

## Shape of the app

* Three tabs in the **native** `TabView` (Liquid Glass on iOS 26), Snapchat-like: **Tagebuch** (left) · **Erfassen**
  (centre – the app always starts here, `AppModel.tab = .capture`) · **Freunde** (right). Over the camera the whole
  app is dark (`preferredColorScheme` on the `TabView` while `.capture` is selected); a chat hides the tab bar.
* Top bars use InstanTrain's toolbar keys (`ToolbarKeys.swift`: `.toolbarKey`, each item its own capsule via
  `KeyToolbarItem`, never inside the iOS 26 glass pill). Tagebuch: calendar + your own flame (`StreakKey`) left,
  profile right; Freunde: add friend + profile right. **Profile only lives there** (`ProfileKey` → `isProfilePresented`).
* **Erfassen** = big camera. Top right flash (camera modes only), hamburger menu (modes), gallery. Modes are lenses next to the shutter (`ModeCarousel`), swipe or menu: **Foto** · **Barcode** (same
  camera + frame) · **Sprechen** (big mic = shutter, transcript below, typing too) · **Suchen** (library + Open Food Facts).
* First part ends in the draft (`AppModel.draft`); second part is `ReviewView`: macros → micros (top 5 by %NRV,
  `MicroRanking`, expandable pill) → foods (edit/remove) → **Senden an** (Tagebuch always, friends, Feed "bald").

## Non-negotiables

1. **Local first.** Everything is saved in `LocalStore` (one JSON file, debounced) before anything else. Never `await`
   the network before updating the UI. Outgoing chat messages go through `AppData.outbox` (`AppModel.flushOutbox`).
2. **Single source of truth.** All mutations go through `AppModel`. Pure logic lives in `InstanTrackKit` with tests.
3. **Core UX:** logging = photo + "Weiter" + "Senden". No modals or confirmations in between. Friends of the last
   check-in are preselected.
4. **No invented data.** Unknown nutrients stay `nil`. Library values are reference values ("Richtwert"), Open Food Facts
   values are "Produktangabe", AI values are "geschätzt" – the source is always visible and every amount is editable.
   AI only names foods + grams; the library wins over AI nutrition values (`FoodResolver`, only on `FoodLibrary.exactMatch`; loose names go into `similar` in
   `food_library.json`, which only the search uses). AI output is validated.
   * Photos are taken apart: everything visible on its own is its own entry (prompt in `food-photo/validate.ts`). What the AI only
     suspects (`sure: false`, e.g. oil) is offered under "Auch dabei?", never logged by itself.
   * While a photo is recognised, `FoodLoadingView` is the only thing on screen (same for all three ways, no half results):
     the bar follows `LoadingCurve` (medium → fast → slow, never full by itself) and fills quickly when the result is there.
   * Amounts come with a range. `PortionLearner` (Kit) learns from the diary on the phone, without AI training: your corrections →
     (hard to see) your usual amount → the usual portion → the AI's middle. `LoggedFood.estimate` keeps the AI's own number.
5. **AI is optional and free.** Photos: Apple Foundation Models where the iPhone has Apple Intelligence (iOS 27), then
   Gemma 4 on Cloudflare (`AppModel+PhotoAI` → edge function `food-photo` in the InstanTrain repo; only with account **and**
   `photoAIConsent`, asked once as a card below the result, daily limits, any failure is silent), otherwise Apple's Vision classifier (`VisionFoodClassifier` → `PhotoLabelMapper` in Kit: reliable labels go on the plate,
   vague ones are one-tap suggestions, amounts are the usual portion). Text: Foundation Models or `FoodTextParser`.
   Vision does not run in the simulator. No Gemini free tier (its terms exclude EU end users), no Llama vision (no EU licence).
   The Cloudflare token is a function secret, never in the app. Server models plug in behind `FoodRecognizer`.
6. **Permissions are asked once, at the start** (`PermissionsStep`: camera, mic + speech, notifications, Health) – never
   in the middle of tracking. Denied → a calm hint with "Einstellungen öffnen".
7. **Apple Health: read only** steps, active energy, workouts. Ask before adding types. Health data never leaves the device:
   `MovementStore` is its own file, excluded from backups; check-ins to friends use the base goal, never the flexible one.
8. **UI language is German.**

## Flexible daily goal (`EnergyBudget`, Kit)

* **Base goal** (`data.goals`) = Mifflin-St Jeor × `EverydayActivity` (work/home only, no steps, no sport) ± weight goal.
  **Goal of a day** = `model.goals(on:)` = base + steps + sport. Use it everywhere a day is judged; `model.goals` is only the base.
* Nothing counts twice: sport without resting energy (`Activity.extraKcal`), steps during a workout only as sport, a workout
  logged by hand wins over the same kind from Health. Extra energy goes to carbs and fat, protein stays.
* `profile.everyday == nil` = installed before the flexible goal: the old goal stays until `FlexibleGoalCard` is answered.
* Results are fixed in `settledDays` when goals change and after 7 days (movement is not in the backup), so no flame breaks later.

## Camera (never blocks, always open)

* One `CameraController.shared` for the whole app; it starts with the app and keeps running behind the other tabs. All
  session work lives in `CameraCore` on its queue – never touch an `AVCaptureSession` on the main thread. One preview view,
  attached before the session starts and then only moved.
* `SpeechTranscriber.stop()` is a no-op without a running microphone; the audio session is switched on its own queue.

## Account, friends & chat (server)

* **No own Supabase project:** InstanTrack uses **InstanTrain's** project (`Config/Base.xcconfig`, publishable key only),
  one **Instan account** for both apps. Tables in the schema **`track`** (`track.profiles`, `track.friendships`,
  `track.messages`, bucket `track-chat`). **Migrations and RLS tests live in the InstanTrain repo**
  (`../InstanTrain/supabase/migrations`, `supabase/tests/rls/track.test.mjs`) – never add a `supabase/` folder here.
* **Only the social part goes to the server** (plus a food photo for recognition with consent, never stored). Diary, goals, water, activities stay on the phone (`LocalStore`, in the
  user's iCloud device backup). The server gets: display name, friend code, friendships and messages to friends.
* `SocialBackend` (protocol) → `SupabaseSocialBackend`; tests use `FakeBackend`. Sign-in: Apple, Google, e-mail
  (`SignInSheet`), only needed for friends – never a gate for tracking.
* Friends via an 8-character **friend code** (`track.add_friend`, both sides at once) or the link
  `instantrack://freund/CODE` (`AppModel.handle(url:)`). Demo friends (`isDemo`) never reach the server.
* **`track.messages` is a delivery queue, not a history:** the recipient's app fetches a message (`syncSocial`), stores
  it on the phone, then deletes row + photo on the server (`acknowledge`). Unfetched messages expire after 7 days; the
  sender's app cleans them up (`cleanUpExpired`). Wire format = `WireMessage` (Kit); photo path
  `<sender>/<message>.jpg` lowercase, ≤ 1 024 px JPEG ≤ 380 KB without metadata (`PhotoStore.chatJPEG`).
* **Snapchat-like chat** (`ChatRetention`, Kit): received messages wait closed ("Tippen zum Öffnen"), sent ones count as
  seen once shown; seen + not saved = gone when the chat closes (and at launch), received photos too. Long press =
  "Im Chat speichern" (only on this phone, no limit – it costs no server space). Flame records survive the messages
  (`AppData.sentSlots`, `friendDays` via `FlameLog`).
* **Messages as cards** (`CheckInCard`): with a photo = picture + nutrition values attached (`NutritionStrip`: kcal, protein,
  carbs, fat, share of the day), a tap on the title shows the foods; without a photo = the list of foods with the values as its
  sum. `CheckInSnapshot.items` (≤ 8, unknown kcal stay `nil`) travels in the message body (limit 4 KB).
* **Reactions** (`MessageReaction`, long press on someone else's message → `ReactionBar` right above it, saving is in the same
  bar): one per person, the same emoji again takes it back. They travel as messages of kind `reaction` and attach to the target;
  if my message already vanished here, a line tells me (`ChatMessage.Kind.reacted`).
* **Groups** (`ChatGroup`, `AppModel+Groups`, up to 10 people): a chat's key is `ChatMessage.friendID` = friend **or** group id,
  `senderID` = who wrote it. The server distributes (`track.send_to_group`, one row per member, shared `message_id`, one photo
  that the last member deletes). Members see each other's names without being friends; you only add your own friends.
  A check-in to a group also counts for the flames with friends in it; groups have no flame of their own.
* A message the server will never take (`BackendError.rejected`) leaves the outbox, so it never blocks the others.
* Sync runs at launch, when the app becomes active, on the Freunde tab (pull to refresh) and every 15 s in an open chat.

## Flames (deterministic, `FlameEngine`)

* A day counts for a friendship when **both** sent each other **all three check-ins** (Morgen < 11 h, Mittag < 17 h,
  Abend) **and** both reached their goal (`GoalRule`: kcal 85–110 %, protein ≥ 80 %).
* Each person has **1 freeze per week** (Mon–Sun) that covers their own missed day automatically, independent of the friend.
* Today never breaks a flame; it adds once both are done. No flame yet → a miss uses no freeze.
* Demo friends (`isDemo`) are for trying it out without an account; their side is simulated in `AppData.friendDays`.
  The first real friend removes them.

## Design

Same system as InstanTrain (`DesignSystem.swift`): flat colours, 2 pt card outlines, 3D keys with a darker edge, SF Rounded.
Brand **pink** (`AccentColor`) + **turquoise** (`Theme.teal`). Macros: kcal pink, protein turquoise, carbs gold, fat violet.
Flames orange (`Theme.flame`), freeze blue, water blue. No gradients, no glow.

## Debug screenshots

Launch with `-uiPreview capture|capture-barcode|capture-voice|capture-search|photo|photo-consent|photo-parts|photo-loading|review|profile|profile-account|diary|everyday|calendar|social|social-account|add-friend|chat|chat-react|group|group-new|group-info|welcome|onboarding-goals|permissions`.
After every UI change render the affected previews in light **and** dark mode and look at them.

## Verify after every change

```bash
cd Packages/InstanTrackKit && swift test
xcodebuild test -project InstanTrack.xcodeproj -scheme InstanTrack -destination 'platform=iOS Simulator,name=iPhone 17'
# after server changes (in ../InstanTrain):
npm run test:rls && npm run test:remote
```

## Security

* Only the Supabase **publishable** key may ever go into `Config/`. No secret/service-role keys or AI keys in
  the app, logs or git. Every `track` table gets RLS + tests (in the InstanTrain repo). Photos stay on the device
  until sent, and on the server only until the friend's app fetched them.
