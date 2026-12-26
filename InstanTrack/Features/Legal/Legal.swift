import SwiftUI

/// Provider details (§ 5 DDG, § 18 Abs. 2 MStV) – the same as in InstanTrain.
/// The same texts are published as web pages in `docs/` (App Store privacy URL).
enum Impressum {
    static let business = "Simon Happ Social Media"
    static let owner = "Simon Happ"
    static let street = "Henners Hof 13"
    static let city = "21217 Seevetal"
    static let email = "simon.happ@gmx.de"
    static let date = "Dezember 2026"

    static let sections: [(title: String, rows: [(label: String, value: String)])] = [
        ("Angaben gemäß § 5 DDG", [
            ("Betreiber", business),
            ("Inhaber", owner),
            ("Anschrift", "\(street)\n\(city)"),
        ]),
        ("Kontakt", [("E-Mail", email)]),
        ("Verantwortlich für den Inhalt gemäß § 18 Abs. 2 MStV", [
            ("Name", owner),
            ("Anschrift", "\(street), \(city)"),
        ]),
        ("Haftungsausschluss", [
            ("Ernährung", "Nährwerte sind Durchschnittswerte aus einer Tabelle, Produktangaben oder Schätzungen und können abweichen. Ziele werden nach allgemeinen Formeln berechnet. Die App ersetzt keine ärztliche oder ernährungsmedizinische Beratung – bei Essstörungen, Krankheiten, in Schwangerschaft oder Stillzeit hol dir bitte fachlichen Rat."),
            ("KI-Erkennung", "Von der KI erkannte Lebensmittel und Mengen werden automatisch erstellt, als Schätzung gekennzeichnet und können Fehler enthalten. Du kannst alles ändern."),
            ("Inhalte von Freunden", "Für Nachrichten und Fotos, die Nutzer:innen einander schicken, sind sie selbst verantwortlich. Unangemessene Inhalte kannst du im Profil der Person über „Melden“ an uns schicken und die Person blockieren."),
        ]),
        ("Datenquellen", [
            ("Open Food Facts", "Produktdaten zu Barcodes und der Online-Suche stammen von Open Food Facts (openfoodfacts.org) und stehen unter der Open Database License (ODbL); einzelne Inhalte unter der Database Contents License."),
            ("Bundeslebensmittelschlüssel", "Die Nährwerte im eingebauten Lebensmittel-Verzeichnis stammen aus: Max Rubner-Institut (2025): Bundeslebensmittelschlüssel (BLS), Version 4.0 — Deutsche Nährstoffdatenbank. Karlsruhe. DOI 10.25826/Data20251217-134202-0. Lizenz: CC BY 4.0 (creativecommons.org/licenses/by/4.0). Von uns geändert: Auswahl von 27 Nährstoffen, Werte gerundet und Einheiten angepasst, Werte unter der Nachweisgrenze als 0, kürzere Namen, Symbole und übliche Portionen ergänzt. Einige wenige Gerichte sind eigene Richtwerte."),
        ]),
    ]
}

/// The privacy policy shown in the app and published in `docs/datenschutz.html`.
/// Bump `version` after a material change: everyone is asked again before the next sign-in.
enum PrivacyPolicy {
    static let version = "1.2"
    static let date = "26. Dezember 2026"
    static let controller = "\(Impressum.owner), \(Impressum.business) · \(Impressum.street), \(Impressum.city) · Kontakt: \(Impressum.email)"

