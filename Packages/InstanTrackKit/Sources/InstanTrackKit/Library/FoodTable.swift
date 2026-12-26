import Foundation

/// The Bundeslebensmittelschlüssel (BLS 4.0, Max Rubner-Institut, CC BY 4.0): about 7 100 foods and dishes with measured or
/// calculated values. Bundled as `bls.tsv` (made by `scripts/build_food_table.py`), so it works offline.
/// `FoodLibrary` stays on top: friendly names, portions and synonyms for everyday foods, linked to a row of this table.
public enum FoodTable {
    struct Row: Sendable {
        let code: String
        let name: String
        /// Tab-separated values; only read when the food is needed.
        let values: Substring
        /// Everything in the name, normalised – for searching.
        let words: [String]
        let stems: [String]
        /// The words that say what it is, each with its synonyms ("Karotte/Möhre"). Without preparation and additions in brackets.
        let core: [Set<String>]
        /// How many of them come before "mit", "aus", "(" or a comma: "Linsensuppe mit Gemüse" is a Linsensuppe.
        let head: Int
        let preparation: Set<String>
    }

    /// The order of `COLUMNS` in the script, after code and name.
    private static let micronutrients: [Micronutrient] = [
        .fiber, .vitaminA, .vitaminC, .vitaminD, .vitaminE, .vitaminK, .vitaminB1, .vitaminB2, .niacin, .vitaminB6, .folate,
        .vitaminB12, .potassium, .calcium, .magnesium, .iron, .zinc, .phosphorus, .iodine,
    ]

    /// Code → name and values. Cheap to read; taking the names apart (`rows`) is not.
    private static let lines: [(code: String, name: String, values: Substring)] = {
        guard let url = Bundle.module.url(forResource: "bls", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            return parts.count == 3 ? (String(parts[0]), String(parts[1]), parts[2]) : nil
        }
    }()
    private static let index: [String: Int] = Dictionary(lines.enumerated().map { ($1.code, $0) }, uniquingKeysWith: { a, _ in a })
    static let rows: [Row] = lines.map { row(code: $0.code, name: $0.name, values: $0.values) }
    /// Stem of a core word → rows.
    private static let byCore: [String: [Int]] = {
        var result: [String: [Int]] = [:]
        for (position, row) in rows.enumerated() { for word in Set(row.core.joined()) { result[word, default: []].append(position) } }
        return result
    }()

    /// Reading 7 000 names takes a moment: do it once in the background after the start.
    public static func warmUp() { _ = byCore.count + FoodLibrary.foods.count }

    public static var count: Int { lines.count }

    public static func food(id: String) -> FoodItem? {
        guard id.hasPrefix("bls:"), let position = index[String(id.dropFirst(4))] else { return nil }
        let line = lines[position]
        return item(row(code: line.code, name: line.name, values: line.values))
    }

    static func nutrients(code: String) -> Nutrients? { index[code].map { nutrients(lines[$0].values) } }

    // MARK: Find

    /// Ranked: the food itself before foods with something in it, short names before long ones.
    static func search(_ query: String, limit: Int, excluding: Set<String> = []) -> [(food: FoodItem, score: Int)] {
        let words = split(query)
        guard let first = words.first, first.count >= 2 else { return [] }
        let stems = words.map(TextNormalizer.stem)
        var hits: [(position: Int, score: Int)] = []
        for (position, row) in rows.enumerated() where !excluding.contains(row.code) {
            var score = 0, complete = true
            for (word, stem) in zip(words, stems) {
                if row.words.first == word || row.stems.first == stem { score += 30 }
                else if row.stems.contains(stem) { score += 24 }
                else if row.words.contains(where: { $0.hasPrefix(word) }) { score += 18 }
                else if word.count >= 4, row.words.contains(where: { $0.hasSuffix(stem) || $0.hasSuffix(word) }) { score += 12 }
                else if word.count >= 4, row.words.contains(where: { $0.contains(word) }) { score += 6 }
                else { complete = false; break }
            }
            guard complete else { continue }
            hits.append((position, score * 60 / (30 * words.count) - min(20, row.words.count * 2)
                - (row.stems.contains(where: rare.contains) ? 10 : 0)))
        }
        return hits.sorted { ($0.score, rows[$1.position].name) > ($1.score, rows[$0.position].name) }.prefix(limit).map { (item(rows[$0.position]), $0.score) }
    }

