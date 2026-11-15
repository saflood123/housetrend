import SwiftUI

struct AppIconConceptView: View {
    var body: some View {
        ZStack {
            // Full-bleed, opaque, square corners: the system applies its own
            // rounded-rect/squircle mask to app icons at render time.
            Rectangle()
                .fill(Color(red: 0.93, green: 0.97, blue: 0.93))

            ZStack {
                MonopolyHouseBaseShape()
                    .fill(Color(red: 0.13, green: 0.55, blue: 0.25))
                MonopolyHouseRoofShape()
                    .fill(Color(red: 0.09, green: 0.45, blue: 0.20))
                MonopolyHouseRidgeShape()
                    .stroke(Color(red: 0.06, green: 0.32, blue: 0.14), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            }
            .frame(width: 560, height: 560)
            .offset(x: -60, y: 70)

            MagnifyingGlassShape()
                .stroke(Color(red: 0.05, green: 0.25, blue: 0.10), style: StrokeStyle(lineWidth: 46, lineCap: .round))
                .frame(width: 420, height: 420)
                .offset(x: 190, y: -170)
        }
        .frame(width: 1024, height: 1024)
    }
}

// Roof-eave line: the y-coordinate (as a fraction of height) where the
// overhanging roof meets the narrower wall base below it.
private let eaveLine: CGFloat = 0.46

private struct MonopolyHouseBaseShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let wallInset = w * 0.16
        return Path(CGRect(x: wallInset, y: h * eaveLine, width: w - wallInset * 2, height: h * (1 - eaveLine)))
    }
}

private struct MonopolyHouseRoofShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        let roofInset = w * 0.03
        path.move(to: CGPoint(x: roofInset, y: h * eaveLine))
        path.addLine(to: CGPoint(x: w * 0.5, y: 0))
        path.addLine(to: CGPoint(x: w - roofInset, y: h * eaveLine))
        path.closeSubpath()
        return path
    }
}

private struct MonopolyHouseRidgeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: w * 0.5, y: 0))
        path.addLine(to: CGPoint(x: w * 0.5, y: h * eaveLine))
        return path
    }
}

private struct MagnifyingGlassShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let lensDiameter = rect.width * 0.68
        let lensRect = CGRect(x: 0, y: 0, width: lensDiameter, height: lensDiameter)
        path.addEllipse(in: lensRect)
        path.move(to: CGPoint(x: lensDiameter * 0.82, y: lensDiameter * 0.82))
        path.addLine(to: CGPoint(x: rect.width, y: rect.height))
        return path
    }
}

#Preview {
    AppIconConceptView()
}
