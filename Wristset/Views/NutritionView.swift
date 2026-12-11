import Charts
import SwiftUI

private func kcal(_ value: Double) -> String { Int(value.rounded()).formatted() }
private func grams(_ value: Double) -> String { "\(Int(value.rounded())) g" }

/// The food diary for one day: totals against the goal, then each meal.
struct NutritionView: View {
    @EnvironmentObject var nutrition: NutritionStore
    @EnvironmentObject var goals: GoalStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var day = Calendar.current.startOfDay(for: .now)
    @State private var today = Calendar.current.startOfDay(for: .now)
    @State private var adding: Meal?
    @State private var editing: FoodEntry?

    private var total: Nutrients { nutrition.total(on: day) }

    var body: some View {
        NavigationStack {
            List {
                Section { summary }
                ForEach(Meal.allCases) { meal in
                    let items = nutrition.entries(on: day).filter { $0.meal == meal }.sorted { $0.date < $1.date }
                    Section {
                        ForEach(items) { entry in
                            Button { editing = entry } label: { row(entry) }
                                .tint(.primary)
                        }
                        .onDelete { offsets in offsets.map { items[$0].id }.forEach(nutrition.delete) }
                        Button { adding = meal } label: { Label("Add Food", systemImage: "plus.circle.fill") }
                    } header: {
                        HStack {
                            Label(meal.title, systemImage: meal.symbol)
                            Spacer()
                            if !items.isEmpty {
                                Text("\(kcal(items.reduce(0) { $0 + $1.total.calories })) kcal").monospacedDigit()
                            }
                        }
                    }
                }
            }
            .headerProminence(.increased)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { move(-1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous day")
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    StreakChip()
                    Button { move(1) } label: { Image(systemName: "chevron.right") }
                        .disabled(Calendar.current.isDateInToday(day))
                        .accessibilityLabel("Next day")
                    NavigationLink { TrendsView() } label: { Image(systemName: "chart.bar.xaxis") }
                        .accessibilityLabel("Trends")
                }
            }
            .onChange(of: scenePhase) { rollOver() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                .receive(on: DispatchQueue.main)) { _ in rollOver() }
            .sheet(item: $adding) { meal in AddFoodView(meal: meal, day: day) }
            .sheet(item: $editing) { entry in
                NavigationStack {
                    FoodAmountView(food: entry.food, servings: entry.servings, meal: entry.meal,
                                   button: "Save") { food, servings, meal in
                        var e = entry
                        e.servings = servings
                        e.meal = meal
                        if food != entry.food {
                            e.food = food
                            nutrition.save(food)
                        }
                        nutrition.update(e)
                        editing = nil
                    }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = nil } } }
                }
                .presentationDetents([.medium, .large])
            }
            .alert("Food log problem", isPresented: Binding(get: { nutrition.lastError != nil },
                                                            set: { if !$0 { nutrition.lastError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(nutrition.lastError ?? "") }
        }
    }

    private var title: String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Left on "Today" past midnight, the diary moves to the new day so food isn't logged to yesterday.
    private func rollOver() {
        let now = Calendar.current.startOfDay(for: .now)
        if day == today { day = now }
        today = now
    }

    private func move(_ days: Int) {
        day = Calendar.current.date(byAdding: .day, value: days, to: day) ?? day
    }

    private var summary: some View {
        let goal = Double(max(nutrition.calorieGoal, 1))
        let left = goal - total.calories
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                StatView(value: kcal(total.calories), label: "Eaten")
                StatView(value: kcal(abs(left)), label: left >= 0 ? "Remaining" : "Over goal")
            }
            ProgressView(value: min(total.calories / goal, 1))
                .tint(left >= 0 ? Theme.accent : .orange)
            HStack {
                StatView(value: goals.goal(.protein).map { "\(grams(total.protein)) / \(grams($0.target))" } ?? grams(total.protein),
                         label: "Protein")
                StatView(value: grams(total.carbs), label: "Carbs")
                StatView(value: grams(total.fat), label: "Fat")
            }
        }
        .padding(.vertical, 4)
    }

    private func row(_ entry: FoodEntry) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.food.name).font(.body).lineLimit(2)
                Text(detail(entry)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(kcal(entry.total.calories)).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func detail(_ entry: FoodEntry) -> String {
        let amount = "\(entry.servings.formatted()) × \(entry.food.servingLabel)"
        return entry.food.brand.isEmpty ? amount : "\(entry.food.brand) · \(amount)"
    }
}

