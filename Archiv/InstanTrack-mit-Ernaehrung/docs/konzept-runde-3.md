# Konzept Runde 3: Realistische Kraft, Sprach-Onboarding mit Einzelfragen, Programme pro Sport, Wochen-Check-in

Stand: 2. Dezember 2026 · Entscheidungen eingetragen (§ 9) · **Phase 1 umgesetzt** (§ 1, § 3, § 4 inkl. Diktat; Maschinendaten folgen)

Ziel: Die App soll sich anfühlen, als würde sie dich wirklich kennen. Die Zahlen stimmen, die Woche passt sich an dein Leben an, und der Fortschritt läuft trotzdem weiter.

---

## 0. Was heute schiefläuft (Befund)

| Thema | Was passiert heute | Warum |
|---|---|---|
| Kraftschätzung | Seitheben 1 kg, Kurzhantel-Curl 2 kg (Frau, < 1 Jahr); „10 Wdh.“ zeigt in Wahrheit ein Gewicht mit 2 Wdh. Reserve (80 × 5 Bank → „10 Wdh. ≈ 62,5 kg“) | Alle Übungen hängen an **einem** Gesamtindex × Körpergewicht × Pauschalfaktor (Frau 0,6). Isolationsübungen fallen dadurch unter jedes reale Hantelgewicht. „10 Wdh.“ und „Trainingsgewicht“ sind vermischt. |
| Kraftschätzung | Latzug, Langhantelrudern und Kabelrudern haben exakt dieselben Werte | Gleiche Bewegungsfamilie mit Faktor 1,0. Keine übungsspezifischen Normen. |
| Sprach-Onboarding | Es nimmt wenig auf, Werte fehlen oder landen falsch | Die Fragen sind gebündelt („Bank, Kniebeuge, Kreuzheben **und** Klimmzüge?“). Die Antworten werden lang, und die Erkennung auf dem Gerät rät die Zuordnung. |
| KI | Im Onboarding läuft **gar keine KI** | Der KI-Aufruf braucht ein Konto (Login-Token). Das Konto kommt aber erst ganz am Ende. Außerdem ist die Aufgabe `onboarding_profile` noch nicht deployt. |
| Sperrbildschirm | Groß steht nur, was du machen sollst; „Letztes Mal“ ist klein und fehlt beim ersten Training ganz | Der Vergleich nutzt den besten Satz der letzten Einheit, nicht denselben Satz. Ohne Verlauf gibt es nichts anzuzeigen, und es steht auch nicht da, dass der Wert geschätzt ist. |
| Übungen selbst eintragen | Gibt es („Training nachtragen“), ist aber im Fortschritt-Tab versteckt | Es gibt keinen einheitlichen Einstieg „Eintragen“. |
| Pläne | Ein Plan „Kraftsport“ enthält Hyrox-Simulation, Calisthenics und Ganzkörper | Ein Plan kann aktuell mehrere Sportarten mischen. |
| Orte | Für „Zuhause“ braucht es einen eigenen Plan | Ort und Programm sind dasselbe Objekt. |

---

## 1. Realistische Kraftwerte

### 1.1 Drei klar getrennte Zahlen

Überall gleich benannt:

- **Schaffst du ≈ 10×** – das Maximum für 10 Wiederholungen (10RM). Steht in der Kraftkarte.
- **1RM ≈** – das Maximum für eine Wiederholung. Steht klein darunter.
- **Heute** – das Trainingsgewicht mit 1–2 Wdh. Reserve. Steht nur im Training und auf dem Sperrbildschirm.

Ein bekannter Bestwert wird so gezeigt, wie er eingetragen wurde („80 kg × 5 · deine Angabe“); nur die 1RM wird dazugerechnet (wie jetzt).

### 1.2 Normen pro Übung statt ein Index für alles

- **Eigene Normtabelle pro Übung:** nach Geschlecht, Körpergewicht und Stufe (Einsteiger, Anfänger, Fortgeschritten, Erfahren). Sie wird aus veröffentlichten Normwerten aufgebaut und für Maschinen und Kabelzug bewusst konservativ angesetzt.
- **Mindestgewichte:** Nie unter das kleinste reale Gewicht – Kurzhantel 2 kg, Maschine 5 kg, Stange 20 kg. Dazu kommen plausible Untergrenzen pro Übung, z. B. Seitheben Einsteigerin ≥ 3 kg.
- **Geschätzt = Spanne:** Geschätzte Werte stehen als Spanne da („≈ 8–10 kg“), gemessene als eine Zahl. Startgewichte kommen immer vom unteren Ende.

