import SwiftUI

/// Lets the user confirm which detected foods to add to the pantry. Everything
/// starts selected; tap to toggle.
struct DetectedFoodsView: View {
    let foods: [String]
    let onAdd: ([String]) -> Void
    let onCancel: () -> Void

    @State private var selected: Set<String>

    init(foods: [String], onAdd: @escaping ([String]) -> Void, onCancel: @escaping () -> Void) {
        self.foods = foods
        self.onAdd = onAdd
        self.onCancel = onCancel
        _selected = State(initialValue: Set(foods))
    }

    var body: some View {
        NavigationStack {
            Group {
                if foods.isEmpty {
                    ContentUnavailableView(
                        "No foods spotted",
                        systemImage: "eye.slash",
                        description: Text("Try again with better lighting, or add items by hand.")
                    )
                } else {
                    List(foods, id: \.self) { food in
                        Button {
                            if selected.contains(food) { selected.remove(food) }
                            else { selected.insert(food) }
                        } label: {
                            HStack {
                                Text(food).foregroundStyle(.primary)
                                Spacer()
                                if selected.contains(food) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                        .fontWeight(.semibold)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Detected items")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(selected.count)") { onAdd(Array(selected)) }
                        .disabled(selected.isEmpty)
                }
            }
        }
    }
}