/// Calories per day over the last week or month, against the goal.
struct TrendsView: View {
    @EnvironmentObject var nutrition: NutritionStore
    @State private var range = 7

    private var days: [(day: Date, calories: Double)] { NutritionMath.dailyCalories(nutrition.entries, days: range) }
    private var logged: [Double] { days.map(\.calories).filter { $0 > 0 } }

    var body: some View {
        List {
            Section {
                Picker("Range", selection: $range) {
                    Text("7 Days").tag(7)
                    Text("30 Days").tag(30)
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        StatView(value: logged.isEmpty ? "–" : kcal(logged.reduce(0, +) / Double(logged.count)),
                                 label: "Daily average")
                        StatView(value: "\(nutrition.calorieGoal.formatted())", label: "Goal")
                        StatView(value: "\(logged.count)/\(range)", label: "Days logged")
                    }
                    Chart {
                        ForEach(days, id: \.day) { item in
                            BarMark(x: .value("Day", item.day, unit: .day), y: .value("Calories", item.calories),
                                    width: .automatic)
                                .foregroundStyle(item.calories > Double(nutrition.calorieGoal) ? Color.orange : Theme.accent)
                                .cornerRadius(2)
                        }
                        RuleMark(y: .value("Goal", nutrition.calorieGoal))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(.secondary)
                    }
                    .chartYScale(domain: 0...max(days.map(\.calories).max() ?? 0, Double(nutrition.calorieGoal)) * 1.1)
                    .chartXAxis {
                        if range == 7 {
                            AxisMarks(values: .stride(by: .day)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.narrow), centered: true)
                            }
                        } else {
                            AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                            }
                        }
                    }
                    .frame(height: 200)
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Days with nothing logged aren't counted in the average.")
            }
        }
        .headerProminence(.increased)
        .navigationTitle("Trends")
    }
}

/// Search for a food, or pick one you have used before.
struct AddFoodView: View {
    @EnvironmentObject var nutrition: NutritionStore
    @Environment(\.dismiss) private var dismiss
    let meal: Meal
    let day: Date

