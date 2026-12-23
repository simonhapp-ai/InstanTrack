# InstanTrack 1.0 – App Store Connect

Alles, was beim Anlegen und Einreichen eingetragen wird. Stand: 9. Dezember 2026.
Grundlage: `InstanTrack/PrivacyInfo.xcprivacy`, `InstanTrack/Features/Legal/Legal.swift`, Schema `track`.

## App anlegen (Meine Apps → +)

| Feld | Wert |
|---|---|
| Plattform | iOS |
| Name | **InstanTrack** (falls vergeben: „InstanTrack – Kalorien & Foto“) |
| Primäre Sprache | Deutsch |
| Bundle-ID | `com.simonhapp.instantrack` |
| SKU | `instantrack-ios` |
| Kategorie | Gesundheit und Fitness · Zweitkategorie: Essen und Trinken |
| Preis | Kostenlos, alle Länder (oder erst DACH) |

## Texte (Deutsch)

**Untertitel** (≤ 30): `Kalorien zählen mit Foto`

**Werbetext** (≤ 170):
`Foto, Barcode oder einfach sagen – dein Essen ist eingetragen. Schick deinen Freunden Check-ins und lasst eure Flammen wachsen. Kostenlos, ohne Werbung.`

**Beschreibung:**

```
Snap it. Done.

InstanTrack ist der schnellste Weg, dein Essen zu tracken: Foto machen, „Weiter“, „Senden“ – fertig.

ERFASSEN, WIE DU WILLST
• Foto: die App erkennt dein Essen und schätzt auf Wunsch auch die Menge
• Barcode: über 3 Millionen Produkte aus Open Food Facts
• Sprechen: „Zwei Scheiben Vollkornbrot mit Frischkäse und ein Cappuccino“
• Suchen: eingebaute Lebensmittel-Bibliothek, auch offline

ALLES AUF EINEN BLICK
• Kalorien, Eiweiß, Kohlenhydrate und Fett mit deinem persönlichen Tagesziel
• Mikronährstoffe: die Top 5 deiner Mahlzeit
• Flexibles Ziel: Schritte und Sport erhöhen deine Kalorien von selbst
• Wasser, Schritte und Aktivitäten im Tagebuch
• Jeder Wert zeigt, woher er kommt – und lässt sich ändern

ZUSAMMEN MIT FREUNDEN
• Schickt euch morgens, mittags und abends euren Check-in
• Schafft ihr beide euer Ziel, wächst eure Flamme
• Ein Freeze pro Woche rettet einen verpassten Tag
• Gesehene Nachrichten verschwinden – was ihr behalten wollt, speichert ihr

DEINE DATEN
• Dein Tagebuch bleibt auf deinem iPhone
• Kein Konto nötig – nur für Freunde (dasselbe Instan-Konto wie in InstanTrain)
• Keine Werbung, kein Tracking

InstanTrack ersetzt keine ärztliche oder ernährungsmedizinische Beratung.
```

**Keywords** (≤ 100 Zeichen, ohne Leerzeichen nach Kommas):
`kalorien,kalorienzähler,ernährung,tagebuch,makros,eiweiß,protein,barcode,abnehmen,diät,food,tracker`

**Neues in dieser Version:** `Die erste Version von InstanTrack.`

## URLs

| Feld | Wert |
|---|---|
| Datenschutzrichtlinie-URL | `https://simonhapp-ai.github.io/InstanTrack/datenschutz.html` |
| Support-URL | `https://simonhapp-ai.github.io/InstanTrack/` |
| Marketing-URL | leer lassen |

Die Seiten liegen in `docs/` (gleicher Text wie in der App). Damit die URLs funktionieren: GitHub → Repo
**InstanTrack** → Settings → Pages → Source „Deploy from a branch“, Branch `main`, Ordner `/docs` → Save.
Text in `Legal.swift` geändert? Dann auch `docs/*.html` anpassen.

## Screenshots

`AppStore/screenshots/` – 1320 × 2868 (6,9″, iPhone 17 Pro Max), aus den `-uiPreview`-Daten:
1. `01-review` Dein Teller · 2. `02-diary` Tagebuch · 3. `03-social` Freunde & Flammen · 4. `04-chat` Chat ·
5. `05-capture-search` Erfassen (Suchen). Ein echtes Kamerafoto (Gerät, nicht Simulator) als Bild 1 wäre noch stärker.

## App-Datenschutz (Labels)

„Sammeln Sie Daten?“ → **Ja**. Für jeden Typ: Zweck **nur App-Funktionalität**, **kein Tracking**.

