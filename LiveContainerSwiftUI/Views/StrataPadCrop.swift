import SwiftUI
import UIKit

/// Choosing which part of a picture goes on a button or stick: drag the frame, pinch or slide to size it.
struct StrataPadCropView: View {
    let image: UIImage
    /// Width of the frame against its height.
    let ratio: CGFloat
    let outline: StrataPadLayout.Outline
    let done: (UIImage?) -> Void
    @State private var crop = StrataCrop()
    @State private var start: StrataCrop?

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                GeometryReader { geo in
                    let part = crop.rect(image: image.size, ratio: ratio)
                    let window = CGRect(x: part.minX * geo.size.width, y: part.minY * geo.size.height, width: part.width * geo.size.width, height: part.height * geo.size.height)
                    ZStack(alignment: .topLeading) {
                        Image(uiImage: image).resizable().frame(width: geo.size.width, height: geo.size.height)
                        Path { path in
                            path.addRect(CGRect(origin: .zero, size: geo.size))
                            path.addPath(StrataPadOutline(outline: outline).path(in: window))
                        }.fill(Color.black.opacity(0.65), style: FillStyle(eoFill: true))
                        StrataPadOutline(outline: outline).stroke(Color.white, lineWidth: 2.5).frame(width: window.width, height: window.height).offset(x: window.minX, y: window.minY)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if start == nil { start = crop }
                            guard var next = start else { return }
                            next.slide(by: value.translation, picture: geo.size, image: image.size, ratio: ratio)
                            crop = next
                        }
                        .onEnded { _ in start = nil })
                    .simultaneousGesture(MagnificationGesture()
                        .onChanged { factor in
                            if start == nil { start = crop }
                            guard var next = start else { return }
                            next.magnify(by: 1 / max(0.05, factor), image: image.size, ratio: ratio)
                            crop = next
                        }
                        .onEnded { _ in start = nil })
                }
                .aspectRatio(image.size.width / max(1, image.size.height), contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("Picture. Drag the frame to move it.")
                HStack {
                    Image(systemName: "minus.magnifyingglass")
                    Slider(value: Binding(get: { Double(crop.zoom) }, set: { crop.zoom = CGFloat($0) }), in: 1...Double(StrataCrop.closest))
                    Image(systemName: "plus.magnifyingglass")
                }.foregroundStyle(.secondary)
                Text("Drag to move · pinch or slide to size").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16)
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Fit the picture").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { done(nil) } }
                ToolbarItem(placement: .confirmationAction) { Button("Use") { done(cut()) } }
            }
        }
        .navigationViewStyle(.stack).preferredColorScheme(.dark).strataUnturned()
        .interactiveDismissDisabled()
    }
    /// The chosen part as a picture of its own.
    private func cut() -> UIImage? {
        // Drawn upright first, so that the frame means the same on photos taken sideways.
        let format = UIGraphicsImageRendererFormat.default(); format.scale = 1
        let full = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let small = min(1, 2048 / max(1, max(full.width, full.height)))
        let size = CGSize(width: max(1, full.width * small), height: max(1, full.height * small))
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let cg = upright.cgImage else { return nil }
        let place = StrataCrop.pixels(crop.rect(image: image.size, ratio: ratio), in: CGSize(width: cg.width, height: cg.height))
        return cg.cropping(to: place).map { UIImage(cgImage: $0) }
    }
}
