import Foundation

/// A meal, logged on its own: what went into it, and how the body felt going
/// in and coming out.
///
/// It hangs off `SessionReflection` rather than living in a store of its own,
/// so a meal files, sorts, renders and syncs exactly like every other entry.
/// Its presence on a reflection is also what marks that entry as a meal —
/// there is no separate flag to keep in step with it.
struct FoodLog: Codable, Equatable {
    /// Breakfast, lunch, dinner or a snack — one of them, or none said.
    var meal: String?
    var ingredients: [String]
    /// How they felt before eating, and after.
    var before: [String]
    var after: [String]

    init(meal: String? = nil, ingredients: [String] = [], before: [String] = [], after: [String] = []) {
        self.meal = meal
        self.ingredients = ingredients
        self.before = before
        self.after = after
    }

    /// Hand-written for the same reason as the reflection's: a key that isn't
    /// there yet should read as "nothing selected", not fail the decode and
    /// take the day's whole session log down with it.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        meal = try container.decodeIfPresent(String.self, forKey: .meal)
        ingredients = try container.decodeIfPresent([String].self, forKey: .ingredients) ?? []
        before = try container.decodeIfPresent([String].self, forKey: .before) ?? []
        after = try container.decodeIfPresent([String].self, forKey: .after) ?? []
    }

    var isEmpty: Bool {
        meal == nil && ingredients.isEmpty && before.isEmpty && after.isEmpty
    }

    /// Which meal it was. One at a time — a plate is not both breakfast and
    /// dinner — so the form clears the chosen one rather than offering a
    /// "none" chip to go back to.
    static let mealOptions = ["Breakfast", "Lunch", "Dinner", "Snack"]

    /// The foods the search field knows about, alphabetical so a saved meal
    /// reads in one predictable order. Not a limit: the form saves whatever
    /// was typed, known or not.
    static let ingredientOptions: [String] = [
        "Almonds", "Avocado", "Banana", "Berries", "Black Beans", "Bread",
        "Broccoli", "Carrots", "Cauliflower", "Cheese", "Chia Seeds",
        "Chickpeas", "Chocolate", "Coffee", "Edamame", "Eggs", "Flax Seeds",
        "Garlic", "Hemp Seeds", "Hummus", "Kale", "Lentils", "Mushrooms",
        "Oat Milk", "Oats", "Olive Oil", "Onion", "Pasta", "Peanut Butter",
        "Peppers", "Protein Powder", "Pumpkin Seeds", "Quinoa", "Rice",
        "Sesame Seeds", "Soy Milk", "Spinach", "Sunflower Seeds",
        "Sweet Potato", "Tahini", "Tea", "Tempeh", "Tofu", "Tomatoes",
        "Tortilla", "Walnuts", "Yogurt Breakfast",
    ]

    static let beforeOptions = [
        "Hungry", "Stomach Tightness", "Headache", "Low Appetite",
    ]

    static let afterOptions = [
        "Stomach Tightness", "Headache", "Tired", "Still Hungry",
    ]
}
