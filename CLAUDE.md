# InstanTrack – engineering rules

Product thesis: *Snap it. Done.* Free food, drink and micronutrient tracker of the Instan series
(sibling of **InstanTrain**, later connected to it). Tracking must be fast and fun – never a database.

## Shape of the app

* Three tabs in the **native** `TabView` (Liquid Glass on iOS 26), Snapchat-like: **Tagebuch** (left) · **Erfassen**
  (centre – the app always starts here, `AppModel.tab = .capture`) · **Freunde** (right). Over the camera the whole
  app is dark (`preferredColorScheme` on the `TabView` while `.capture` is selected); a chat hides the tab bar.
* Top bars use InstanTrain's toolbar keys (`ToolbarKeys.swift`: `.toolbarKey`, each item its own capsule via
  `KeyToolbarItem`, never inside the iOS 26 glass pill). Tagebuch: calendar + your own flame (`StreakKey`) left,
  profile right; Freunde: invite + profile right. **Profile only lives there** (`ProfileKey` → `isProfilePresented`).
* **Erfassen** = big camera. Top right flash (camera modes only), hamburger menu (modes), gallery. Modes are lenses next to the shutter (`ModeCarousel`), swipe or menu: **Foto** · **Barcode** (same
  camera + frame) · **Sprechen** (big mic = shutter, transcript below, typing too) · **Suchen** (library + Open Food Facts).
* First part ends in the draft (`AppModel.draft`); second part is `ReviewView`: macros → micros (top 5 by %NRV,
  `MicroRanking`, expandable pill) → foods (edit/remove) → **Senden an** (Tagebuch always, friends, Feed "bald").
* The capture world is dark (`preferredColorScheme(.dark)` on `CaptureView`, sheets inherit it); Tagebuch/Freunde follow the system.

## Non-negotiables

1. **Local first.** Everything is saved in `LocalStore` (one JSON file, debounced) before anything else. Never `await`
   the network before updating the UI. The backend will sync from there.
2. **Single source of truth.** All mutations go through `AppModel`. Pure logic lives in `InstanTrackKit` with tests.
3. **Core UX:** logging = photo + "Weiter" + "Senden". No modals or confirmations in between. Friends of the last
   check-in are preselected.
4. **No invented data.** Unknown nutrients stay `nil`. Library values are reference values ("Richtwert"), Open Food Facts
   values are "Produktangabe", AI values are "geschätzt" – the source is always visible and every amount is editable.
   AI only names foods + grams; the library wins over AI nutrition values (`FoodResolver`). AI output is validated.
5. **AI is optional.** Apple Foundation Models on the device (text iOS 26, photos iOS 27). Without it: barcode, search,
   the on-device parser (`FoodTextParser`) and photo-as-attachment still work. Server models plug in behind `FoodRecognizer`.
6. **Permissions are asked once, at the start** (`PermissionsStep`: camera, mic + speech, notifications, Health) – never
   in the middle of tracking. Denied → a calm hint with "Einstellungen öffnen".
7. **Apple Health: read only** steps, active energy, workouts. Ask before adding types. Health data never leaves the device.
8. **UI language is German.**

## Flames (deterministic, `FlameEngine`)

* A day counts for a friendship when **both** sent each other **all three check-ins** (Morgen < 11 h, Mittag < 17 h,
  Abend) **and** both reached their goal (`GoalRule`: kcal 85–110 %, protein ≥ 80 %).
* Each person has **1 freeze per week** (Mon–Sun) that covers their own missed day automatically, independent of the friend.
* Today never breaks a flame; it adds once both are done. No flame yet → a miss uses no freeze.
* Demo friends (`isDemo`) exist only until accounts do; their side is simulated in `AppData.friendDays`.

## Design

Same system as InstanTrain (`DesignSystem.swift`): flat colours, 2 pt card outlines, 3D keys with a darker edge, SF Rounded.
Brand **pink** (`AccentColor`) + **turquoise** (`Theme.teal`). Macros: kcal pink, protein turquoise, carbs gold, fat violet.
Flames orange (`Theme.flame`), freeze blue, water blue. No gradients, no glow.

## Debug screenshots

Launch with `-uiPreview capture|capture-barcode|capture-voice|capture-search|review|profile|diary|calendar|social|chat|welcome|onboarding-goals|permissions`.
After every UI change render the affected previews in light **and** dark mode and look at them.

## Verify after every change

```bash
cd Packages/InstanTrackKit && swift test
xcodebuild test -project InstanTrack.xcodeproj -scheme InstanTrack -destination 'platform=iOS Simulator,name=iPhone 17'
```

## Security

* Only the Supabase **publishable** key may ever go into `Config/` (none yet). No secret/service-role keys or AI keys in
  the app, logs or git. Every user table gets RLS. Photos stay on the device until sent.
