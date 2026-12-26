import Foundation

/// Which picture a food gets. Rule: the right emoji or none – never a wrong one. Without one the app shows the first two letters
/// on a coloured disc (`initials`).
public enum FoodEmoji {
    /// Stored for "there is no fitting one".
    public static let none = "🍽️"

    /// Stand-ins from older versions that say nothing about the food.
    private static let meaningless: Set<String> = ["", "🍽️", "🍽", "🛒", "🟣", "🔴", "🟫", "🥢"]

    /// The emoji to show, nil = use the initials.
    public static func shown(_ emoji: String, name: String) -> String? {
        meaningless.contains(emoji) ? find(name) : emoji
    }

    /// "Quitte" → "Qu"
    public static func initials(_ name: String) -> String {
        let word = name.split { !$0.isLetter && !$0.isNumber }.first ?? "?"
        return word.prefix(1).uppercased() + word.dropFirst().prefix(1).lowercased()
    }

    /// The fitting emoji for a German food name. In German the end of a word says what it is ("Apfelkuchen" is a Kuchen), so endings
    /// count first and the longest one wins; beginnings only for a few safe ones ("Hähnchenbrust").
    public static func find(_ name: String) -> String? {
        // "Nudeln mit Tomaten", "Kuchen, Apfel": what comes first is what it is.
        var head = name.lowercased()
        for cut in [",", "(", " mit ", " aus ", " in ", " auf ", " ohne "] {
            if let range = head.range(of: cut), range.lowerBound != head.startIndex { head = String(head[..<range.lowerBound]) }
        }
        let words = TextNormalizer.words(head)
        var best: (length: Int, emoji: String)?
        for word in words {
            let forms = Set([word, TextNormalizer.stem(word)])
            for (key, emoji, stem) in endings where key.count > (best?.length ?? 0) {
                let isMatch = forms.contains(key) || (stem.count > 2 && forms.contains(stem))
                    || forms.contains { form in (key.count > 3 && form.hasSuffix(key)) || (stem.count > 3 && form.hasSuffix(stem)) }
                if isMatch { best = (key.count, emoji) }
            }
        }
        if let best { return best.emoji }
        for word in words { if let match = beginnings.first(where: { word.hasPrefix($0.0) }) { return match.1 } }
        return words.contains { $0.hasSuffix("fleisch") } ? "🥩" : nil
    }

    private static let endings: [(key: String, emoji: String, stem: String)] = [
        "🍎": "apfel", "🍐": "birne", "🍌": "banane", "🍊": "orange mandarine clementine grapefruit", "🍋": "zitrone limette",
        "🍓": "erdbeere", "🫐": "heidelbeere blaubeere", "🍇": "traube", "🍒": "kirsche", "🍑": "pfirsich aprikose nektarine",
        "🥭": "mango", "🍍": "ananas", "🥝": "kiwi", "🍉": "wassermelone", "🍈": "melone", "🥥": "kokosnuss kokosmilch",
        "🥑": "avocado guacamole", "🍅": "tomate ketchup", "🥒": "gurke zucchini", "🥕": "karotte mohre", "🥦": "brokkoli blumenkohl",
        "🫑": "paprika", "🌶️": "chili peperoni", "🌽": "mais zuckermais", "🍆": "aubergine", "🧅": "zwiebel", "🧄": "knoblauch",
        "🥬": "spinat kohl mangold wirsing lauch", "🍄": "champignon pilz pfifferling", "🥔": "kartoffel", "🍠": "susskartoffel", "🎃": "kurbis",
        "🫛": "erbse edamame", "🫘": "bohne linse kichererbse hummus", "🥗": "salat bowl",
        "🍚": "reis risotto", "🍘": "reiswaffel", "🍝": "nudel pasta spaghetti lasagne penne makkaroni spatzle tortellini ravioli",
        "🍞": "brot toast", "🥖": "baguette brotchen", "🥐": "croissant", "🥨": "brezel laugenstange", "🥯": "bagel",
        "🥣": "musli porridge cornflakes haferflocken joghurt quark skyr", "🥞": "pfannkuchen pancake", "🧇": "waffel", "🫓": "fladenbrot naan",
        "🥚": "ei eier huhnerei", "🍳": "ruhrei spiegelei omelett", "🍗": "hahnchen huhn huhnchen chicken geflugel nuggets", "🦃": "pute truthahn",
        "🦆": "ente", "🥩": "steak rind schwein hackfleisch", "🥓": "speck bacon schinken", "🌭": "wurst wurstchen hotdog", "🍖": "frikadelle rippchen",
        "🐟": "fisch lachs forelle kabeljau hering makrele", "🍤": "garnele shrimp scampi", "🦞": "hummer", "🦀": "krabbe",
        "🦑": "tintenfisch calamari", "🦪": "muschel auster",
        "🧀": "kase gouda mozzarella feta parmesan camembert", "🧈": "butter margarine", "🥛": "milch", "🫒": "olive olivenol",
        "🥜": "erdnuss erdnussbutter cashew cashewkern", "🌰": "mandel walnuss haselnuss kastanie", "🍯": "honig",
        "🍫": "schokolade kakao riegel", "🍪": "keks cookie platzchen", "🍰": "kuchen torte", "🧁": "muffin cupcake", "🍩": "donut berliner",
        "🍨": "eis eiscreme speiseeis vanilleeis schokoladeneis", "🍬": "bonbon gummibarchen fruchtgummi", "🍮": "pudding", "🍿": "popcorn",
        "🍕": "pizza", "🍔": "burger", "🌯": "burrito wrap", "🌮": "taco", "🥙": "doner kebab gyros", "🥪": "sandwich", "🍣": "sushi",
        "🍜": "ramen pho", "🍛": "curry", "🍲": "suppe eintopf gulasch bruhe", "🥘": "paella", "🥟": "gyoza dumpling maultasche teigtasche",
        "🧆": "falafel", "🍟": "pommes",
        "☕️": "kaffee cappuccino espresso latte", "🍵": "tee krautertee fruchtetee schwarztee", "🧃": "saft schorle",
        "🥤": "cola limonade limo smoothie shake milchshake eistee energydrink", "🍺": "bier", "🍷": "wein", "🥂": "sekt prosecco champagner",
        "💧": "wasser", "🍸": "cocktail",
    ].flatMap { emoji, keys in keys.split(separator: " ").map { (String($0), emoji, TextNormalizer.stem(String($0))) } }
        // A fixed order, so equal lengths always give the same answer.
        .sorted { $0.0 < $1.0 }

    private static let beginnings: [(String, String)] = [
        ("hahnchen", "🍗"), ("huhner", "🍗"), ("puten", "🦃"), ("rinder", "🥩"), ("rinds", "🥩"), ("schweine", "🥩"), ("lachs", "🐟"), ("thunfisch", "🐟"),
        ("garnelen", "🍤"), ("kartoffel", "🥔"), ("apfel", "🍎"), ("tomaten", "🍅"), ("avocado", "🥑"), ("schoko", "🍫"), ("nudel", "🍝"),
        ("kurbis", "🎃"), ("spinat", "🥬"), ("erdnuss", "🥜"), ("zwiebel", "🧅"),
    ]
}