    @State private var query = ""
    @State private var results: [Food] = []
    @State private var searched = ""
    @State private var searching = false
    @State private var problem: String?
    @State private var showMyFoods = false
    @State private var creating = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Source", selection: $showMyFoods) {
                        Text("Search").tag(false)
                        Text("My Foods").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if showMyFoods { myFoods } else { searchResults }
            }
            .navigationTitle("Add to \(meal.title)")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: showMyFoods ? "Filter my foods" : "Search foods")
            .onSubmit(of: .search) { if !showMyFoods { Task { await search() } } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { creating = true } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("Create custom food")
                }
            }
            .sheet(isPresented: $creating) {
                NavigationStack { CustomFoodView() }
                    .presentationDetents([.large])
            }
        }
    }

    @ViewBuilder private var searchResults: some View {
        if searching {
            Section { HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) } }
        } else if let problem {
            Section { Label(problem, systemImage: "wifi.exclamationmark").foregroundStyle(.secondary) }
        } else if searched.isEmpty {
            Section {
                Text("Search for a food, then tap it to log it. Results come from USDA FoodData Central, with Open Food Facts as a backup.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } else if results.isEmpty {
            Section { Text("No foods found for “\(searched)”.").foregroundStyle(.secondary) }
        } else {
            Section(results.first.map(FoodSearch.sourceName) ?? "Results") { foodRows(results) }
        }
    }

    @ViewBuilder private var myFoods: some View {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        let foods = nutrition.foods.filter {
            needle.isEmpty || $0.name.lowercased().contains(needle) || $0.brand.lowercased().contains(needle)
        }
        if foods.isEmpty {
            Section {
                Text(nutrition.foods.isEmpty
                     ? "Foods you log or create show up here so you can add them again quickly."
                     : "Nothing matches.").foregroundStyle(.secondary)
            }
        } else {
            Section { foodRows(foods, deletable: true) }
        }
    }

    private func foodRows(_ foods: [Food], deletable: Bool = false) -> some View {
        ForEach(foods) { food in
            NavigationLink {
                FoodAmountView(food: food, servings: 1, meal: meal, button: "Log Food") { food, servings, meal in
                    nutrition.log(food, servings: servings, meal: meal, on: day)
                    dismiss()
                }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(food.name).lineLimit(2)
                        Text([food.brand, food.servingLabel].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Text(kcal(food.perServing.calories)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
        .onDelete(perform: deletable ? { offsets in offsets.map { foods[$0].id }.forEach(nutrition.deleteFood) } : nil)
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return }
        searching = true
        problem = nil
        defer { searching = false }
        do {
            results = try await FoodSearch.search(q)
            searched = q
        } catch is CancellationError {
            return
        } catch let error as FoodSearch.Failure {
            problem = error.localizedDescription
        } catch {
            problem = "Couldn't reach the food database. Check your connection and try again."
        }
    }
}

/// How much was eaten, with the nutrition for that amount.
/// Changing the serving weight updates the food itself, so it's remembered next time.
struct FoodAmountView: View {
    let button: String
    /// Called with the food (with any new serving weight), the servings eaten and the meal.
    let onSubmit: (Food, Double, Meal) -> Void

    private enum Field { case servings, grams, servingWeight }

    /// The food as it came in. A new serving weight is always worked out from this one, so typing "4" and
    /// then "40" doesn't scale the nutrition twice.
    private let original: Food
    @State private var food: Food
    @State private var servingsText: String
    @State private var gramsText: String
    @State private var servingWeightText: String
    @State private var meal: Meal
    @FocusState private var focus: Field?

    init(food: Food, servings: Double, meal: Meal, button: String,
         onSubmit: @escaping (Food, Double, Meal) -> Void) {
        self.button = button
        self.onSubmit = onSubmit
        original = food
        _food = State(initialValue: food)
        _servingsText = State(initialValue: servings.formatted(.number.grouping(.never)))
        _gramsText = State(initialValue: food.gramsPerServing.map { Self.format($0 * servings) } ?? "")
        _servingWeightText = State(initialValue: food.gramsPerServing.map { Self.format($0) } ?? "")
        _meal = State(initialValue: meal)
    }

    private static func format(_ grams: Double) -> String {
        grams.formatted(.number.precision(.fractionLength(0...1)).grouping(.never))
    }

    private func parse(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }

    private var servings: Double? {
        let value = parse(servingsText)
        return value.flatMap { $0 > 0 && $0 <= 1000 ? $0 : nil }
    }

    var body: some View {
        Form {
            Section {
                Text(food.name).font(.headline)
                if !food.brand.isEmpty { Text(food.brand).foregroundStyle(.secondary) }
            }
            Section {
                LabeledContent("Servings") {
                    TextField("1", text: $servingsText)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .focused($focus, equals: .servings)
                        .onChange(of: servingsText) {
                            guard focus == .servings, let per = food.gramsPerServing, let s = parse(servingsText) else { return }
                            gramsText = Self.format(s * per)
                        }
                }
                if let per = food.gramsPerServing {
                    LabeledContent("Grams") {
                        HStack {
                            TextField("g", text: $gramsText)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .focused($focus, equals: .grams)
                                .onChange(of: gramsText) {
                                    guard focus == .grams, let g = parse(gramsText) else { return }
                                    servingsText = (g / per).formatted(.number.precision(.fractionLength(0...3)).grouping(.never))
                                }
                            Text("g").foregroundStyle(.secondary)
                        }
                    }
                }
                // A label like "1 bar (40 g)" says what a serving is; one that's only a weight repeats the field below.
                if !food.servingLabel.isPlainWeight {
                    LabeledContent("1 serving", value: food.servingLabel)
                }
                LabeledContent("Serving weight") {
                    HStack {
                        TextField("g", text: $servingWeightText)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .focused($focus, equals: .servingWeight)
                            .onChange(of: servingWeightText) {
                                guard focus == .servingWeight, let w = parse(servingWeightText), w > 0, w <= 5000 else { return }
                                food = original.withServingGrams(w)
                                if let s = servings { gramsText = Self.format(s * w) }
                            }
                        Text("g").foregroundStyle(.secondary)
                    }
                }
                Picker("Meal", selection: $meal) { ForEach(Meal.allCases) { Text($0.title).tag($0) } }
            }
            Section("Nutrition") {
                let n = food.perServing * (servings ?? 0)
                LabeledContent("Calories", value: "\(kcal(n.calories)) kcal")
                LabeledContent("Protein", value: grams(n.protein))
                LabeledContent("Carbs", value: grams(n.carbs))
                LabeledContent("Fat", value: grams(n.fat))
            }
            .monospacedDigit()
            Section {
                Button(button) { if let servings { onSubmit(food, servings, meal) } }
                    .disabled(servings == nil)
                    .frame(maxWidth: .infinity)
                    .fontWeight(.semibold)
            }
        }
        .navigationTitle("Amount")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A food the user types in by hand, for anything the database doesn't have.
struct CustomFoodView: View {
    @EnvironmentObject var nutrition: NutritionStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var brand = ""
    @State private var serving = "1 serving"
    @State private var servingGrams = ""
    @State private var calories = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""

    private func number(_ text: String) -> Double? {
        text.isEmpty ? 0 : Double(text.replacingOccurrences(of: ",", with: ".")).flatMap { $0 >= 0 ? $0 : nil }
    }

    private var valid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && number(calories) != nil && !calories.isEmpty
            && number(servingGrams) != nil
            && number(protein) != nil && number(carbs) != nil && number(fat) != nil
    }

    var body: some View {
        Form {
            Section("Food") {
                TextField("Name", text: $name)
                TextField("Brand (optional)", text: $brand)
                TextField("Serving size, e.g. 1 cup", text: $serving)
                field("Serving weight", unit: "g", text: $servingGrams)
            }
            Section("Nutrition per serving") {
                field("Calories", unit: "kcal", text: $calories)
                field("Protein", unit: "g", text: $protein)
                field("Carbs", unit: "g", text: $carbs)
                field("Fat", unit: "g", text: $fat)
            }
        }
        .navigationTitle("Custom Food")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    nutrition.save(Food(name: name.trimmingCharacters(in: .whitespaces),
                                        brand: brand.trimmingCharacters(in: .whitespaces),
                                        servingLabel: serving.trimmingCharacters(in: .whitespaces).isEmpty ? "1 serving" : serving,
                                        perServing: Nutrients(calories: number(calories) ?? 0, protein: number(protein) ?? 0,
                                                              carbs: number(carbs) ?? 0, fat: number(fat) ?? 0),
                                        source: "custom",
                                        servingGrams: number(servingGrams).flatMap { $0 > 0 ? $0 : nil }))
                    dismiss()
                }
                .disabled(!valid)
            }
        }
    }

    private func field(_ title: String, unit: String, text: Binding<String>) -> some View {
        LabeledContent(title) {
            HStack {
                TextField("0", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                Text(unit).foregroundStyle(.secondary)
            }
        }
    }
}