| Kategorie → Datentyp | Mit Identität verknüpft | Warum |
|---|---|---|
| Kontaktinformationen → **Name** | Ja | Anzeigename für Freunde |
| Kontaktinformationen → **E-Mail-Adresse** | Ja | Instan-Konto |
| Gesundheit und Fitness → **Gesundheit** | Ja | Check-ins mit Kalorien/Nährwerten an Freunde (liegen bis zur Abholung auf dem Server) |
| Benutzerinhalte → **Fotos oder Videos** | Ja | Essensfoto in Check-ins an Freunde; genaue Foto-Erkennung (nur mit Einwilligung, nicht gespeichert) |
| Benutzerinhalte → **Andere Benutzerinhalte** | Ja | Chat-Texte |
| Identifikatoren → **Benutzer-ID** | Ja | Konto-ID, Freundescode |
| Suchverlauf | Nein | Barcode/Suchbegriff an Open Food Facts (vorsichtshalber angeben) |

**Nicht** ankreuzen: Standort, Finanzen, Kontakte, Browserverlauf, Kaufhistorie, Nutzungsdaten, Diagnose,
Geräte-ID, Audio (Sprache wird auf dem Gerät erkannt), Fitness (Apple-Health-Werte bleiben auf dem Gerät).
Das Tagebuch selbst wird nicht erfasst (bleibt lokal).

## Altersfreigabe (Fragebogen)

| Frage | Antwort |
|---|---|
| Nutzergenerierte Inhalte / Kommunikation zwischen Nutzern | **Ja** – Nachrichten, Fotos und Reaktionen zwischen Freunden (per Code) und in Gruppen bis 10 Personen (nur eigene Freunde hinzufügbar), mit Melden und Blockieren |
| Medizinische oder Behandlungsinformationen | Nein (allgemeine Ernährungsinfos, Hinweis: keine Beratung) |
| Gesundheits-/Wellness-Themen | Ja, selten |
| Uneingeschränkter Webzugriff | Nein |
| Gewalt, Glücksspiel, Alkohol/Tabak-Werbung, Sexualität, Horror … | Nein (Bier/Wein sind nur Lebensmittel in der Bibliothek → „Alkohol: selten/schwach“, falls gefragt) |

Erwartetes Ergebnis: **13+** (wegen Chat). Die Freunde-Funktion richtet sich laut Datenschutz an Personen ab 16.

## Exportvorschriften

`ITSAppUsesNonExemptEncryption = NO` ist gesetzt (nur HTTPS/Standardverschlüsselung) – die Frage entfällt beim Upload.

## App-Prüfung (App Review Information)

**Anmeldung erforderlich:** Nein (Tagebuch ohne Konto). Für Freunde/Chat Testzugang angeben:

```
Benutzername: <review-E-Mail>
Passwort: <Passwort>
```

**Notizen für die Prüfung:**

```
InstanTrack works fully without an account: capture food with the camera (photo), barcode, voice or search,
then tap "Weiter" and "Senden". The diary stays on the device.

Friends & chat need an account (Sign in with Apple, Google or e-mail – one account shared with our app
InstanTrain). The review account above is already friends with a second test account, so the "Freunde" tab
shows a chat. To try without an account: Freunde → "Demo-Chats ansehen".

User-generated content (guideline 1.2): chats are only possible between friends who exchanged a personal
friend code, and in groups of up to 10 people that members can only fill with their own friends. In a chat, "…" (top right) → "Melden" (report by e-mail) or "Blockieren" (ends the friendship,
blocks the code both ways). In a group: people icon (top right) → "…" next to a member → "Melden" or "Blockieren". Account deletion: Profile (top right) → Instan-Konto → "Konto löschen".

Food recognition uses Apple Foundation Models on device (iOS 26+). HealthKit is read-only (steps, active energy,
workouts) and only shown in the diary; nothing leaves the device.
```

**Kontakt:** Simon Happ · simon.happ@gmx.de · Telefonnummer (Pflichtfeld, nicht öffentlich)

## Hochladen

1. Xcode → Schema **InstanTrack** → Ziel „Any iOS Device (arm64)“ → Product → **Archive**.
2. Organizer → Distribute App → App Store Connect → Upload (automatische Signierung, Team HA5SX636NC).
3. In App Store Connect den Build der Version 1.0 zuordnen → Zur Prüfung einreichen.

Vor dem Archivieren prüfen: `MARKETING_VERSION = 1.0.0`, `CURRENT_PROJECT_VERSION` bei jedem Upload +1.
