import Foundation

/// One label of Apple's built-in image classifier (Vision): English identifier, 0…1, and whether Apple's own
/// precision curve calls it reliable.
public struct PhotoLabel: Hashable, Sendable {
    public var identifier: String
    public var confidence: Double
    public var isReliable: Bool

    public init(_ identifier: String, confidence: Double, isReliable: Bool) {
        self.identifier = identifier
        self.confidence = confidence
        self.isReliable = isReliable
    }
}

/// Image labels → foods from the library. For iPhones without Apple Intelligence: free, offline, every device.
/// The classifier knows *what* is there, never how much – amounts are the usual portion and editable.
public enum PhotoLabelMapper {
    public struct Guess: Hashable, Sendable {
        /// Goes on the plate right away (still editable).
        public var found: [FoodItem] = []
        /// Offered as one-tap chips.
        public var suggestions: [FoodItem] = []

        public var isEmpty: Bool { found.isEmpty && suggestions.isEmpty }
    }

    static let minimumConfidence = 0.12
    /// Clear enough for the plate even where Apple's precision curve is strict (it often is for fruit).
    static let clearConfidence = 0.4
    static let maxFound = 4
    static let maxSuggestions = 6

    public static func guess(_ labels: [PhotoLabel], in foods: [FoodItem] = FoodLibrary.foods) -> Guess {
        let byID = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var sure: [FoodItem] = []
        var maybe: [FoodItem] = []
        // "Fried egg" is also labelled "egg": the more precise one wins.
        let names = Set(labels.filter { $0.isReliable || $0.confidence >= minimumConfidence }.map(\.identifier))
        let hidesEgg = !names.isDisjoint(with: ["fried_egg", "scrambled_eggs", "omelet"])
        for label in labels.sorted(by: { $0.confidence > $1.confidence }) where !(hidesEgg && label.identifier == "egg") {
            let exact = foodIDs[label.identifier]
            guard label.isReliable || label.confidence >= minimumConfidence,
                  let id = exact ?? vagueIDs[label.identifier], let food = byID["lib:\(id)"], seen.insert(id).inserted else { continue }
            if exact != nil && (label.isReliable || label.confidence >= clearConfidence) { sure.append(food) } else { maybe.append(food) }
        }
        // A dish already contains its ingredients: pizza + cheese + tomato is one pizza.
        if let dish = sure.first(where: { $0.category == .dish }) {
            maybe = sure.filter { $0.id != dish.id } + maybe
            sure = [dish]
        } else if sure.count > maxFound {
            maybe = sure[maxFound...] + maybe
            sure = Array(sure[..<maxFound])
        }
        return Guess(found: sure, suggestions: Array(maybe.prefix(maxSuggestions)))
    }

    /// Labels that name one food clearly.
    static let foodIDs: [String: String] = [
        "almond": "mandeln", "apple": "apfel", "apricot": "aprikose", "asparagus": "spargel", "avocado": "avocado",
        "bacon": "bacon", "bagel": "bagel", "banana": "banane", "beer": "bier", "bell_pepper": "paprika", "blackberry": "himbeeren",
        "blueberry": "heidelbeeren", "broccoli": "brokkoli", "brownie": "brownie", "burrito": "burrito", "butter": "butter",
        "cake_regular": "kuchen", "birthday_cake": "kuchen", "cantaloupe": "honigmelone", "carrot": "karotte", "cauliflower": "blumenkohl",
        "cereal": "muesli", "cheesecake": "kaesekuchen", "cherry": "kirschen", "chocolate": "schokolade", "coffee": "kaffee",
        "cookie": "keks", "corn": "mais", "croissant": "croissant", "cucumber": "gurke", "cupcake": "muffin", "curry": "curry",
        "donut": "donut", "dumpling": "teigtaschen", "egg": "ei", "eggplant": "aubergine", "falafel": "falafel",
        "fried_chicken": "backhaehnchen", "fried_egg": "spiegelei", "fries": "pommes", "grape": "trauben", "grapefruit": "grapefruit",
        "green_beans": "bohnen", "grilled_chicken": "haehnchen", "gyoza": "teigtaschen", "ham": "schinken", "hamburger": "burger",
        "honeydew": "honigmelone", "hotdog": "hotdog", "hummus": "hummus", "ice_cream": "eis", "juice": "orangensaft", "kebab": "doener",
        "kiwi": "kiwi", "lettuce": "salat", "mandarine": "mandarine", "mango": "mango", "milkshake": "milchshake", "muffin": "muffin",
        "mushroom": "champignons", "naan": "naan", "nectarine": "pfirsich", "oatmeal": "haferflocken", "omelet": "omelett",
        "onion": "zwiebel", "oranges": "orange", "paella": "paella", "pancake": "pfannkuchen", "pasta": "nudeln", "pea": "erbsen",
        "peach": "pfirsich", "pear": "birne", "pepperoni": "salami", "pineapple": "ananas", "pita": "naan", "pizza": "pizza",
        "plum": "pflaume", "pomegranate": "granatapfel", "popcorn": "popcorn", "potato": "kartoffeln", "pretzel": "breze",
        "pudding": "pudding", "pumpkin": "kuerbis", "quinoa": "quinoa", "ramen": "ramen", "raspberry": "himbeeren", "red_wine": "wein",
        "rice": "reis", "risotto": "risotto", "salad": "salat", "salami": "salami", "salmon": "lachs", "sandwich": "sandwich",
        "sausage": "bratwurst", "scrambled_eggs": "ruehrei", "shawarma": "doener", "smoothie": "smoothie", "soup": "suppe",
        "spaghetti": "nudeln", "spinach": "spinat", "springroll": "fruehlingsrolle", "steak": "steak", "stir_fry": "wokgemuese",
        "strawberry": "erdbeeren", "sushi": "sushi", "taco": "taco", "tea_drink": "tee", "tiramisu": "tiramisu", "tomato": "tomate",
        "tuna": "thunfisch", "waffle": "waffel", "watermelon": "wassermelone", "white_wine": "wein", "wonton": "teigtaschen",
        "yogurt": "joghurt", "zucchini": "zucchini",
    ]

    /// Labels that only point in a direction – offered, never put on the plate.
    static let vagueIDs: [String: String] = [
        "baked_goods": "broetchen", "bread": "vollkornbrot", "white_bread": "toast", "berry": "erdbeeren", "cake": "kuchen",
        "candy": "gummibaerchen", "candy_other": "gummibaerchen", "chocolate_chip": "keks", "cheese": "gouda", "citrus_fruit": "orange",
        "dessert": "kuchen", "fish": "lachs", "seafood": "garnelen", "shellfish_prepared": "garnelen", "frozen_dessert": "eis",
        "bean": "bohnen", "meat": "steak", "beef": "steak", "poultry": "haehnchen", "nut": "mandeln", "peanut": "erdnussbutter",
        "pastry": "croissant", "pie": "kuchen", "quesadilla": "burrito", "tortilla": "burrito", "nachos": "chips", "caprese": "mozzarella",
        "soda": "cola", "tempura": "garnelen", "teriyaki": "wokgemuese", "tapas": "oliven", "coleslaw": "salat",
        "vegetable": "wokgemuese", "wine": "wein", "biryani": "reis", "casserole": "suppe", "meatball": "rinderhack",
    ]
}