    /// The row that is this food: every word of the name is in the row, and the row names nothing else ("Lasagne" is not
    /// "Spinatlasagne"). When there is none, a variant of it ("Linsensuppe mit Gemüse") counts if its energy fits.
    /// Between preparations the words decide, then the energy the AI saw, then how it is usually eaten.
    /// nil when nothing fits or the energy is far away: then the estimate is more honest.
    static func match(_ query: String, kcal: Double? = nil) -> FoodItem? {
        let asked = parse(query)
        guard !asked.core.isEmpty else { return nil }
        let wanted = asked.core.map { $0.first ?? "" }
        var candidates = Set(byCore[wanted[0]] ?? [])
        for word in wanted.dropFirst() { candidates.formIntersection(byCore[word] ?? []) }
        var best: (distance: Double, position: Int)?
        for position in candidates {
            let row = rows[position]
            func isWanted(_ names: Set<String>) -> Bool { !names.isDisjoint(with: wanted) }
            let isExact = row.core.allSatisfy(isWanted)
            guard isExact || (row.head > 0 && row.core.prefix(row.head).allSatisfy(isWanted) && wanted.count <= row.head && row.core.count <= row.head + 3) else { continue }
            let energy = nutrients(row.values).kcal ?? 0
            var distance = isExact ? 0 : 1 + Double(row.core.count) * 0.05
            let missing = asked.preparation.subtracting(row.preparation).count
            distance += Double(row.words.count) * 0.02 + Double(missing) * 2
            distance += Double(row.preparation.subtracting(asked.preparation).intersection(special).count) * 0.3
            if let kcal, kcal > 5 || energy > 5 {
                // 20 kcal more or less say nothing; the double says it is something else.
                let gap = abs(log((energy + 20) / (kcal + 20)))
                if gap > (isExact && missing == 0 ? 0.6 : 0.3) { continue }
                distance += gap
            }
            if asked.preparation.isEmpty { distance += unusual(row) * (kcal == nil ? 1 : 0.15) }
            if best.map({ (distance, position) < $0 }) ?? true { best = (distance, position) }
        }
        return best.map { item(rows[$0.position]) }
    }

    /// Meat, noodles and rice are eaten cooked, fruit raw.
    private static func unusual(_ row: Row) -> Double {
        let raw = row.preparation.contains("roh"), group = row.code.first ?? " "
        let eatenRaw = "FM".contains(group) || (group == "G" && !raw && row.preparation.isEmpty)
        if eatenRaw { return row.preparation.isEmpty || raw ? 0 : 0.5 }
        if "TUVEKC".contains(group) { return raw || row.preparation.contains("tiefgefror") ? 0.6 : 0 }
        return 0
    }

    // MARK: Names

    /// Preparation and storage: they choose the row, but are no other food. Stemmed.
    private static let preparations = Set([
        "roh", "gekocht", "gedünstet", "gedämpft", "gegart", "gargezogen", "pochiert", "gebraten", "geschmort", "gegrillt", "gebacken",
        "frittiert", "getoastet", "geröstet", "blanchiert", "tiefgefroren", "konserve", "abgetropft", "getrocknet", "geräuchert",
        "ungesüßt", "gesüßt", "ungesalzen", "gesalzen", "zubereitet",
    ].map(stem))
    /// Rarely what somebody looks for: further down in the search.
    private static let rare = Set(["innereien", "herz", "leber", "magen", "niere", "hirn", "tiefgefroren", "mehl", "stärke", "kleie", "grieß"].map(stem))
    /// Nobody leaves these out when naming a food.
    private static let special = Set(["gesüßt", "frittiert", "getrocknet", "konserve", "geräuchert", "getoastet"].map(stem))
    /// Says nothing about which food it is.
    private static let neutral = Set([
        "frisch", "reif", "mind", "max", "fett", "i", "tr", "bis", "ohne", "pasteurisiert", "natur", "einfach", "klassisch", "normal", "getränk",
        "gemischt", "diverse", "sorten", "und", "mit", "in", "aus", "der", "die", "das", "von", "vom", "auf", "eigenen", "saft", "g", "ml", "ca",
        "portion", "stück", "scheibe", "fertigprodukt", "hausgemacht", "selbstgemacht", "warm", "kalt", "klein", "groß", "ganz", "geschält", "ungeschält", "fein",
        "grob", "zerkleinert", "naturtrüb", "hell", "trocken", "al", "forno", "stückig", "poliert", "parboiled", "eifrei",
    ].map(stem))
    /// Everyday word → the word of the table.
    private static let synonyms: [String: String] = Dictionary([
        ("brokkoli", "broccoli"), ("nudel", "teigwaren"), ("nudeln", "teigwaren"), ("pasta", "teigwaren"), ("jogurt", "joghurt"), ("mayo", "mayonnaise"), ("möhre", "karotte"), ("süßkartoffel", "batate"), ("salzkartoffel", "kartoffel"),
        ("croûton", "crouton"), ("cocktailtomate", "tomate"), ("cherrytomate", "tomate"),
    ].map { (stem($0), stem($1)) }, uniquingKeysWith: { first, _ in first })

