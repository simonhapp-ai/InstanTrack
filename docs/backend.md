# Backend

## 1. Account, friends, chat – built (Dec 2026)

InstanTrack has **no Supabase project of its own**: it uses InstanTrain's project (one Instan account for both apps).
Schema **`track`**, migration `../InstanTrain/supabase/migrations/20261209000018_instantrack_social.sql`,
RLS tests `../InstanTrain/supabase/tests/rls/track.test.mjs`, remote smoke test in `remote-smoke.test.mjs`.

| Table / RPC | What | Access |
| --- | --- | --- |
| `track.profiles` | display name, friend code (server-generated) | own + friends read; own name editable |
| `track.friendships` | one row per pair | members read/end; created only by `add_friend(code)` |
| `track.blocks` | blocker → blocked | blocker reads/lifts; created only by `block_user(id)` |
| `track.messages` | **delivery queue**: text / check-in / goal reached + optional photo path | sender + recipient; insert only to friends |
| bucket `track-chat` | `<sender>/<message>.jpg`, JPEG ≤ 512 KB, private | upload own folder; sender + recipient read/delete |
| `my_friends()`, `add_friend(code)`, `block_user(id)` | RPCs (security definer) | signed-in users |

* The diary never goes to the server. Flames are computed on the device (`FlameEngine`) from what was sent and received.
* A message lives on the server until the recipient's app fetched it (then row + photo are deleted) – at most 7 days.
* Not built yet: **push** (an Edge Function on insert into `track.messages` → APNs). Until then the app syncs at launch,
  when it becomes active, on the Freunde tab and every 15 s in an open chat.
* Possibly later: `pg_cron` job that deletes expired rows server-side (today the sender's app cleans up).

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
