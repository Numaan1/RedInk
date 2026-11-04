import SwiftUI
import PencilKit

/// The ink surface: working, mechanisms, graphs, tables. Trimmed from the Paper 1
/// scratchpad's canvas wrapper to what an answer page actually needs — no floating
/// window chrome — and wired to file-per-drawing persistence.
struct AnswerCanvasView: View {
    /// Read once when this part's canvas is built; from then on the UIView holds the
    /// ink and reports every pen lift back out.
    let partID: UUID
    let initialDrawing: PKDrawing
    var onInkChanged: (PKDrawing) -> Void
    /// On the full page the ink runs to the edge of the phone, so the card's rounded
    /// border would be drawing a frame inside a frame.
    var edgeToEdge: Bool = false

    @AppStorage("redink.pencilOnly") private var pencilOnly: Bool = true
    @State private var canvasView = PKCanvasView()
    @State private var tool: CanvasTool = .pen
    @State private var ink: InkChoice = .graphite
    @State private var width: Double = 3.0
    @State private var canUndo = false
    @Environment(\.colorScheme) private var colorScheme

    enum CanvasTool: String, CaseIterable, Identifiable {
        case pen, marker, eraser
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .pen: return "pencil.tip"
            case .marker: return "highlighter"
            case .eraser: return "eraser.fill"
            }
        }

        var spokenName: String { rawValue.capitalized }
    }

    enum InkChoice: String, CaseIterable, Identifiable {
        case graphite, blue, red
        var id: String { rawValue }

        var spokenName: String {
            switch self {
            case .graphite: return "Graphite ink"
            case .blue: return "Blue ink"
            case .red: return "Red ink"
            }
        }

        /// PencilKit bakes the colour into every stroke, so this cannot hand over a
        /// dynamic colour and hope: the appearance is resolved out loud, and the
        /// tool is rebuilt when it changes. Light-mode navy on a dark page is
        /// invisible, which is worse than no pen at all.
        func uiColor(for scheme: ColorScheme) -> UIColor {
            switch self {
            case .graphite: return InkUI.resolved(InkUI.graphite, for: scheme)
            case .blue: return InkUI.resolved(InkUI.inkBlue, for: scheme)
            case .red: return InkUI.resolved(InkUI.notAwarded, for: scheme)
            }
        }

        var swatch: Color {
            switch self {
            case .graphite: return Ink.graphite
            case .blue: return Ink.inkBlue
            case .red: return Ink.notAwarded
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PKCanvasViewWrapper(canvasView: $canvasView,
                                pencilOnly: pencilOnly,
                                tool: activeTool,
                                toolKey: toolKey,
                                isDarkMode: colorScheme == .dark,
                                onDrawingChanged: handleDrawing,
                                onScrollChanged: { _ in })
                .background(DotGrid().opacity(colorScheme == .dark ? 0.25 : 0.5))
                .clipShape(RoundedRectangle(cornerRadius: edgeToEdge ? 0 : 4, style: .continuous))
                .overlay {
                    if !edgeToEdge {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Ink.hairline, lineWidth: 0.5)
                    }
                }

            toolbar
        }
        .onAppear {
            canvasView.drawing = initialDrawing
        }
        .onChange(of: partID) { _, _ in
            canvasView.drawing = initialDrawing
        }
    }

    private var activeTool: PKTool {
        switch tool {
        case .pen:
            return PKInkingTool(.pen, color: ink.uiColor(for: colorScheme), width: width)
        case .marker:
            return PKInkingTool(.marker, color: ink.uiColor(for: colorScheme).withAlphaComponent(0.5), width: width * 3.5)
        case .eraser:
            return PKEraserTool(.vector)
        }
    }

    /// PKTool has no equality, so the wrapper is told when the choice changed
    /// rather than being handed a fresh tool on every redraw.
    private var toolKey: String {
        "\(colorScheme == .dark ? "dark" : "light").\(tool.rawValue).\(ink.rawValue).\(tool == .marker ? width * 3.5 : width)"
    }

    private func handleDrawing(_ newDrawing: PKDrawing) {
        onInkChanged(newDrawing)
        canUndo = canvasView.undoManager?.canUndo ?? false
    }

    /// The bar is built from three groups with a flexible slider, because eleven
    /// items at `Spacing.m` want ~405pt and the phone gives ~362: it has to be able to
    /// shrink instead of truncating the pen choice away. Tap areas are wider than the
    /// glyphs they hold — a Pencil app should not need an aiming exercise.
    private var toolbar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 2) {
                ForEach(CanvasTool.allCases) { choice in
                    Button {
                        tool = choice
                    } label: {
                        Image(systemName: choice.symbol)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(tool == choice ? Ink.inkBlue : Ink.pencil)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(tool == choice ? Ink.inkBlue.opacity(0.10) : .clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.spokenName)
                }
            }
            .frame(width: 100, height: 32)

            HStack(spacing: 2) {
                ForEach(InkChoice.allCases) { choice in
                    Button {
                        ink = choice
                        if tool == .eraser { tool = .pen }
                    } label: {
                        Circle()
                            .fill(choice.swatch)
                            .frame(width: 15, height: 15)
                            .overlay(Circle().strokeBorder(Ink.graphite.opacity(ink == choice ? 0.8 : 0), lineWidth: 1.5))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.spokenName)
                }
            }
            .frame(width: 72, height: 32)

            Slider(value: $width, in: 1.5...7, step: 0.5)
                .frame(minWidth: 28, maxWidth: 70)
                .tint(Ink.pencil)
                .accessibilityLabel("Pen width")

            // The nib, drawn at the width it will actually put down. A slider with no
            // feedback is a guess; this is the one place the bar can show its own
            // result.
            Circle()
                .fill(ink.swatch)
                .frame(width: CGFloat(width) + 1, height: CGFloat(width) + 1)
                .frame(width: 12, height: 12)
                .accessibilityHidden(true)

            Spacer(minLength: 4)

            Button {
                canvasView.undoManager?.undo()
                handleDrawing(canvasView.drawing)
            } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(canUndo ? Ink.graphite : Ink.hairline)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canUndo)
            .accessibilityLabel("Undo the last stroke")

            Menu {
                Toggle("Apple Pencil only", isOn: $pencilOnly)
                Button("Clear the page", role: .destructive) {
                    canvasView.drawing = PKDrawing()
                    handleDrawing(PKDrawing())
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Ink.pencil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .menuIndicator(.hidden)
            .accessibilityLabel("More canvas options")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Spacing.s)
        .padding(.top, 4)
        .frame(height: 36)
    }
}

