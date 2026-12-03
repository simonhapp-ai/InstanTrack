# Konzept Runde 4: Maschine fotografieren, aktiver Heute-Modus, visueller Stil

Stand: 3. Dezember 2026 · Entscheidungen vom Nutzer eingetragen · **Phase A umgesetzt** (Heute als aktiver Modus, Übungsfotos lokal, Bildkacheln, Diktat ins laufende Training)

**Ziel:** Im Gym ein Foto vom Übungs-Setup oder der Maschine machen. Die App weiß sofort, wie sich das Gewicht dort anfühlt, überträgt das Kraftprofil darauf und passt den Plan an. Die Workflows werden einfacher und bildhafter – mehr Bilder und Symbole, weniger Zahlenkolonnen. Der Stil ist Duolingo/Yazio, leicht comichaft.

---

## 1. Entscheidungen (3. Dezember 2026)

| Thema | Entscheidung |
|---|---|
| Bilderkennung | **Gemini (Vision)**: Gesichter werden vorher auf dem Gerät unkenntlich gemacht, das Foto geht einmal an Gemini. Nur mit Einwilligung. Bestätigte Fotos dürfen (Opt-in) in das Trainings-Set für ein späteres eigenes Modell. |
| Datenstamm | Teils sammelt der Nutzer selbst (Fotos, Modelle, Hebel-/Seilzugdaten), teils kommt er aus öffentlicher Recherche (Herstellerseiten, Händler-Datenblätter). Erste Marken: **Life Fitness / Hammer Strength** und **Panatta**. |
| Übungsfotos im Plan | **Nur auf dem Gerät**: Die Übung ist ohnehin mit Namen gespeichert, das Bild dient nur der Erinnerung. |
| Profilbild | **In Supabase** (Storage, nur für den Nutzer). Das ändert die bisherige Regel „Profilfotos bleiben auf dem Gerät“. |
| Design | **Figma**, wenn es gut umgesetzt werden kann. Bleibt im bestehenden Stil (Duolingo/Yazio, leicht comichaft). Icons und Symbole dürfen farbenfroh sein, aber im Farbschema. Die Anatomie-Ansicht bleibt in den Proportionen realistisch erkennbar. Keine selbstgezeichneten SVG-Diagramme mehr als Ersatz für echtes Design. |

---

## 2. Der Ablauf für den Nutzer

1. Ein Training läuft. **Heute** ist jetzt der aktive Modus (§ 4). Unter der aktuellen Übung steht das Feld „Andere Maschine? 📷“.
2. Foto machen. Auf dem Gerät werden Gesichter unkenntlich gemacht und das Typenschild gelesen (Apple Vision: Hersteller, Modellcode). Dann geht ein Aufruf an Gemini.
3. Die App zeigt eine Karte „Life Fitness Insignia Chest Press – stimmt das?“ mit Bild, Hersteller und Modell.
   - **Ja:** übernehmen.
   - **Nein:** aus 3 Vorschlägen wählen oder selbst benennen.
4. Sofort steht dort „8–12 Wdh. ≈ X kg *auf dieser Maschine*“. Gerechnet wird aus dem Kraftprofil × dem Gewichtsprofil der Maschine (§ 3), mit Quelle „geschätzt – Maschine“.
5. Die Übung wird im Training getauscht. Auf Wunsch auch im Plan („Für die nächsten Male übernehmen?“). Das Foto bleibt lokal an der Übung hängen, damit man sie nächstes Mal wiedererkennt.
6. Nach dem ersten Satz kalibriert sich der Wert wie bei jeder neuen Übung („0 · 1–2 · 3+“). Diese Kalibrierung ist auch der Datenpunkt, aus dem das Gewichtsprofil der Maschine mit der Zeit genauer wird (§ 3.3).

Ohne Netz oder ohne Einwilligung kann man die Maschine aus dem Katalog wählen (Suche mit Bildern) oder einfach die Übung eintragen. Nichts blockiert das Training.

---

## 3. Gewichtsprofile der Maschinen

### 3.1 Was ein Profil enthält

- **Typ:** Steckgewicht (Stack), Plate-Loaded oder Kabelzug.
- **Stack:** maximales Gewicht, Stufen (z. B. 5 kg, Zusatzgewichte 2,5 / 1,25 kg).
- **Lastverhältnis bei Kabelzügen:** 1:1, 2:1, 4:1. Die *effektive* Last ist das angezeigte Gewicht geteilt durch das Verhältnis.
- **Startwiderstand:** Das, was die leere Maschine schon wiegt, bei Plate-Loaded pro Arm.
- **Optional die Widerstandskurve:** Wo wird es schwerer oder leichter? Wichtig für den Vergleich mit freien Gewichten.
- **Zuordnung** zur Übung im Katalog (z. B. „Brustpresse (Maschine)“) und zur Bewegungsfamilie (`horizontal_press`). Damit funktioniert das Kraftprofil sofort.

