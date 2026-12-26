# Backend

## 1. Account, friends, chat – built (Dec 2026)

InstanTrack has **no Supabase project of its own**: it uses InstanTrain's project (one Instan account for both apps).
Schema **`track`**, migration `../InstanTrain/supabase/migrations/20261209000018_instantrack_social.sql`,
groups and reactions `…/20261224000020_track_groups_reactions.sql`,
RLS tests `../InstanTrain/supabase/tests/rls/track.test.mjs` and `track-groups.test.mjs`, remote smoke test in `remote-smoke.test.mjs`.

| Table / RPC | What | Access |
| --- | --- | --- |
| `track.profiles` | display name, friend code (server-generated) | own + friends read; own name editable |
| `track.friendships` | one row per pair | members read/end; created only by `add_friend(code)` |
| `track.blocks` | blocker → blocked | blocker reads/lifts; created only by `block_user(id)` |
| `track.messages` | **delivery queue**: text / check-in / goal reached / reaction + optional photo path | sender + recipient; insert only to friends (groups: `send_to_group`) |
| `track.groups`, `track.group_members` | name, owner, up to 10 people | only through the RPCs below |
| bucket `track-chat` | `<sender>/<message>.jpg`, JPEG ≤ 512 KB, private | upload own folder; sender + recipient read; sender or the last recipient deletes |
| `create_group`, `add_to_group`, `rename_group`, `leave_group`, `my_groups`, `send_to_group` | group RPCs | members; adding only your own friends, removing others only the owner |
| `my_friends()`, `add_friend(code)`, `block_user(id)` | RPCs (security definer) | signed-in users |

* The diary never goes to the server. Flames are computed on the device (`FlameEngine`) from what was sent and received.
* A message lives on the server until the recipient's app fetched it (then row + photo are deleted) – at most 7 days.
* Two members fetching a group photo at the same moment may leave it behind: the sender's app sweeps its own folder
  once an hour (`sweepPhotos`).
* Blocking also stops messages between the two people inside shared groups.
* Not built yet: **push** (an Edge Function on insert into `track.messages` → APNs). Until then the app syncs at launch,
  when it becomes active, on the Freunde tab and every 15 s in an open chat.
* The server cleans up by itself every hour (`pg_cron`, migration `20261225000021_track_cleanup.sql`): expired rows, then
  photos without a message through the edge function `track-cleanup`. The sender's app still helps when it is open.
* **No iCloud copy of the diary:** App Store guideline 5.1.3 (ii) forbids storing personal health information in iCloud.
  The normal device backup is the only one (decided Dec 2026).

## 2. Server AI (optional, with consent)

Edge function `food-photo` (InstanTrain repo): **Gemma 4** (`@cf/google/gemma-4-26b-a4b-it`, Apache 2.0) on **Cloudflare
Workers AI**. It is the only AI for food (account + consent). Without it a photo is not guessed and text goes through fixed rules (`FoodTextParser`).

* Free: 10,000 neurons per day for everyone together (estimate: ~270 photos, reset 00:00 UTC). When they are used up
  Cloudflare answers with an error, nothing is billed, and the app says so and offers search and speech.
* Limits: 20 photos per account and day, 1,000 in total (`FOOD_PHOTO_USER_DAILY`, `FOOD_PHOTO_TOTAL_DAILY`), counted in
  `track.photo_scans`. The photo itself is never stored or logged.
* Answer per part: `name`, `grams`, `min`, `max`, `sure` and values per 100 g. The prompt lives in
  `food-photo/validate.ts` – changing it is the "training": deploy, then compare with real photos.
* The same function reads spoken/typed text: body `{"text": …}` (≤ 6 000 characters) instead of `{"image": …}`, same daily limit.
  The app sends it only with `textAIConsent`; foods nobody said come back as `sure: false`.
* Setup: function secrets `CLOUDFLARE_ACCOUNT_ID` and `CLOUDFLARE_AI_TOKEN` (token template "Workers AI"), then
  `npx supabase db push --linked` and `npx supabase functions deploy food-photo --use-api` in the InstanTrain repo.
* Qwen 3.8 on Cloudflare was tried in Dec 2026 and removed: same free allocation at about seven times the price, slower, not better
  on four weighed plates.
* Why not others: Gemini's free tier excludes EU end users; Llama's vision models are not licensed to EU developers.
  Paid alternatives with the same contract: Mistral (Ministral 3), Claude Haiku, OpenAI nano.

Nutrition values always come from the library, the food table (BLS) and Open Food Facts first; the model names foods and grams; its own values are only used for foods nobody knows ("geschätzt").

## 3. Food data

* Open Food Facts (free, ODbL – attribution in the app's About screen before release).
* **BLS 4.0** (Bundeslebensmittelschlüssel, Max Rubner-Institut, CC BY 4.0, https://blsdb.de/download): 7,140 foods with 27 nutrients in
  the app (`Resources/bls.tsv`, built by `scripts/build_food_table.py`). Attribution and our changes: Impressum in the app and on the web.
* Everyday foods (`food_library.json`, 216): friendly names, portions and aliases; the values come from the table (`bls`).
