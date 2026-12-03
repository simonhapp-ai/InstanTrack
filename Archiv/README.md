# Archiv

## InstanTrack-mit-Ernaehrung

Die komplette App mit Kalorientracker, Stand 2. Dezember 2026 (Commit `5ca988c`, Git-Tag `archiv/mit-ernaehrung`).

Inhalt:

- Ernährung: Open-Food-Facts-Suche, Barcode, KI-Eingabe, Makros
- Energieziele aus Wunschgewicht, Schritten und Training (`EnergyTargetEngine`)
- Monatskalender Essen/Training

Gedacht als Grundlage für eine eigene App der Instan-Reihe.

Die Ordnerkopie dient nur zum Nachlesen. Sie ist in kein Xcode-Projekt eingebunden und wird nicht gebaut.

Zum Weiterarbeiten am besten vom Tag aus starten:

```bash
git switch -c ernaehrung archiv/mit-ernaehrung
```

Die Supabase-Tabellen `food_products` und `food_entries` bleiben bestehen; der MVP nutzt sie nur nicht mehr.
