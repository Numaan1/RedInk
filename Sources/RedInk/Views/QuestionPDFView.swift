import SwiftUI
import PDFKit
import RedInkCore
import RedInkDesk

struct QuestionPDFSource: Hashable {
    let fileName: String
    let crops: [QuestionCrop]

    init?(fileName: String?, crops: [QuestionCrop]) {
        guard let fileName, !fileName.isEmpty,
              URL(fileURLWithPath: fileName).lastPathComponent == fileName else { return nil }
        let usable = crops.filter(\.isUsable)
        guard !usable.isEmpty else { return nil }
        self.fileName = fileName
        self.crops = usable
    }

    var url: URL { DeskPaths.file(fileName, in: DeskPaths.assets) }
    var isAvailable: Bool { FileManager.default.fileExists(atPath: url.path) }
}

struct PrintedQuestionView<Fallback: View>: View {
    let source: QuestionPDFSource
    @ViewBuilder let fallback: () -> Fallback

    @State private var images: [UIImage] = []
    @State private var failed = false

    var body: some View {
        Group {
            if !images.isEmpty {
                QuestionImageStack(images: images)
            } else if failed || !source.isAvailable {
                fallback()
            } else {
                HStack(spacing: Spacing.s) {
                    ProgressView()
                    Text("Opening the printed question…")
                        .font(PaperType.body)
                        .foregroundStyle(Ink.pencil)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, Spacing.xl)
            }
        }
        .task(id: source) {
            images = []
            failed = false
            guard source.isAvailable else {
                failed = true
                return
            }
            let rendered = await Task.detached(priority: .userInitiated) {
                QuestionPDFRenderer.render(source)
            }.value
            guard !Task.isCancelled else { return }
            images = rendered
            failed = rendered.isEmpty
        }
    }
}

private struct QuestionImageStack: View {
    let images: [UIImage]

    var body: some View {
        VStack(spacing: Spacing.m) {
            ForEach(Array(images.enumerated()), id: \.offset) { _, image in
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .background(Color.white)
                    .accessibilityLabel("Printed question")
            }
        }
    }
}

struct FullScreenQuestionView: View {
    let source: QuestionPDFSource
    let title: String
    let fallbackText: String

    @Environment(\.dismiss) private var dismiss
    @State private var images: [UIImage] = []
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Group {
                if !images.isEmpty {
                    ZoomableQuestionScrollView(images: images)
                } else if failed {
                    ScrollView {
                        Text(fallbackText)
                            .font(PaperType.stem)
                            .lineSpacing(5)
                            .foregroundStyle(Ink.graphite)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(Spacing.page)
                    }
                } else {
                    ProgressView("Opening the question…")
                        .foregroundStyle(Ink.pencil)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Ink.paper)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back to writing") { dismiss() }
                }
            }
        }
        .task {
            let rendered = await Task.detached(priority: .userInitiated) {
                QuestionPDFRenderer.render(source)
            }.value
            guard !Task.isCancelled else { return }
            images = rendered
            failed = rendered.isEmpty
        }
    }
}

private struct ZoomableQuestionScrollView: UIViewRepresentable {
    let images: [UIImage]

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 4
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.backgroundColor = .clear

        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        ])
        context.coordinator.stack = stack
        update(stack, with: images)
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        guard let stack = context.coordinator.stack else { return }
        update(stack, with: images)
    }

    private func update(_ stack: UIStackView, with images: [UIImage]) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for image in images {
            let imageView = UIImageView(image: image)
            imageView.contentMode = .scaleAspectFit
            imageView.backgroundColor = .white
            imageView.isAccessibilityElement = true
            imageView.accessibilityLabel = "Printed question. Pinch to zoom."
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageView.heightAnchor.constraint(
                equalTo: imageView.widthAnchor,
                multiplier: image.size.height / image.size.width
            ).isActive = true
            stack.addArrangedSubview(imageView)
        }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var stack: UIStackView?
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { stack }
    }
}

private enum QuestionPDFRenderer {
    static func render(_ source: QuestionPDFSource) -> [UIImage] {
        guard let document = PDFDocument(url: source.url) else { return [] }
        return source.crops.compactMap { crop in
            guard let page = document.page(at: crop.pageNumber - 1) else { return nil }
            return render(crop, from: page)
        }
    }

    private static func render(_ crop: QuestionCrop, from page: PDFPage) -> UIImage? {
        let pageBounds = page.bounds(for: .mediaBox)
        let available = CGRect(x: 0, y: 0, width: pageBounds.width, height: pageBounds.height)
        let requested = CGRect(x: crop.x, y: crop.y, width: crop.width, height: crop.height)
        let rect = requested.intersection(available)
        guard !rect.isNull, !rect.isInfinite, rect.width > 1, rect.height > 1 else { return nil }

        let scale = 2.0
        let pixelSize = CGSize(width: rect.width * scale, height: rect.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: pixelSize, format: format).image { renderer in
            let context = renderer.cgContext
            context.setFillColor(UIColor.white.cgColor)
            context.fill(CGRect(origin: .zero, size: pixelSize))
            context.scaleBy(x: scale, y: scale)

            // QuestionCrop uses PDF extraction's top-left coordinates; PDFKit draws
            // from the bottom left, so the crop's lower PDF edge becomes the origin.
            context.translateBy(x: 0, y: rect.height)
            context.scaleBy(x: 1, y: -1)
            context.translateBy(
                x: -(pageBounds.minX + rect.minX),
                y: -(pageBounds.maxY - rect.minY - rect.height)
            )
            page.draw(with: .mediaBox, to: context)
        }
    }
}