    private static func stem(_ word: String) -> String { TextNormalizer.stem(TextNormalizer.normalize(word)) }

    private static func split(_ text: String) -> [String] {
        TextNormalizer.normalize(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func parse(_ name: String) -> (core: [Set<String>], head: Int, preparation: Set<String>) {
        var core: [Set<String>] = [], head: Int?, preparation = Set<String>()
        // What stands in brackets explains the name.
        let plain = name.replacing(/\([^)]*\)/, with: " | ").replacing(",", with: " , ").replacing("-", with: " ")
        for chunk in plain.split(separator: " ") {
            if head == nil, !core.isEmpty, ["mit", "aus", "in", "mind.", "|", ","].contains(chunk) { head = core.count }
            // "Karotte/Möhre": two names for one thing.
            var names = Set<String>()
            for word in split(String(chunk)) {
                let stem = TextNormalizer.stem(word)
                if preparations.contains(stem) { preparation.insert(stem) }
                else if neutral.contains(stem) || word.allSatisfy(\.isNumber) { continue }
                else {
                    let common = stem.hasSuffix("soss") ? stem.dropLast(4) + "sauc" : stem
                    names.insert(synonyms[common] ?? common)
                }
            }
            if !names.isEmpty, !core.contains(where: { !$0.isDisjoint(with: names) }) { core.append(names) }
        }
        return (core, head ?? core.count, preparation)
    }

    private static func row(code: String, name: String, values: Substring) -> Row {
        let words = split(name), parsed = parse(name)
        return Row(code: code, name: name, values: values, words: words, stems: words.map(TextNormalizer.stem),
                   core: parsed.core, head: parsed.head, preparation: parsed.preparation)
    }

    // MARK: Food

    private static func nutrients(_ text: Substring) -> Nutrients {
        let values = text.split(separator: "\t", omittingEmptySubsequences: false).map { Double($0) }
        func value(_ index: Int) -> Double? { index < values.count ? values[index] : nil }
        var micros: [Micronutrient: Double] = [:]
        for (offset, nutrient) in micronutrients.enumerated() { if let amount = value(8 + offset) { micros[nutrient] = amount } }
        return Nutrients(kcal: value(0), protein: value(1), carbs: value(2), fat: value(3), sugar: value(4), saturatedFat: value(5),
                         salt: value(6), micros: micros)
    }

    private static func item(_ row: Row) -> FoodItem {
        let nutrients = nutrients(row.values), look = look(row, kcal: nutrients.kcal ?? 0)
        return FoodItem(id: "bls:\(row.code)", name: row.name, emoji: look.emoji, category: look.category, unit: look.unit,
                        per100: nutrients, portions: [look.portion], source: .table)
    }

    /// The table has no pictures and no portions. The portion is only where the stepper starts when you pick a food yourself –
    /// the AI's amount never depends on it.
    private static func look(_ row: Row, kcal: Double) -> (emoji: String, category: FoodCategory, unit: MeasureUnit, portion: Portion) {
        func has(_ parts: String...) -> Bool { parts.contains { part in row.words.contains { $0.hasPrefix(part) } } }
        func ends(_ parts: String...) -> Bool { parts.contains { part in row.words.contains { $0.count > part.count && $0.hasSuffix(part) } } }
        let isPowder = has("pulver", "instantpulver") || ends("pulver")
        let first = row.words.first ?? ""
        let isLiquid = !isPowder && ("NP".contains(row.code.first ?? " ") || row.words.contains("getrank") || first.hasSuffix("drink") || ends("nektar", "smoothie", "mischgetrank")
            || (first.hasSuffix("saft") && "FG".contains(row.code.first ?? " ")) || has("smoothie", "milchshake") || (row.code.hasPrefix("M1") && has("milch", "vollmilch", "h", "buttermilch")))
        if isLiquid {
            if row.code.first == "P" {
                if kcal > 150 { return ("🥃", .drink, .milliliter, Portion(name: "Glas", amount: 20)) }
                return (has("wein", "rotwein", "weisswein", "sekt") || ends("wein") ? "🍷" : "🍺", .drink, .milliliter, Portion(name: "Glas", amount: 200))
            }
            let emoji = has("kaffee", "cappuccino", "espresso", "latte") ? "☕️" : has("tee") || ends("tee") ? "🍵" : row.code.first == "M" ? "🥛" : "🥤"
            return (emoji, .drink, .milliliter, Portion(name: "Glas", amount: 200))
        }
        func food(_ emoji: String, _ category: FoodCategory, _ name: String, _ amount: Double) -> (String, FoodCategory, MeasureUnit, Portion) {
            (emoji, category, .gram, Portion(name: name, amount: amount))
        }
        // The name decides; the food group only where its picture is right for all of it. Otherwise none (`FoodEmoji`).
        let known = FoodEmoji.find(row.name), none = FoodEmoji.none
        switch row.code.first {
        case "B": return ends("brotchen") || has("brotchen") ? food("🥖", .grain, "Stück", 60) : food(known ?? "🍞", .grain, "Scheibe", 50)
        case "C": return food(known ?? "🌾", .grain, "Portion", row.preparation.isDisjoint(with: ["gekocht", "gedampft", "gegart"]) ? 60 : 180)
        case "D": return food(known ?? none, .snack, "Stück", kcal > 400 ? 30 : 100)
        case "E":
            if has("huhnerei", "ganseei", "entenei", "wachtelei") || first.hasSuffix("ei") { return food("🥚", .protein, "Stück", 55) }
            return food(known ?? "🍝", .grain, "Portion", 200)
        case "F": return food(known ?? none, .fruit, "Portion", 150)
        case "G": return food(known ?? none, .vegetable, "Portion", 150)
        case "H": return kcal > 400 ? food(known ?? none, .fat, "Handvoll", 30) : food(known ?? "🫘", .protein, "Portion", 150)
        case "K": return food(known ?? none, .vegetable, "Portion", 200)
        case "M": return kcal > 200 ? food(known ?? "🧀", .dairy, "Scheibe", 30) : food(known ?? "🥛", .dairy, "Portion", 150)
        case "Q": return food(known ?? none, .fat, "Esslöffel", 10)
        case "R": return food(known ?? "🧂", .dish, "Teelöffel", 5)
        case "S": return has("eis") || ends("eis") ? food("🍨", .snack, "Kugel", 60) : food(known ?? none, .snack, "Portion", 25)
        case "T": return food(known ?? "🐟", .protein, "Portion", 150)
        case "U": return food(known ?? "🥩", .protein, "Portion", 150)
        case "V": return food(known ?? "🍗", .protein, "Portion", 150)
        case "W": return food(known ?? "🌭", .protein, "Portion", 50)
        default:
            // What it is stands before "mit": a dip with herbs is a dip, noodles with a cream sauce are a plate.
            let head = row.words.prefix { !["mit", "in", "fur"].contains($0) }
            if head.contains(where: { word in ["sauce", "sosse", "dressing", "dip"].contains { word.hasSuffix($0) } }) { return food(known ?? none, .dish, "Portion", 60) }
            if has("salat") || ends("salat") { return food("🥗", .dish, "Portion", 200) }
            if ends("suppe", "eintopf", "bruhe") { return food("🍲", .dish, "Teller", 300) }
            return food(known ?? none, .dish, "Portion", 250)
        }
    }
}
