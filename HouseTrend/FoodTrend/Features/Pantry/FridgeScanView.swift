import SwiftUI
import UIKit

/// Drives the fridge-photo flow in a single sheet: capture → analyse → confirm.
/// Keeping it one sheet avoids presenting sheets on top of each other.
struct FridgeScanView: View {
    @Environment(\.dismiss) private var dismiss
    let sourceType: UIImagePickerController.SourceType
    /// Called with the foods the user chose to add.
    let onAdd: ([String]) -> Void

    @State private var phase: Phase = .capturing

    private enum Phase {
        case capturing
        case analyzing
        case results([String])
    }

    var body: some View {
        switch phase {
        case .capturing:
            CameraPicker(sourceType: sourceType) { image in
                phase = .analyzing
                Task {
                    let data = image.jpegData(compressionQuality: 0.8) ?? Data()
                    let foods = await FridgeVision().detectFoods(in: data)
                    phase = .results(foods)
                }
            } onCancel: {
                dismiss()
            }
            .ignoresSafeArea()

        case .analyzing:
            VStack(spacing: 16) {
                ProgressView()
                Text("Looking for food…")
                    .foregroundStyle(.secondary)
            }

        case .results(let foods):
            DetectedFoodsView(foods: foods) { chosen in
                onAdd(chosen)
                dismiss()
            } onCancel: {
                dismiss()
            }
        }
    }
}
