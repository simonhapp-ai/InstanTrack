# Backend plan (not built yet)

The app runs fully on the device today. These pieces turn the demo friends into real ones.

## 1. Database + auth (Supabase, recommended: the same project as InstanTrain)

One Instan account for both apps makes "Mit InstanTrain verbinden" trivial (same `auth.uid()`).

| Table | What | RLS |
| --- | --- | --- |
| `instan_profiles` | handle, display name, avatar colour | owner writes; friends read |
| `friendships` | requester, addressee, status, since | both parties read; addressee accepts |
| `meals` | id, user, eaten_at, slot, items (jsonb), nutrients, photo_path | owner only |
| `check_ins` | sender, recipient, day, slot, snapshot (jsonb), photo_path | sender + recipient |
| `messages` | sender, recipient, body, created_at | sender + recipient |
| `daily_status` | user, day, goal_met, slots sent per friend | owner writes; friends read |

* Flames are computed on the device from `check_ins` + `daily_status` (same `FlameEngine`) – no server logic needed.
* Photos: Storage bucket `checkins/<sender>/<id>.jpg`, readable only by sender and recipients; deleted after 30 days.
* Push: an Edge Function on insert into `check_ins`/`messages` → APNs ("Lea hat ihren Mittags-Check-in geschickt 🔥").

## 2. Server AI (optional – the on-device model is the default)

Behind `FoodRecognizer`, via an Edge Function (keys stay on the server):

* **Gemini** needs the paid tier for an EU production app (the free tier's terms don't allow serving EU end users
  and use the data for training).
* **Mistral** (`mistral-small` / Pixtral, EU-hosted, paid, Apache-2.0 weights) – good GDPR fit.
* **Open weights** (Qwen3-VL, Gemma 3) self-hosted or via a host such as Together/DeepInfra – cheapest at scale, more ops.

Nutrition values always come from the library / Open Food Facts first; the model only names foods and grams.

## 3. Food data

* Open Food Facts (free, ODbL – attribution in the app's About screen before release).
* Bundled library: 82 reference foods – verify the values against BLS/USDA before release.
