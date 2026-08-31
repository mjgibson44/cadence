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

    /// A named group of ingredients, alphabetical within the group. Long
    /// enough to need the split: one 39-chip block was a wall to read, and
    /// finding "Quinoa" in it meant scanning every row.
    struct IngredientCategory: Identifiable {
        let name: String
        let items: [String]

        var id: String { name }
    }

    /// The groups the form offers, in the order a plate is built rather than
    /// alphabetically — the names are signposts, and sorting them would put
    /// Drinks above Proteins.
    static let ingredientCategories: [IngredientCategory] = [
        IngredientCategory(name: "Proteins", items: [
            "Black Beans", "Chickpeas", "Edamame", "Eggs", "Lentils",
            "Protein Powder", "Tempeh", "Tofu",
        ]),
        IngredientCategory(name: "Nuts & Seeds", items: [
            "Almonds", "Chia Seeds", "Flax Seeds", "Hemp Seeds", "Peanut Butter",
            "Pumpkin Seeds", "Sesame Seeds", "Sunflower Seeds", "Tahini", "Walnuts",
        ]),
        IngredientCategory(name: "Vegetables", items: [
            "Avocado", "Broccoli", "Carrots", "Cauliflower", "Garlic", "Kale",
            "Mushrooms", "Onion", "Peppers", "Spinach", "Tomatoes",
        ]),
        IngredientCategory(name: "Grains & Starches", items: [
            "Bread", "Oats", "Pasta", "Quinoa", "Rice", "Sweet Potato", "Tortilla",
        ]),
        IngredientCategory(name: "Fruit", items: [
            "Banana", "Berries",
        ]),
        IngredientCategory(name: "Dairy & Alternatives", items: [
            "Cheese", "Oat Milk", "Soy Milk", "Yogurt Breakfast",
        ]),
        IngredientCategory(name: "Drinks", items: [
            "Coffee", "Tea",
        ]),
        IngredientCategory(name: "Extras", items: [
            "Chocolate", "Hummus", "Olive Oil",
        ]),
    ]

    /// Every ingredient, in category order. Selections are stored in this
    /// order, so a meal reads the same way every time it's shown — grouped
    /// the way it was picked rather than in tap order.
    static let ingredientOptions: [String] = ingredientCategories.flatMap(\.items)

    static let beforeOptions = [
        "Hungry", "Stomach Tightness", "Headache", "Low Appetite",
    ]

    static let afterOptions = [
        "Stomach Tightness", "Headache", "Tired", "Still Hungry",
    ]
}