    static let sections: [(title: String, text: String)] = [
        ("Verantwortlich", controller),
        ("Kurz gesagt",
         "Dein Tagebuch bleibt auf deinem iPhone. Auf unseren Server kommt nur, was für dein Profil, Freunde und Chats nötig ist – und Nachrichten nur so lange, bis die App deines Freundes oder deiner Gruppe sie abgeholt hat. Essensfotos und eingesprochene Texte gehen nur zur Erkennung an den Server, wenn du das erlaubst. Keine Werbung, kein Tracking."),
        ("Rechtsgrundlagen",
         "Konto, Freunde und Chat: Nutzung der App (Art. 6 Abs. 1 lit. b DSGVO). Wenn du Check-ins mit Nährwerten oder Essensfotos an Freunde schickst, können das Gesundheitsdaten sein – das geschieht nur mit deiner ausdrücklichen Einwilligung, die du bei der Anmeldung gibst (Art. 6 Abs. 1 lit. a, Art. 9 Abs. 2 lit. a DSGVO) und jederzeit widerrufen kannst. Technisch nötige Server-Protokolle: berechtigtes Interesse an einem sicheren Betrieb (Art. 6 Abs. 1 lit. f DSGVO)."),
        ("Lokal zuerst",
         "Mahlzeiten, Fotos, Ziele, Körperangaben, Wasser und Aktivitäten werden nur auf deinem Gerät gespeichert. Sie sind Teil deines normalen iPhone-Backups (z. B. iCloud-Backup), wenn du das in den iOS-Einstellungen eingeschaltet hast. Ohne Konto verlässt nichts davon dein Gerät."),
        ("Instan-Konto",
         "Für Freunde und Chats brauchst du ein Instan-Konto – dasselbe Konto wie in unserer App InstanTrain. Wir speichern dazu deine E-Mail-Adresse bzw. die Kennung von „Mit Apple anmelden“ oder Google, deinen Anzeigenamen, einen Freundescode und eine Benutzer-ID. Von Apple oder Google erhalten wir nur, was du freigibst (in der Regel E-Mail und Name). Nutzt du auch InstanTrain, gelten dort zusätzlich dessen Datenschutzhinweise."),
        ("Freunde und Chat",
         "Gespeichert werden, wer mit wem befreundet ist und wen du blockiert hast. Deine Freunde sehen deinen Anzeigenamen, dein Profilbild und deinen Track Score. Das Profilbild ist freiwillig: Wir speichern es verkleinert und ohne Metadaten, bis du es änderst, entfernst oder dein Konto löschst; ohne Konto bleibt es auf deinem iPhone. Der Track Score zählt nur, wie viele Fotos du verschickt hast (ein Punkt je Foto und Person), nicht welche. Nachrichten (Text, Check-ins mit der Liste deiner Lebensmittel, Mengen, Kalorien und Nährwerten, ein verkleinertes Essensfoto ohne Metadaten, Reaktionen, „Tagesziel geschafft“) liegen nur so lange auf dem Server, bis die App deines Freundes sie abgeholt hat – danach werden sie dort sofort gelöscht, Fotos eingeschlossen. Nicht abgeholte Nachrichten werden nach spätestens 7 Tagen gelöscht. Auf den Geräten verschwinden gesehene Nachrichten, wenn der Chat geschlossen wird, außer ihr speichert sie – gespeicherte Nachrichten bleiben nur auf dem jeweiligen Gerät. Körpergewicht und Körperdaten werden nie an Freunde geschickt."),
        ("Gruppen",
         "Für Gruppen speichern wir den Gruppennamen, wer dazugehört, seit wann und wer die Gruppe verwaltet (höchstens 10 Personen). Alle in einer Gruppe sehen die Anzeigenamen und Profilbilder der anderen und alles, was hineingeschickt wird – auch wenn sie nicht miteinander befreundet sind. Jedes Mitglied kann eigene Freunde dazuholen, du kannst jederzeit gehen. Für die Zustellung gilt dasselbe wie im Chat zu zweit: Jede Nachricht wird gelöscht, sobald die jeweilige App sie abgeholt hat, das gemeinsame Foto mit der letzten Abholung oder kurz danach beim stündlichen Aufräumen auf dem Server, nicht Abgeholtes nach spätestens 7 Tagen. Verlässt die letzte Person die Gruppe, wird sie gelöscht."),
        ("Melden und Blockieren",
         "Über „Melden“ im Profil der Person oder in der Gruppe öffnet sich eine vorbereitete E-Mail an uns mit dem Namen und der Nutzer-ID der Person (bei Gruppen auch der Gruppen-ID), aber ohne Chatinhalte – was du beschreibst, entscheidest du. Blockieren beendet die Freundschaft, verhindert neue Anfragen in beide Richtungen und stoppt die Nachrichten zwischen euch auch in gemeinsamen Gruppen."),
        ("Apple Health",
         "Gelesen werden nur Schritte, aktive Energie und Workouts – nur auf deinem Gerät, um sie im Tagebuch zu zeigen und dein Tagesziel an deine Bewegung anzupassen. Diese Werte werden nie hochgeladen, nicht ins Backup übernommen und nie für Werbung oder Analysen genutzt. Freunde sehen höchstens, dass du dein Tagesziel geschafft hast – nie deine Schritte oder Workouts. In Apple Health wird nichts geschrieben."),
        ("Kamera, Fotos, Mikrofon",
         "Die Kamera nutzt die App für Essensfotos und Barcodes, das Mikrofon zum Einsprechen. Die Spracherkennung von Apple läuft auf dem Gerät, wenn das möglich ist, sonst auf Servern von Apple; wir speichern keine Aufnahmen. Wählst du ein Bild aus deinen Fotos, sieht die App nur dieses eine Bild."),
        ("Auswertung auf dem Gerät",
         "Auf deinem iPhone läuft keine KI für dein Essen. Ohne die freiwillige Erkennung wertet die App nur einfache Sätze nach festen Regeln aus und schlägt Nährwerte in der eingebauten Tabelle nach. Dabei verlässt nichts dein Gerät. Aus den Mengen in deinem Tagebuch lernt die App deine üblichen Portionen, ebenfalls nur auf deinem iPhone."),
        ("Genaue Erkennung von Fotos und Gesagtem (freiwillig)",
         "Nur wenn du mit deinem Instan-Konto zustimmst: Dann geht dein Essensfoto – verkleinert, ohne Ort und andere Metadaten – oder der Text, den du eingesprochen oder getippt hast, über unseren Server (Supabase) an Cloudflare, Inc. (Workers AI). Deine Sprachaufnahme schicken wir nicht mit. Dort erkennt das KI-Modell Gemma 4 die Lebensmittel und schätzt die Menge. Wir speichern weder Foto oder Text noch das Ergebnis auf dem Server. Cloudflare bekommt nur das Foto oder den Text, nicht deinen Namen oder dein Konto, bewahrt es nach eigenen Angaben nach der Auswertung nicht auf und trainiert damit keine KI. Wir zählen nur, wie viele Fotos und Texte dein Konto pro Tag erkennen lässt, und löschen diese Zahl, wenn du die Erkennung nach mehr als 7 Tagen wieder nutzt, spätestens mit deinem Konto. Rechtsgrundlage ist deine ausdrückliche Einwilligung (Art. 6 Abs. 1 lit. a, Art. 9 Abs. 2 lit. a DSGVO), denn Angaben zu deinem Essen können Gesundheitsdaten sein. Du kannst sie jederzeit im Profil unter „KI“ für die Zukunft widerrufen; die App erkennt dann keine Fotos mehr und wertet nur noch einfache Sätze aus. KI-Ergebnisse können falsch sein – prüfe sie, bevor du sie einträgst."),
        ("Open Food Facts",
         "Wenn du einen Barcode scannst oder online nach Produkten suchst, schickt die App den Barcode bzw. Suchbegriff an Open Food Facts (gemeinnütziger Verein, Frankreich). Dabei wird technisch deine IP-Adresse übertragen, aber keine Konto- oder Tagebuchdaten."),
        ("Mitteilungen",
         "Erinnerungen an deine Check-ins plant die App lokal auf deinem Gerät. Es gibt keine Push-Dienste von Drittanbietern."),
        ("Empfänger und Drittländer",
         "Auftragsverarbeiter für Konto, Freunde und Chat ist Supabase Inc. (Datenbank, Anmeldung, Dateispeicher), für die freiwillige genaue Erkennung zusätzlich Cloudflare, Inc. Beide können Daten auch in den USA verarbeiten; Grundlage sind EU-Standardvertragsklauseln bzw. das EU-US Data Privacy Framework. Bei „Mit Apple anmelden“ oder Google gelten zusätzlich deren Datenschutzbestimmungen. Wir verkaufen keine Daten und geben sie nicht für Werbung weiter."),
        ("Speicherdauer",
         "Konto, Name, Profilbild, Track Score, Freundescode, Freundschaften und Gruppenmitgliedschaften bleiben, bis du sie oder dein Konto löschst. Nachrichten und Fotos auf dem Server: bis zur Abholung, höchstens 7 Tage."),
        ("Keine Werbung, kein Tracking",
         "Keine Werbung, keine Analyse- oder Tracking-Dienste, kein Profiling."),
        ("Löschen",
         "Im Profil unter „Konto löschen“ entfernst du dein Instan-Konto mit allen Server-Daten – für InstanTrack und InstanTrain. Lokale Daten löschst du, indem du die App löschst. Einzelne Freunde kannst du jederzeit entfernen oder blockieren."),
        ("Alter",
         "Die Freunde- und Chatfunktion und die genaue Erkennung richten sich an Personen ab 16 Jahren."),
        ("Deine Rechte",
         "Du hast das Recht auf Auskunft, Berichtigung, Löschung, Einschränkung der Verarbeitung, Datenübertragbarkeit, Widerspruch und Widerruf deiner Einwilligung (mit Wirkung für die Zukunft) – schreib uns an \(Impressum.email). Du kannst dich außerdem bei einer Datenschutz-Aufsichtsbehörde beschweren, z. B. bei der Landesbeauftragten für den Datenschutz Niedersachsen."),
    ]
}

struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Version \(PrivacyPolicy.version) · Stand \(PrivacyPolicy.date)")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(PrivacyPolicy.sections, id: \.title) { section in
                    Card {
                        Text(section.title).font(.headline)
                        Text(section.text).font(.subheadline).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Datenschutz")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ImpressumView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Impressum.sections, id: \.title) { section in
                    Card {
                        Text(section.title).font(.headline)
                        ForEach(section.rows, id: \.label) { row in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.label).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                                Text(row.value).font(.subheadline)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                Text("Stand: \(Impressum.date)").font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Impressum")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A legal page as a sheet (from screens without a navigation stack, e.g. the welcome step).
struct LegalSheet: View {
    enum Page: String, Identifiable {
        case privacy, impressum
        var id: String { rawValue }
    }

    let page: Page
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .privacy: PrivacyPolicyView()
                case .impressum: ImpressumView()
                }
            }
            .doneButton { dismiss() }
        }
    }
}
