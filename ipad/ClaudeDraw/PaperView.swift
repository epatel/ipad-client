import PencilKit
import SwiftUI

/// The page on screen: Claude's text and pictures, with the ink on top.
struct PaperView: UIViewRepresentable {
    let page: Page
    let layout: PageLayout
    let onDraw: (PKDrawing, UUID) -> Void
    let onTap: (Int, UUID) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PaperCanvas {
        let canvas = PaperCanvas()
        canvas.delegate = context.coordinator
        context.coordinator.watchTaps(on: canvas)
        return canvas
    }

    func updateUIView(_ canvas: PaperCanvas, context: Context) {
        context.coordinator.view = self
        let isOtherPage = canvas.sheet.page != page.id
        canvas.sheet.show(page, layout: layout)
        guard isOtherPage else { return }
        canvas.drawing = page.drawing
        canvas.undoManager?.removeAllActions()
        canvas.fitWidth()
        canvas.contentOffset = CGPoint(x: 0, y: -canvas.adjustedContentInset.top)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate, UIGestureRecognizerDelegate {
        var view: PaperView?

        func canvasViewDrawingDidChange(_ canvas: PKCanvasView) {
            // Also called when a page is opened. That is not a change by the user.
            guard let view, let canvas = canvas as? PaperCanvas, canvas.sheet.page == view.page.id,
                  canvas.drawing != view.page.drawing
            else { return }
            view.onDraw(canvas.drawing, view.page.id)
        }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            (scrollView as? PaperCanvas)?.placeSheet()
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            (scrollView as? PaperCanvas)?.sheet.sharpen()
        }

        func watchTaps(on canvas: PaperCanvas) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.allowedTouchTypes = [UITouch.TouchType.direct.rawValue as NSNumber]
            tap.delegate = self
            canvas.addGestureRecognizer(tap)
            #if targetEnvironment(simulator)
            canvas.drawingGestureRecognizer.require(toFail: tap)  // there the finger also draws
            #endif
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            checkbox(at: touch.location(in: gesture.view), in: gesture.view) != nil
        }

        @objc private func tapped(_ gesture: UITapGestureRecognizer) {
            guard let view, let index = checkbox(at: gesture.location(in: gesture.view), in: gesture.view)
            else { return }
            view.onTap(index, view.page.id)
        }

        private func checkbox(at point: CGPoint, in canvas: UIView?) -> Int? {
            guard let canvas = canvas as? PaperCanvas else { return nil }
            let zoom = canvas.zoomScale
            return view?.layout.checkbox(at: CGPoint(x: point.x / zoom, y: point.y / zoom))
        }
    }
}

final class PaperCanvas: PKCanvasView {
    let sheet = SheetView()
    private let tools = PKToolPicker()
    private let undo = UndoManager()  // its own, so that it can be emptied for each page
    private var fittedWidth: CGFloat = 0

    init() {
        super.init(frame: .zero)
        #if targetEnvironment(simulator)
        drawingPolicy = .anyInput
        #else
        drawingPolicy = .pencilOnly  // fingers scroll, zoom and tick
        #endif
        isOpaque = false
        backgroundColor = .clear
        accessibilityIdentifier = "paper"
        contentInset.bottom = 120  // room to scroll the end of the page above the tools
        insertSubview(sheet, at: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var undoManager: UndoManager? { undo }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        tools.setVisible(true, forFirstResponder: self)
        tools.addObserver(self)
        becomeFirstResponder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != fittedWidth { fitWidth() }
    }

    func fitWidth() {
        guard bounds.width > 0 else { return }
        fittedWidth = bounds.width
        let fit = bounds.width / PageLayout.width
        minimumZoomScale = fit
        maximumZoomScale = fit * 4
        zoomScale = fit
        placeSheet()
        sheet.sharpen()
    }

    /// PencilKit zooms the ink. The sheet below it must follow.
    func placeSheet() {
        let size = CGSize(width: PageLayout.width * zoomScale, height: sheet.pageHeight * zoomScale)
        contentSize = size
        sheet.frame = CGRect(origin: .zero, size: size)
        sendSubviewToBack(sheet)
    }
}

/// Draws what is under the ink.
final class SheetView: UIView {
    private static let maxPixels: CGFloat = 6000  // in height, to limit the memory when zoomed in

    private(set) var page: UUID?
    private var tapped: Set<Int> = []
    private var layout: PageLayout?

    var pageHeight: CGFloat { layout?.height ?? PageLayout.minHeight }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ page: Page, layout: PageLayout) {
        guard self.page != page.id || tapped != page.tapped else { return }
        self.page = page.id
        self.layout = layout
        tapped = page.tapped
        setNeedsDisplay()
    }

    /// Draws again at the current zoom. During a zoom the old picture is stretched, which is faster.
    func sharpen() {
        guard bounds.height > 0 else { return }
        contentScaleFactor = min(traitCollection.displayScale, Self.maxPixels / bounds.height)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let layout, let context = UIGraphicsGetCurrentContext() else { return }
        let zoom = bounds.width / PageLayout.width
        context.scaleBy(x: zoom, y: zoom)
        layout.draw(tapped: tapped)
    }
}