### 1.3 Ein Anker wirkt nur auf das, was er wirklich aussagt

- Ein Bankdrück-Wert setzt Bankdrücken direkt. Schrägbank und Schulterdrücken passt er stark an, Rudern und Latzug schwach, Beine kaum.
- Technisch: Wie stark ein Anker andere Übungen verschiebt, nimmt mit dem Abstand der Bewegungsfamilie ab. Ein einzelner Wert kann nicht mehr die ganze Karte umwerfen.
- Erfahrung, Geschlecht und Körpergewicht geben nur noch den Startwert. Jeder echte Satz ersetzt ihn.

### 1.4 Kalibrieren statt raten (erste Trainingswoche)

- Der erste Arbeitssatz jeder neuen Übung ist ein **Einstiegssatz**: Das Gewicht ist bewusst etwas leichter.
- Danach fragt die App mit einem Tipp: „Wie viele hättest du noch geschafft?“ – **0 · 1–2 · 3+**.
- Daraus rechnet sie sofort die echte Stärke dieser Bewegungsfamilie nach. Die nächsten Sätze und verwandte Übungen werden angepasst.
- Nach etwa 1 Woche ist das Profil größtenteils gemessen, nicht mehr geschätzt. Die Kraftkarte zeigt das („7 von 9 Bereichen gemessen“).
- Die Frage kommt **nur** bei neuen Übungen, es gibt kein Pop-up und keinen Pflicht-Tipp. Die „0 · 1–2 · 3+“-Tasten sitzen direkt im Satz-Feld.

### 1.5 Absicherung durch Tests

Golden-Tests im Kit mit Beispielpersonen (Frau 62 kg Einsteigerin, Mann 82 kg mit 1–3 Jahren, Mann 90 kg erfahren …). Jede Übung muss in einer plausiblen Spanne liegen, z. B. „Seitheben 10RM Einsteigerin 3–5 kg“. Rutscht eine Schätzung raus, schlägt der Build fehl.

---

## 2. Sprach-Onboarding: Einzelfragen, Daueraufnahme, eine KI-Auswertung am Ende

### 2.1 Ablauf

1. Das Mikrofon läuft durchgehend (Spracherkennung auf dem Gerät, Audio verlässt nie das Handy).
2. Pro Karte steht **genau eine kurze Frage**, beantwortbar mit wenigen Wörtern. Unter der Frage stehen 2–3 Beispielantworten und die Taste „Weiß ich nicht“.
3. Eine erkannte Antwort wird grün angezeigt. Nach ~1,5 s Stille springt die Karte automatisch weiter. Antippen springt sofort weiter, Wischen nach rechts geht zurück.
4. Die Mitschrift wird pro Frage zeitlich getrennt: von „Frage erscheint“ bis „nächste Frage“. Jede Antwort gehört eindeutig zu ihrer Frage.
5. Am Ende geht **ein** Aufruf an unsere KI (Gemini, über die Edge Function). Er schickt nur Text, alle Paare aus Frage-ID, Frage und Antwort, zusammen ≤ 2 000 Zeichen. Zurück kommt strenges JSON:
   - pro Feld der Wert,
   - die Einheit,
   - die Sicherheit,
   - das Originalzitat.
6. Der Server und die App prüfen jeden Wert auf Plausibilität. Es folgt die Seite **„Habe ich dich richtig verstanden?“**: alle Werte als antippbare Felder, „Nicht verstanden“ markiert. Danach entstehen Plan und Kraftkarte.

### 2.2 Fragenkatalog

Die Fragen verzweigen nach festen Regeln, irrelevante werden übersprungen.

| # | Frage | Nur wenn |
|---|---|---|
| 1 | Wie heißt du? | |
| 2 | Wie alt bist du? | |
| 3 | Wie groß bist du? | |
| 4 | Wie viel wiegst du gerade? | |
| 5 | Bist du Mann, Frau oder divers? (auch als Tasten) | |
| 6 | Was willst du trainieren? | |
| 7 | Was ist dein wichtigstes Ziel? | |
| 8 | Hast du ein Wunschgewicht? | |
| 9 | Seit wann trainierst du? | |
| 10 | Wie oft pro Woche willst du trainieren? | |
| 11 | Wie lange hast du pro Training Zeit? | |
| 12 | Wo trainierst du meistens? | |
| 13 | Was hast du zuhause? | Ort = zuhause |
| 14 | Wie viel schaffst du beim Bankdrücken – und wie oft? | Kraftsport |
| 15 | Und bei der Kniebeuge? | Kraftsport |
| 16 | Und beim Kreuzheben? | Kraftsport |
| 17 | Wie viele Klimmzüge schaffst du am Stück? | Kraft / Calisthenics / Hyrox |
| 18 | Wie viele Liegestütze am Stück? | Calisthenics / Einsteiger |
| 19 | Wie schnell läufst du 5 km? | Laufen / Hyrox / Ausdauer |
| 20 | Hast du Schmerzen oder Verletzungen? | |

