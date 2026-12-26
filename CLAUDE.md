# InstanTrack – engineering rules

Product thesis: *Snap it. Done.* Free food, drink and micronutrient tracker of the Instan series
(sibling of **InstanTrain**, later connected to it). Tracking must be fast and fun – never a database.

## Shape of the app

* Three tabs in the **native** `TabView` (Liquid Glass on iOS 26), Snapchat-like: **Tagebuch** (left) · **Erfassen**
  (centre – the app always starts here, `AppModel.tab = .capture`) · **Freunde** (right). Over the camera the whole
  app is dark (`preferredColorScheme` on the `TabView` while `.capture` is selected); a chat hides the tab bar.
* Top bars use InstanTrain's toolbar keys (`ToolbarKeys.swift`: `.toolbarKey`, each item its own capsule via
  `KeyToolbarItem`, never inside the iOS 26 glass pill). Tagebuch: your own flame + calendar in one key (`StreakKey`) left,
  profile right; Freunde: add friend + profile right. **Profile only lives there** (`ProfileToolbarItem`: the one key in the
  system's Liquid Glass, as in InstanTrain; its red "!" is the system badge on iOS 26, anything drawn inside gets clipped → `ProfileSheet`,
  two pages "Profil" (picture, name, numbers, account, InstanTrain, AI, legal) and "Ziele" (everything about the daily goal)).
* **First run:** welcome → goals → permissions → account last, always with "Ohne Konto weiter" (App Store guideline 5.1.1).
* **Erfassen** = big camera, flash and gallery top right. Modes are lenses with their name below (`ModeCarousel`, swipe or tap):
  **Barcode** · **Foto** (start) · **Sprechen** (hold the lens, see "Speech") · **Suchen** (library + Open Food Facts).
* Photo, speech and typing share **one flow** (`MealFlowView`): "Dein Essen" (`MealAnalysisView`: result, spoken text editable) →
  pushed "Dein Teller" (`ReviewView`: macros → foods → micros → **Senden an**: Tagebuch always, friends, groups). The plate is `AppModel.draft`.
* **Correcting is as quick as logging** (the AI is never always right). "Fehlt etwas?" (`FoodAddCard`) stands right below the foods – result, plate and
  every meal in the diary: type, tap, the page stays. The amount is the typed one (`FoodPhrase`: "200 g Reis", "2 Äpfel"), else your usual one, else a portion.
  `AmountSheet`: another food on top (`FoodSwapCard`), then the amount, then **Eigene Werte** per 100 g (`OwnValuesCard`). Nothing found → "selbst anlegen".
  Own foods are `FoodItem.own` (source `.custom`, one per name or barcode); they win over library and AI for exactly that name. One search: `FoodSearch`.
* **Tagebuch** shows one summary card (left today, three macros) and the meals; water, movement and micronutrients are one line each
  under "Mehr vom Tag" (`DayExtrasCard`, one open at a time). InstanTrain's box is in the profile. Do not add cards to the diary.

## Navigation rules (the same everywhere)

* **⌄ unfolds** right below, the whole row is the key (`FoldHeader`) · **› opens a page**.
* Every sheet has a grabber and a button with a word (Fertig/Abbrechen); one main key at the bottom, never the same action twice.
* Removing is a visible bin, never only a long press or a swipe.

## Speech (hold to talk)

* Records exactly while the lens is held: haptic on start/stop, red dot, running time, level bars. Releasing evaluates at once.
  The lens is no `Button` (it swallows the hold, `HoldGesture`). A short tap shows the hint; VoiceOver taps to start/stop.