**Umrechnung:**
- Effektive Last = Startwiderstand + angezeigtes Gewicht ÷ Lastverhältnis.
- Daraus wird über die Bewegungsfamilie und den Maschinenfaktor (wie `relativeLoad` heute) das Startgewicht.
- Eigene Historie gewinnt immer (Grundregel 4).

### 3.2 Was die Recherche ergeben hat

| Hersteller / Modell | Gefundene Daten | Quelle |
|---|---|---|
| Life Fitness Insignia Chest Press | Stack 130 kg (Standard) / 152 kg (schwer); 2 × 5-lb-Zusatzgewichte bzw. Option 3,75 kg. Startwiderstand nicht veröffentlicht | [Life Fitness Shop](https://shop.lifefitness.com/products/insignia-series-chest-press), [Life Fitness NZ](https://lifefitness.co.nz/products/insignia-series/chest-press/), [Life Fitness India](https://www.lifefitnessindia.com/product/insignia-series-chest-press/) |
| Life Fitness Signature Dual Adjustable Pulley | **4:1**, Stack 195 kg → ≈ 48,75 kg effektiv pro Seite | [Life Fitness UK](https://lifefitness.com/en-gb/catalog/strength-training/cable-motion/signature-series-dual-adjustable-pulley), [Sparks Fitness](https://www.sparksfitness.net/products/signatureseriesdualadjustablepulley) |
| Life Fitness Signature Pulldown | Stack 107 kg; Verhältnis nicht veröffentlicht → selbst messen | [Life Fitness US](https://www.lifefitness.com/en-us/catalog/strength-training/cable-motion/signature-series-pulldown) |
| Life Fitness Signature Cable Crossover | „1:2“-Stack pro Seite (Formulierung prüfen) | [Life Fitness BE](https://lifefitness.com/en-be/catalog/strength-training/cable-motion/signature-series-adjustable-cable-crossover-machine) |
| Hammer Strength Iso-Lateral Horizontal Bench Press | Startwiderstand **8,2 kg pro Arm** | [Life Fitness](https://www.lifefitness.com/en-us/catalog/strength-training/plate-loaded/plate-loaded-iso-lateral-horizontal-bench-press), [Life Fitness UK](https://www.lifefitness.co.uk/en-gb/catalog/strength-training/plate-loaded/hammer-strength/plate-loaded-iso-lateral-horizontal-bench-press) |
| Hammer Strength Iso-Lateral Bench Press (IL-BP) | Startwiderstand **3,2 kg pro Arm** | [Life Fitness Shop](https://shop.lifefitness.com/products/hammer-strength-plate-loaded-iso-lateral-bench-press), [Life Fitness](https://www.lifefitness.com/en-us/catalog/strength-training/plate-loaded/plate-loaded-iso-lateral-bench-press) |
| Hammer Strength Iso-Lateral Incline Press | Startwiderstand **3,6 kg** | [Life Fitness Shop](https://shop.lifefitness.com/products/hammer-strength-plate-loaded-iso-lateral-incline-press) |
| Panatta Fit Evo Dual Adjustable Pulley | Lastverhältnis **1:4**, Stufen 1,25 kg | [Panatta (Händler)](https://panattafitness.com/product/fit-evo/multifunctional-fit-evo/panatta-fit-evo-dual-adjustable-pulley-smart-1fe122/), [Primo Fitness](https://primofitnessusa.com/product/panatta-fit-evo-dual-adjustable-pulley-special-1fe122sr/) |
| Panatta Fit Evo Cable Crossover / Leg Extension | Standardlast 50 kg (optional 100 kg) / 80 kg | [Panatta](https://panattasport.com/en/fit-evo/cable-crossover), [Panatta](https://www.panattasport.com/en/fit-evo/leg-extension/) |
| Panatta Monolith Inclined Chest Press Circular | Standardlast ≈ 100 kg (221 lb), optional ≈ 120 kg; Monolith-Brustmaschinen in 2,5-kg-Stufen | [Keystone Fitness](https://keystonefitness.ca/product/panatta-monolith-inclined-chest-press-circular), [Keystone Fitness](https://keystonefitness.ca/product/panatta-monolith-pectoral-machine/) |

**Widerstandskurven:**
- Das Projekt [resistance-curves](https://github.com/mzinsmeister/resistance-curves) hat 55 Plate-Loaded-Maschinen als JSON, davon ≈ 33 Hammer Strength, auch Life Fitness, Panatta, Technogym und Matrix. Enthalten sind Startwiderstand und Widerstandskurve (Polynom über den Bewegungsweg).
- **Es hat keine Lizenz.** Wir dürfen die Daten nicht einfach übernehmen und müssen den Autor um Erlaubnis fragen. Als Vorbild für unser Datenformat taugt es trotzdem.
- Dazu gibt es eine Studie mit gemessenen Kurven von 7 Maschinen ([ResearchGate](https://www.researchgate.net/publication/380315503_Machine_Resistance_Curve_Analysis_of_Seven_Resistance_Training_Machines_Original_Research)).

**Fazit der Recherche:**
- Hersteller veröffentlichen meist nur Stackgröße und Kabel-Verhältnis, bei Hammer Strength zusätzlich den Startwiderstand.
- Wie schwer sich 60 kg an *dieser* Brustpresse im Vergleich zum Bankdrücken anfühlen, steht nirgends. Das muss aus Messungen und Nutzerdaten kommen (§ 3.3).

### 3.3 Wie das Profil mit der Zeit genau wird (das eigentliche „KI-Training“)

1. **Startkatalog:** Recherche (oben) plus deine eigenen Fotos und Messungen. Deine Messung: welches Stackgewicht bei 1:1 auf einer Kofferwaage anliegt bzw. der Startwiderstand.
2. **Kalibrierung durch Nutzer:**
   - Jeder Einstiegssatz („0 · 1–2 · 3+“) auf einer erkannten Maschine liefert: Kraftprofil des Nutzers ↔ tatsächlich geschafftes Gewicht.
   - Anonymisiert über viele Nutzer ergibt das pro Maschinenmodell einen Faktor mit Unsicherheit.
   - Die App kann heute schon persönliche Faktoren lernen (`user_conversion_preferences`); neu ist die Bündelung pro Maschine.
3. **Eigenes Erkennungsmodell:**
   - Bestätigte Fotos (Opt-in, Gesichter entfernt) bilden den Datensatz.
   - Ab einigen hundert Fotos pro Klasse trainieren wir mit Create ML ein Core-ML-Modell. Danach läuft die Erkennung offline, schneller und ohne KI-Kosten. Gemini bleibt die Rückfallebene.

### 3.4 Daten in Supabase (neue Migrationen)

- **`machine_models`** – Systemdaten, für alle lesbar, nur per Migration änderbar (wie `exercises`):
  - Hersteller, Serie, Modell, Modellcode
  - Typ, Stack (max. und Stufen), Lastverhältnis, Startwiderstand
  - Übung/Bewegungsfamilie, Kurve (jsonb), Quelle + URL, „geprüft“-Kennzeichen
- **`machine_calibrations`** – pro Nutzer, RLS: Maschine, Übung, Gewicht, Wdh., Reserve, Datum. Daraus berechnet ein Server-Job die anonymen Faktoren.
- **Storage `avatars`** – Profilbild, Ordner pro Nutzer, RLS: nur der Besitzer liest und schreibt.
- **Storage `machine-photos`** – nur Opt-in-Beiträge, Gesichter entfernt, nur der Server liest; Löschen mit dem Konto.
- **Edge Function `gemini-parser`** bekommt die Aufgabe `machine_photo`:
  - Bild ≤ 1 MB, strenges JSON-Schema (Typ, Hersteller, Modell, Sicherheit, gelesener Text).
  - Ergebnis wird gegen `machine_models` geprüft.
  - Limit pro Nutzer und Stunde, wie bei den anderen KI-Aufgaben.

**Datenschutz:**
- Neuer Abschnitt in der Datenschutzerklärung (Fotos an Google Gemini, Gesichter vorher entfernt, Opt-in für Trainingsfotos, Profilbild in der Cloud).
- `PrivacyPolicy.version` hochzählen.
- Kamera-Text in den Info.plist-Einstellungen anpassen.

---

## 4. Heute als aktiver Modus während des Trainings

Läuft ein Training, wird **Heute** selbst zum Trainings-Screen. Kein Vollbild-Overlay mehr, die Tabs bleiben sichtbar.

```
┌─────────────────────────────────────┐
│ 🔥 12   ⏱ 24:10            Beenden │
│ ┌─────────────────────────────────┐ │
│ │ [Bild: Maschine/Übung]          │ │  ← eigenes Foto oder Illustration
│ │ Brustpresse · Satz 2 / 3        │ │
│ │ LETZTES MAL 60 × 10 → HEUTE 60 × 11 │
│ │   [ − ]   60 kg   [ + ]         │ │
│ │   [ − ]   11 Wdh. [ + ]         │ │
│ │ [ ✓  Satz geschafft ]           │ │
│ │ 📷 Andere Maschine? Foto machen │ │
│ └─────────────────────────────────┘ │
│ ◀ [Bild] [Bild] [Bild] [Bild] ▶      │  ← Übungen des Trainings als Bildkacheln
│ + Übung · 🎙 diktieren               │
└─────────────────────────────────────┘
```

- **Übungen wechseln:** Wischen oder auf eine Bildkachel tippen. Erledigte Übungen haben einen Haken.
- **Übung ändern:** Kamera-Feld (§ 2) oder die bekannte Liste „Wechseln“ mit Umrechnung.
- **Kompatibilität:** Sperrbildschirm, Live Activity und „Ändern“-Deeplink bleiben gleich. Sie öffnen jetzt Heute statt des Vollbilds.
- **Grundregeln:** Ein Satz bleibt bei 1–2 Tipps, und „Letztes Mal“ ist ohne Navigation sichtbar.

---

## 5. Visueller Stil mit Figma

- **Werkzeug:** Das Figma-Plugin (MCP) installieren. Ein Designer oder du gestaltet in Figma; ich lese Frames, Farben, Abstände und Assets aus und setze sie in SwiftUI um. Neue Farben und Radien kommen in `Theme`.
- **Stil:** Duolingo/Yazio, leicht comichaft, runde Formen, farbige Icons im Farbschema (Orange als Marke, Blau Training, die fünf Gefühlsfarben). Übungen und Maschinen bekommen einheitliche Illustrationen.
- **Anatomie:** Die Körperkarte bleibt in den Proportionen realistisch erkennbar, nur die Oberfläche wird freundlicher.
- **Assets:** Vektor-Exporte (PDF/SVG) direkt in die Asset-Kataloge. Für Animationen zuerst SwiftUI. Lottie nur mit gutem Grund, denn es wäre eine neue Fremdabhängigkeit.
- **Bis Figma-Entwürfe da sind:** SF Symbols in den Theme-Farben. Keine neuen selbstgezeichneten SVG-Diagramme.

---

## 6. Reihenfolge der Umsetzung (Vorschlag)

| Phase | Inhalt | Braucht |
|---|---|---|
| **A · Heute aktiv** | Aktiver Trainingsmodus auf Heute, Bildkacheln der Übungen, Übungsfoto (lokal) an der Übung und im Plan | nichts Externes |
| **B · Profilbild in Supabase** | Storage-Bucket `avatars` + RLS + Upload/Download, lokaler Cache bleibt | Migration (deine Freigabe zum Einspielen) |
| **C · Maschinenkatalog** | `machine_models` + Startdaten aus der Recherche, Maschine aus dem Katalog wählen, effektive Last ausrechnen, Kalibrierung speichern | Migration, deine eigenen Messungen |
| **D · Foto-Erkennung** | Gesichter entfernen + Typenschild lesen (auf dem Gerät), Gemini-Aufgabe `machine_photo`, Einwilligung, Opt-in-Fotos | Funktions-Deploy (Freigabe), Datenschutztext |
| **E · Eigenes Modell & Crowd-Faktoren** | Anonyme Faktoren pro Maschine, Create-ML-Modell | genug bestätigte Fotos und Sätze |
| **F · Neuer Look** | Screens nach Figma-Entwürfen | Figma-Plugin + Entwürfe |

A und B können sofort starten. C und D bauen auf A auf. F kann parallel laufen, sobald Entwürfe in Figma liegen.

---

## 7. Offen

- Erlaubnis des Autors von [resistance-curves](https://github.com/mzinsmeister/resistance-curves), bevor Daten daraus übernommen werden.
- Kosten pro Foto-Erkennung mit Gemini messen und Limit festlegen (wie bei den anderen KI-Aufgaben).
- Startwiderstand und Kabel-Verhältnis für die Maschinen in deinen Gyms selbst erfassen. Eine einfache Erfassungsmaske in der App (nur für dich) wäre Teil von Phase C.
- Figma-Plugin installieren und klären, wer die Entwürfe macht.