Das sind etwa 12–16 Fragen und dauern rund 90 Sekunden.

### 2.3 Regeln für die KI

- Die KI **liest nur heraus**, was gesagt wurde: Zahlwörter, Einheiten, Synonyme. Ein Beispiel: „zwei Scheiben pro Seite“ wird nicht geraten, sondern als „nicht verstanden“ zurückgegeben. Sie schätzt **keine** Kraftwerte und erfindet nichts (Grundregel 5 in CLAUDE.md). Die Schätzungen bleiben deterministisch (§ 1).
- **Ohne Netz oder KI** liest der Parser auf dem Gerät jede Einzelantwort. Mit einer Frage pro Karte ist das deutlich zuverlässiger als heute.
- **Konflikt zwischen KI und Parser:** Der Wert mit Zitat und hoher Sicherheit wird vorausgewählt; auf der Bestätigungsseite sind beide sichtbar.

### 2.4 KI vor dem Konto (Entscheidung nötig)

Der KI-Aufruf braucht einen angemeldeten Nutzer, das Konto kommt aber erst am Ende.

**Empfehlung: anonyme Anmeldung über Supabase beim Start des Onboardings.**

- Sie liefert einen Token für die Edge Function. Am Ende hängt „Sichere deinen Fortschritt“ Apple, Google oder E-Mail an **denselben** Nutzer an; nichts geht verloren.
- Dafür nötig:
  - anonyme Anmeldung im Dashboard aktivieren,
  - Rate-Limit pro Nutzer,
  - Bot-Schutz (Captcha/App Attest),
  - nie verknüpfte anonyme Nutzer nach 30 Tagen löschen,
  - Datenschutztext ergänzen und `PrivacyPolicy.version` hochzählen.
- **Alternative:** Die KI-Auswertung läuft erst nach der Kontoanlage. Dann sieht man aber vorher nur das Ergebnis des Parsers auf dem Gerät.

---

## 3. Sperrbildschirm: „Letztes Mal“ und „Heute“ nebeneinander

```
Bankdrücken                         Satz 2 / 4
LETZTES MAL          HEUTE
80 kg × 8      →     80 kg × 9   ↗ +1 Wdh.
Pause 1:42 ━━━━━━━━━━━░░░░                ⏭  ✓
```

- Zwei gleich große Spalten. Verglichen wird **derselbe Satz** der letzten Einheit (Satz 2 mit Satz 2), nicht der beste Satz.
- **Ohne Verlauf** steht links „Start · geschätzt“ und rechts das Startgewicht. Nach dem ersten Satz steht links „Satz 1 heute“.
- **Der Pfeil sagt warum:** „+1 Wdh.“, „+2,5 kg“, „Pause war lang – gleich lassen“.
- Höhe bleibt ≤ 160 pt, damit der Sperrbildschirm unter die Spotify-Anzeige passt. Es fallen die Schrittweiten-Tasten weg, die heute schon nicht mehr angezeigt werden.
- **Im Onboarding** zeigt eine Karte nach dem Plan einmal einen Beispiel-Sperrbildschirm: „Links: was du letztes Mal geschafft hast. Rechts: dein Ziel für heute. ✓ = Satz geschafft, ⏭ = Satz auslassen.“

---

## 4. Übungen selbst eintragen – ein Weg für alles

Eine Taste **„Eintragen“** öffnet überall dasselbe Sheet:

