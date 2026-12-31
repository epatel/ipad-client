import PencilKit
import UIKit

/// Makes the picture of a page that Claude sees.
@MainActor
enum PagePicture {
    private static let longSide: CGFloat = 2000  // pixels; Claude scales larger pictures down
    private static let maxScale: CGFloat = 1.6
    private static let maxPNG = 3 << 20  // bytes; photos get larger than this as PNG
    private static let maxWhole = PageLayout.minHeight * 1.5  // a page up to this height is sent whole
    private static let context: CGFloat = 300  // shown above and below the marks on a tall page

    /// Light, also in dark mode, because that is easier to read for Claude. But with a picture on the page it
    /// is as the user sees it: PencilKit shows black ink in white when it is dark, and that matters on a picture.
    static func data(of page: Page, layout: PageLayout, isDark: Bool) -> Data {
        let style = UITraitCollection(userInterfaceStyle: isDark && layout.hasPicture ? .dark : .light)
        var data = Data()
        style.performAsCurrent { data = encode(draw(page, layout: layout, format: .init(for: style))) }
        return data
    }

    /// The top of the page, small, as the user sees it.
    static func thumbnail(of page: Page, layout: PageLayout, isDark: Bool) -> UIImage {
        let style = UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
        let area = CGRect(x: 0, y: 0, width: PageLayout.width, height: PageLayout.minHeight)
        var image = UIImage()
        style.performAsCurrent { image = draw(page, layout: layout, format: .init(for: style), area: area, scale: 0.4) }
        return image
    }

    private static func encode(_ image: UIImage) -> Data {
        if let png = image.pngData(), png.count <= maxPNG { return png }
        return image.jpegData(compressionQuality: 0.85) ?? Data()
    }

    private static func draw(_ page: Page, layout: PageLayout, format: UIGraphicsImageRendererFormat) -> UIImage {
        let area = area(of: page, layout: layout)
        let scale = min(maxScale, longSide / max(area.width, area.height))
        return draw(page, layout: layout, format: format, area: area, scale: scale)
    }

    private static func draw(
        _ page: Page, layout: PageLayout, format: UIGraphicsImageRendererFormat, area: CGRect, scale: CGFloat
    ) -> UIImage {
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let size = CGSize(width: floor(area.width * scale), height: floor(area.height * scale))
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            PageLayout.paper.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            renderer.cgContext.scaleBy(x: scale, y: scale)
            renderer.cgContext.translateBy(x: -area.minX, y: -area.minY)
            layout.draw(ticked: page.ticked, on: page.template)
            page.drawing.image(from: area, scale: scale).draw(in: area)
            page.visibleMarks.forEach { $0.draw() }
        }
    }

    /// The whole page, or the part around the marks when the page is so tall that text would get too small.
    static func area(of page: Page, layout: PageLayout) -> CGRect {
        let ink = page.drawing.strokes.isEmpty ? CGRect.null : page.drawing.bounds
        let height = max(layout.height, ink.isNull ? 0 : ink.maxY + 20)
        let whole = CGRect(x: 0, y: 0, width: PageLayout.width, height: height)
        guard height > maxWhole else { return whole }
        let marks = page.ticked.reduce(ink) { $0.union(layout.checkboxes[$1].row) }
        guard !marks.isNull else { return whole }
        let top = max(0, marks.minY - context)
        let bottom = min(height, max(marks.maxY + context, top + PageLayout.minHeight))
        return CGRect(x: 0, y: top, width: whole.width, height: bottom - top)
    }
}
