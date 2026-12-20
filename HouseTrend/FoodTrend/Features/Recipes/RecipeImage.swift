import SwiftUI
import UIKit

/// A uniformly-sized recipe image: shows a local photo if present, otherwise a
/// remote image (Wikimedia Commons / TheMealDB) loaded on demand, otherwise a
/// placeholder. Always fills the requested frame via scaledToFill + clip.
struct RecipeImage: View {
    let recipe: Recipe
    var height: CGFloat
    var width: CGFloat? = nil
    var cornerRadius: CGFloat = 0

    var body: some View {
        image
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    @ViewBuilder private var image: some View {
        if let data = recipe.imageData, let uiImage = UIImage(data: data) {
            Image(uiImage: uiImage).resizable().scaledToFill()
        } else if let string = recipe.imageURL, let url = URL(string: string) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().scaledToFill()
                } else if phase.error != nil {
                    placeholder
                } else {
                    placeholder.overlay(ProgressView())
                }
            }
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        ZStack {
            Color(.secondarySystemBackground)
            Image(systemName: "fork.knife").foregroundStyle(.secondary)
        }
    }
}