/// Ruled-paper dots behind the canvas, so a blank page still suggests where the
/// lines and the margins are.
private struct DotGrid: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 22
            let dot = CGSize(width: 1.4, height: 1.4)
            var y: CGFloat = step
            while y < size.height {
                var x: CGFloat = step
                while x < size.width {
                    context.fill(Path(ellipseIn: CGRect(origin: CGPoint(x: x - dot.width / 2, y: y - dot.height / 2), size: dot)),
                                 with: .color(Ink.hairline))
                    x += step
                }
                y += step
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - The UIView bridge

struct PKCanvasViewWrapper: UIViewRepresentable {
    @Binding var canvasView: PKCanvasView
    let pencilOnly: Bool
    let tool: PKTool
    let toolKey: String
    let isDarkMode: Bool
    let onDrawingChanged: (PKDrawing) -> Void
    let onScrollChanged: (CGFloat) -> Void

    func makeUIView(context: Context) -> PKCanvasView {
        canvasView.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        canvasView.tool = tool
        context.coordinator.toolKey = toolKey
        canvasView.backgroundColor = .clear
        canvasView.isOpaque = false
        canvasView.overrideUserInterfaceStyle = isDarkMode ? .dark : .light
        canvasView.delegate = context.coordinator
        canvasView.isScrollEnabled = true
        canvasView.showsVerticalScrollIndicator = true
        canvasView.showsHorizontalScrollIndicator = false
        canvasView.alwaysBounceVertical = true
        canvasView.contentSize = CGSize(width: max(canvasView.bounds.width, 320), height: 3000)
        return canvasView
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        context.coordinator.parent = self
        uiView.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        if context.coordinator.toolKey != toolKey {
            context.coordinator.toolKey = toolKey
            uiView.tool = tool
        }
        uiView.overrideUserInterfaceStyle = isDarkMode ? .dark : .light

        let width = uiView.bounds.width > 0 ? uiView.bounds.width : 320
        let rawBottom = uiView.drawing.strokes.isEmpty ? 0 : uiView.drawing.bounds.maxY
        let bottom = (rawBottom.isFinite && rawBottom > 0) ? rawBottom : 0
        let wanted = min(max(3000, bottom + 1200), 16000)
        if uiView.contentSize.width != width || uiView.contentSize.height < wanted {
            uiView.contentSize = CGSize(width: width, height: max(uiView.contentSize.height, wanted))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        var parent: PKCanvasViewWrapper
        var toolKey: String = ""
        init(_ parent: PKCanvasViewWrapper) { self.parent = parent }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            parent.onDrawingChanged(canvasView.drawing)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            let offset = scrollView.contentOffset.y
            guard offset.isFinite else { return }
            parent.onScrollChanged(offset)

            let height = scrollView.contentSize.height
            if height.isFinite, height > 0, height < 16000,
               offset + scrollView.bounds.height > height - 400 {
                scrollView.contentSize.height = min(height + 1200, 16000)
            }
        }
    }
}