* **Nothing said may get lost.** iOS 26: `DictationSession` (Apple's dictation engine). Otherwise `SFSpeechRecognizer`, which starts over
  with an empty text after a pause without telling → `TranscriptAssembler` (Kit). `AudioFeed` keeps the audio while no recogniser is
  connected or when one failed; `finish()` waits for the last words. InstanTrain has copies of these three files – change both.
* Apple's recogniser does not run reliably in the simulator: `-uiPreview voice-file -speechFile <wav>` imitates it (restart after pauses).

## Non-negotiables

1. **Local first.** Everything is saved in `LocalStore` (one JSON file, debounced) before anything else. Never `await`
   the network before updating the UI. Outgoing chat messages go through `AppData.outbox` (`AppModel.flushOutbox`).
2. **Single source of truth.** All mutations go through `AppModel`. Pure logic lives in `InstanTrackKit` with tests.
3. **Core UX:** logging = photo + "Weiter" + "Senden". No modals or confirmations in between. Preselected are the
   people of the last check-in that was *sent* plus the chat whose camera key was used (`suggestedRecipients`; first time: that chat, or everybody).
   After adding or sending, search and keyboard are gone. One list never shows the same food twice (equal ids leave a gap in a `LazyVStack`).
4. **No invented data.** Unknown nutrients stay `nil`. The source is always visible ("Nährwerttabelle BLS", "Produktangabe",
   "geschätzt") and every amount **and food** is editable (`AmountSheet`, `FoodSwapCard`).
   Order (`FoodLibrary.identify`): everyday foods (`food_library.json`, values from the table via `bls`) → known products → **food table**
   (`FoodTable`, `Resources/bls.tsv`: BLS 4.0, 7,140 foods, CC BY 4.0, built by `scripts/build_food_table.py`) → the AI's own values.
   The AI only names foods + grams. Loose names go into `similar`, which only the search uses. AI output is validated. Measure real
   photos with `npm run eval:food` in the InstanTrain repo before changing the prompt.
   * Photos are taken apart: everything visible on its own is its own entry (prompt in `food-photo/validate.ts`). What the AI only
     suspects (`sure: false`, e.g. oil) is offered under "Auch dabei?", never logged by itself.
   * While a photo is recognised, `FoodLoadingView` is the only thing on screen (same for all three ways, no half results):
     the bar follows `LoadingCurve` (medium → fast → slow, never full by itself) and fills quickly when the result is there.
   * **The AI estimates the amount** (counts pieces, never "a usual portion"); the app never caps it or replaces it with a standard
     portion. `PortionLearner` (Kit) only learns from the diary on the phone: your corrections → (hard to see) your usual amount.
     `LoggedFood.estimate` keeps the AI's own number.
5. **AI is optional and free, and only the good one.** Photos and spoken/typed text go to Gemma 4 on Cloudflare (`AppModel+PhotoAI` →
   edge function `food-photo` in the InstanTrain repo; only with account **and** `photoAIConsent`/`textAIConsent`, daily limits).
   **Never bring back Apple's Foundation Models or Vision classifier for food** (too unreliable, decided Dec 2026). Without the server a
   photo is not guessed: a card says why (`ServerPhotoGap`) with the next step; text falls back to `FoodTextParser` (fixed rules).
   No Gemini free tier (its terms exclude EU end users), no Llama vision (no EU licence). The Cloudflare token is a function secret.
6. **Offline never costs data.** `restoreSession()` throws when it is unknown whether somebody is signed in (offline) – only a real nil signs
   out. A lost session keeps chats and flames (`signOutLocally(keepingChats:)`, `formerAccountID`); signing out by hand removes the chats and is
   confirmed. Block, remove and rename change nothing locally until the server agreed (`throws` + `warn(_:)`, red toast). Photos nobody shows any
   more are deleted (`removeUnusedPhotos`). Tests: `DataSafetyTests`.
7. **Permissions are asked once, at the start** (`PermissionsStep`: camera, mic + speech, notifications, Health) – never
   in the middle of tracking. Denied → a calm hint with "Einstellungen öffnen".
   * **The AI is asked once too**, for photos and text together (`AIConsentPage`), right after signing in (inside `SignInSheet`); in the onboarding step
     `.ai` only if that sheet was closed too early. A "Nein danke" is an answer. The card in `MealAnalysisView` is only the fallback.
   * **Red "!"** (`OpenPoint`: AI not answered, goal/everyday life missing, microphone never asked) on the diary tab and the profile key, with the card
     "Noch offen" on top of the profile. Only for what the app really needs; a clear no or using it without an account never shows it.
8. **Apple Health: read only** steps, active energy, workouts. Ask before adding types. Health data never leaves the device:
   `MovementStore` is its own file, excluded from backups; check-ins to friends use the base goal, never the flexible one.
9. **UI language is German.**

## Flexible daily goal (`EnergyBudget`, Kit)

* **Base goal** (`data.goals`) = Mifflin-St Jeor × `EverydayActivity` (work/home only, no steps, no sport) ± weight goal.
  **Goal of a day** = `model.goals(on:)` = base + steps + sport. Use it everywhere a day is judged; `model.goals` is only the base.
* Nothing counts twice: sport without resting energy (`Activity.extraKcal`), steps during a workout only as sport, a workout
  logged by hand wins over the same kind from Health. Extra energy goes to carbs and fat, protein stays.
* No steps from Health for a week around a day (`countsSteps`) → `EnergyBudget.typicalSteps` (5 000) are assumed and always shown as "geschätzt".
* `profile.everyday == nil` = installed before the flexible goal: the old goal stays until `FlexibleGoalCard` is answered.
* Results are fixed in `settledDays` when goals change and after 7 days (movement is not in the backup), so old days keep how they went.

* **Reminders** (`ReminderPlan`, Kit): single dates for 14 days, never for a meal that is already in today; rebuilt when the app opens or a meal changes.
* **Deleting a meal** needs no confirmation: the toast offers "Rückgängig" for 6 s (`deletedMeal`), the photo goes when the offer ends.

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
  user's iCloud device backup). The server gets: display name, friend code, profile picture, Track Score, friendships and messages to friends.
* `SocialBackend` (protocol) → `SupabaseSocialBackend`; tests use `FakeBackend`. Sign-in: Apple, Google, e-mail
  (`SignInSheet`), needed for the AI and friends – never a gate for tracking.
* Friends via an 8-character **friend code** (`track.add_friend`, both sides at once) or the link
  `instantrack://freund/CODE` (`AppModel.handle(url:)`). Shared is `docs/freund.html#CODE` (GitHub Pages: App Store + open the app).
* **Track Score:** one point per photo and person, counted by the server (trigger, migration 22); the app adds photos waiting in the outbox.
* **Profile pictures** (`AvatarStore`, `AppModel+Profile`): local first, ≤ 320 px without metadata, table `track.avatars`, loaded once per
  version (`avatar_at`), seen by friends and shared groups, gone with the account.
* **Calm friends list:** a row (`ChatRow`) has three tap areas, divided by thin lines: picture → profile or group page; middle → the new check-ins
  as big cards, then the chat; arrow → always straight to the chat. Middle = name + small flame (grey until today is done), one line, one thin
  bar. News (`ChatNews`, Kit) are counted in boxes: **pink = check-ins** ("Erfassen": check-in, goal reached), **light blue = messages**
  (text, reaction notice; `Theme.message`), "9+" above 9. Check-ins, freeze, score, block/report/remove live in the profile
  (`FriendProfileSheet`, `GroupInfoSheet`), also reached from the chat's title – not in the chat.
* **Snaps** (`SnapViewer`): every new check-in is one full-screen card. Sender on top, a tap anywhere = next, after the last one the chat opens; the
  cross or swiping down stops and leaves the rest new. The last card fades out quickly (a sliding cover swallows taps on the chat's back key). Back always leads to the friends list. The card shows the photo, or all foods on one plate (`PlateLayout`, Kit) in the world of its way of
  capturing (`CheckInSnapshot.style`: spoken = speech bubble, violet · scanned = barcode, turquoise · searched = magnifying glass, gold · unknown = plain
  plate, pink); below it the amounts and the sum. `origin` travels in the message body; older app versions send none.
  Skipped check-ins stay closed in the chat (pink key) and open the same cards.
* Demo friends (`isDemo`) never reach the server.
* **`track.messages` is a delivery queue, not a history:** the recipient's app fetches a message (`syncSocial`), stores
  it on the phone, then deletes row + photo on the server (`acknowledge`). Unfetched messages expire after 7 days; the
  sender's app cleans them up (`cleanUpExpired`). Wire format = `WireMessage` (Kit); photo path
  `<sender>/<message>.jpg` lowercase, ≤ 1 024 px JPEG ≤ 380 KB without metadata (`PhotoStore.chatJPEG`).
* **Snapchat-like chat** (`ChatRetention`, Kit): received check-ins wait closed, texts and sent messages count as
  seen once the chat shows them (`markChatSeen`); seen + not saved = gone when the chat closes (and at launch), received photos too. Long press =
  "Im Chat speichern" (only on this phone, no limit – it costs no server space). Flame records survive the messages
  (`AppData.sentSlots`, `friendDays` via `FlameLog`).
* **Messages as cards** (`CheckInCard`): with a photo = picture + nutrition values attached (`EnergySplitView`), a tap on the title shows the foods; without a photo = the list of foods with the values as its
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

* A day counts for a friendship when **both** sent each other **Frühstück, Mittag and Abend**. The goal never matters – nobody should have to
  hit a number to keep a flame (`GoalRule` only colours the diary).
* **The meal is chosen when sending** (`MealPickerCard` above "Senden an", `AppModel.mealSlot`/`mealDay`); the time of day only preselects it, so
  sending stays one tap, and the send key names it. Until 4 in the morning the evening before is preselected (`LocalDay.running`), the
  message then carries `body.day`; friends accept only the day before (`FlameLog.day`).
* **Adding later** (`Meal.forDay`, `isAddedLater`): "+" at every meal in the diary (any day, `startMeal`) or the day in `MealPickerCard`. It fills the
  diary only – never sent, changes no flame, neither with friends nor your own (`streakDays`). Always ask a meal for `day(calendar:)`, never its `date`.
* Each person has **1 freeze per week** (Mon–Sun) that covers their own missed day automatically, independent of the friend.
* Today never breaks a flame; it adds once both are done. No flame yet → a miss uses no freeze.
* Demo friends (`isDemo`) are for trying it out without an account; their side is simulated in `AppData.friendDays`.
  The first real friend removes them.

## Design

Same system as InstanTrain (`DesignSystem.swift`): flat colours, 2 pt card outlines, 3D keys with a darker edge, SF Rounded.
Brand **pink** (`AccentColor`) + **turquoise** (`Theme.teal`). Macros: kcal pink, protein turquoise, carbs gold, fat violet.
Flames orange (`Theme.flame`), freeze blue, water blue. No gradients, no glow.
Flame and trophy are drawn by hand in layers (`Icons3D.swift`: `Flame3D`, `Trophy3D`), never the plain system symbol for a streak.
`IconTile`: soft face in light mode, full colour with a white symbol in dark mode (a tinted face on black looks dull); darken icon
colours with `Color.shade`, not `edge` (brand pink would turn blue).

* **A bar always has a clear whole.** Food (a meal, an amount, a check-in) = `EnergySplitView`: the full width is this food's calories, the colours are
  the shares of protein, carbs, fat and "Sonstiges" (`EnergySplit`, Kit: 4/4/9 kcal per g, percentages add up to 100, unknown stays "?"), exact grams
  below. A day = `ChunkyProgressBar`/`MacroColumn` against the goal, with "von …" next to it. Never a coloured bar without a reference.
* **Food pictures only through `FoodIcon`**, never `Text(food.emoji)`: the right emoji or none. `FoodEmoji` (Kit) finds it by the end of the German
  name; without a fitting one the first two letters stand on a coloured disc. No stand-ins like an apple for every fruit.

## Debug screenshots

Launch with `-uiPreview capture|capture-barcode|capture-voice|capture-recording|capture-search|voice-file|text-result|text-consent|photo|photo-consent|photo-failed|photo-account|photo-parts|photo-add|photo-loading|review|review-photo|review-amount|review-swap|review-values|review-later|capture-later|profile|profile-goals|profile-account|diary|diary-water|diary-movement|diary-meal|diary-empty|diary-past|diary-undo|diary-nosteps|everyday|calendar|social|social-news|social-account|add-friend|friend|chat|chat-react|group|group-new|group-info|welcome|onboarding-goals|permissions|onboarding-account|onboarding-ai|profile-open|diary-open|snap-photo|snap-wide|snap-voice|snap-barcode|snap-many|snap-goal|snap-old`.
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