- **Einstiege:** Home (+), Plan-Tag, Kraftkarte bei einem Muskel, Fortschritt.
- **Übung finden:** Suche, zuletzt genutzt, nach Muskel – oder per Sprache: „Bankdrücken 80 mal 8, drei Sätze“.
- **Sätze:** Jede Zeile ist Gewicht × Wdh. mit großen ± Tasten. Es gibt „Satz kopieren“ und ein Datum (heute / gestern / Datum).
- **Art:** „Bestwert“ (geht nur ins Kraftprofil) oder „Training“ (zählt für Verlauf, Woche und Kalender).
- **Plan-Tag bearbeiten:** Übung hinzufügen, tauschen (Vorschläge aus derselben Bewegung) oder entfernen. Der Plan merkt sich das, und der Generator überschreibt es nicht.

---

## 5. Programme pro Sportart statt ein gemischter Plan

### 5.1 Struktur

- **Programm** = eine Sportart mit eigenen Einstellungen: Kraftsport (Split, Pausen, Lieblingsübungen), Hyrox, Laufen, Calisthenics …
- **Deine Woche** = alle aktiven Programme in einem Kalender, jede Sportart mit eigener Farbe und eigenem Symbol.
- **Wochenrahmen:** Beim Setup verteilst du die Tage auf die Programme, die App macht einen Vorschlag. Beispiel: Mo Kraft · Di Lauf · Mi Hyrox · Fr Kraft · Sa langer Lauf.
- **Belastungsregeln:**
  - kein schwerer Beintag direkt vor Intervallen,
  - höchstens 2 harte Tage hintereinander,
  - zwei Programme an einem Tag (morgens Lauf, abends Gym) nur, wenn du das erlaubst.
- **Keine Doppelungen:** Hat jemand ein Kraftprogramm, bekommt das Hyrox-Programm **keinen** zusätzlichen Ganzkörper-Tag. Seine Kraft wird dann Hyrox-spezifisch: Schlitten, Ausfallschritte, Wall Balls. Kraftsport bleibt sauber Kraftsport.

### 5.2 Orte statt Orts-Pläne

- Orte (Gym, Zuhause, Hotel, Park) sind nur noch **Ausrüstungsprofile**.
- Ein Programm trainiert am Ort des Tages. Wechselt der Ort (Check-in, § 6), werden die Übungen ersetzt, aber das Programm bleibt dasselbe.
- Damit entfällt der eigene „Zuhause-Plan“.

### 5.3 Plan-Tab

- **Oben:** „Deine Woche“ (Mo–So, alle Sportarten) und der große LOS-Knopf für heute.
- **Darunter:** die Programme als Karten (Kraftsport · Hyrox · Laufen), jede mit eigenem „Programm ändern“.
- **Bestehende Mehrsport-Pläne** werden beim Update automatisch in einzelne Programme aufgeteilt. Die Daten bleiben erhalten.

---

## 6. Wöchentlicher Check-in

### 6.1 Wann

- Sonntag ab 17 Uhr oder beim ersten Öffnen einer neuen Woche, **einmal pro Woche**.
- Nie während eines Trainings. Wegtippen ist erlaubt; dann bleibt eine kleine Karte auf Home.

### 6.2 Wie

Ein Mini-Sheet mit 1–3 Tipps:

1. **„Wie sieht deine Woche aus?“**
   - Wie gewohnt
   - Urlaub / Reise
   - Wenig Zeit
   - Krank / Pause
   - Anders (Freitext oder Sprache: „Mittwoch und Freitag nur Hotel-Gym“)
2. Nur wenn nicht „wie gewohnt“:
   - **„Welche Tage gehen?“** – Mo–So antippen, pro Tag Ort: Gym · Hotel · Draußen · nichts.
   - **„Was hast du dort?“** – nur wenn der Ort neu ist.
3. **Vorschau:** die angepasste Woche, „Deine Ziele bleiben: Kraft · Oberkörper“, und die Taste „Übernehmen“.

### 6.3 Was passiert

- Die bestehende Wochenanpassung (`WeekPlanner`) baut für **alle** Programme die Woche um. Ziele und Grundplan bleiben unverändert.
- Neue Tabelle `weekly_checkins` (Woche, Status, Antworten; mit RLS): Die App weiß geräteübergreifend, ob der Check-in erledigt ist, und kann später „3 Wochen in Folge wie geplant“ zeigen.

---

## 7. Fortschritt läuft weiter – auch über Pausen

Beispiel: Bankdrücken 100 kg × 6, dann 2 Wochen Urlaub mit Calisthenics (Dips, Liegestütze). Danach schlägt die App **102,5 kg** vor.

**Regeln** (deterministisch, im Kit, mit Tests):

1. **Ohne Training der Bewegung:**
   - bis 14 Tage: kein Abzug,
   - 2–4 Wochen: −2,5 bis −5 %,
   - über 4 Wochen: −5 bis −10 %, und die erste Einheit ist wieder ein Einstiegssatz (§ 1.4).
2. **Mit Ersatzreizen derselben Familie:** Calisthenics-Liegestütze und Dips zählen für Drücken, Klimmzüge für Latzug. Sie zählen als Erhaltung, bei genug Sätzen pro Woche sogar als Fortschritt. Dann geht die normale Progression weiter (oberes Ende der Wiederholungen erreicht → nächster Gewichtsschritt).
3. **Die App sagt warum:** „102,5 kg – deine Dips im Urlaub haben die Brust weiter trainiert.“ Oder: „Nach 5 Wochen Pause: 95 kg zum Wiedereinstieg.“
4. **Alles ist ein Vorschlag:** als Vorschlag gekennzeichnet und mit einem Tipp änderbar (Grundregel 4).

---

## 8. Reihenfolge der Umsetzung (Vorschlag)

| Phase | Inhalt | Warum zuerst |
|---|---|---|
| **1 · Vertrauen in die Zahlen** | § 1 Kraftschätzung + Kalibrierung, § 3 Sperrbildschirm, § 4 „Eintragen“ | Falsche Zahlen zerstören das Vertrauen am schnellsten. Kein Server-Umbau nötig. |
| **2 · Onboarding** | § 2 Einzelfragen, Daueraufnahme, KI am Ende, anonyme Anmeldung | Braucht deine Entscheidung zur anonymen Anmeldung, das Deployment der Edge Function und einen Datenschutztext. |
| **3 · Programme & Woche** | § 5 Programme pro Sportart, Orte, Wochenrahmen | Größter Datenumbau (Migration, Aufteilen bestehender Pläne). |
| **4 · Check-in & Pausen** | § 6 Check-in, § 7 Fortschreibung über Pausen | Baut auf Programmen und Orten auf. |

Jede Phase endet mit Tests (Kit, App, RLS, Remote), Screenshots in Hell und Dunkel und einem Commit.

---

## 9. Entscheidungen (2. Dezember 2026)

1. **KI schon vor dem Konto**, per anonymer Anmeldung, wenn sie schnell geht. Es gibt **zwei getrennte Kontingente**:
   - eins für anonyme Nutzer,
   - eins für angemeldete Nutzer,
   - jedes mit einem harten Limit (≈ 60 Anfragen pro Stunde, dazu ein Limit pro Nutzer).

   Ist ein Kontingent leer, wird es auf dem Gerät ausgewertet; es gibt keinen Fehler. Kein Missbrauch der KI-Tokens durch Scraper.
2. **Check-in jeden Sonntag ab 9 Uhr.** Wer an dem Tag die App öffnet, füllt ihn einmal aus.
3. **Mehrere Programme pro Woche sind der Normalfall:** Abwechslung, ohne alles unter „Kraftsport“ zu packen. Zwei Programme am selben Tag sind erlaubt (Vielsportler), aber nicht der Standardfall. **Jeder kann sein Training komplett selbst bauen**, ohne Generator und ohne KI.
4. **Bauen per Diktat:** Übungen werden diktiert („Bankdrücken 3 mal 10 mit 80, dann Latzug 3 mal 12 mit 55“) und daraus wird ein Training. Niemand muss Tabellen mit Sätzen, Wiederholungen und Gewicht abtippen. Das Auslesen läuft auf dem Gerät, ohne KI.
5. **Sperrbildschirm:** Verglichen wird immer derselbe Satz wie im letzten Training (Satz 2 mit Satz 2). Bei einer anderen Maschine oder Übung steht die Empfehlung da, und man korrigiert danach. Ziel ist, dass das kaum nötig ist. Maschinendaten (Hebel, Seilzug-Übersetzung) liefert der Nutzer noch nach.
6. **Anzeige der Stärke:**
   - die 1RM als **eine Zahl**,
   - dazu als Spalte **„8–12 Wdh. schaffst du auf jeden Fall mit X kg“**. Ab 8 Wdh. ist ein Satz ein gültiger Arbeitssatz, und am oberen Ende wird gesteigert.

### Noch offen

- Maschinen- und Studio-Daten (Hebelübersetzung, Seilzüge, typische Gewichtsstufen) – kommen vom Nutzer.
- Anonyme Anmeldung: Bot-Schutz (App Attest oder Captcha) beim Umsetzen von Phase 2 festlegen.
