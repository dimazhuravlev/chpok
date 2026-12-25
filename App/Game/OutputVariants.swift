import SpriteKit
import SwiftUI

/// Diagnostics for the grey veil (temporary, build 11). On an iPhone 16 Pro
/// with iOS 27.2.1 the game's black shows grey on the panel, while
/// screenshots are right and it is right as long as the screen is being
/// recorded — so the frame is fine and the way it gets to the panel is not.
/// It can't be reproduced here, so this build carries several ways to put
/// the scene on screen, and a tester steps through them: a long press on the
/// lives dots goes to the next one.
///
/// Starts at `asIs` on every launch (or at `-outputVariant <index>`), so
/// nobody else sees a difference.
enum OutputVariant: Int, CaseIterable {
    /// Control: exactly what the app does otherwise.
    case asIs
    /// The layer says it is sRGB instead of saying nothing.
    case taggedSRGB
    /// The layer is not opaque, so it has to be blended with what is under it.
    case transparentLayer
    /// The scene is 1 pt short of the screen on every side.
    case inset
    /// A full-screen black layer added (plus-lighter) on top: changes no
    /// pixel, but needs the frame under it to be composited.
    case blendOnTop
    /// Core Animation draws the layer into a bitmap of its own first.
    case rasterized
    /// Control: no scene at all, only SwiftUI's black. Grey here too means
    /// the scene's layer is not to blame.
    case noScene

    var title: String {
        switch self {
        case .asIs: "as is"
        case .taggedSRGB: "sRGB tag"
        case .transparentLayer: "see-through layer"
        case .inset: "smaller than screen"
        case .blendOnTop: "blend on top"
        case .rasterized: "rasterized"
        case .noScene: "no game layer"
        }
    }
}

final class OutputVariants: ObservableObject {
    static let shared = OutputVariants()

    @Published private(set) var current: OutputVariant
    /// The label with the variant's number. Goes away by itself: it must not
    /// be on screen while the background is judged.
    @Published private(set) var showsLabel = false

    private static let labelDuration: TimeInterval = 2.5
    private var hideLabel: DispatchWorkItem?

    private init() {
        let arguments = CommandLine.arguments
        let index = arguments.firstIndex(of: "-outputVariant")
            .flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }
        current = index.flatMap(OutputVariant.init(rawValue:)) ?? .asIs
    }

    var label: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "build \(build) · \(current.rawValue + 1)/\(OutputVariant.allCases.count)\n\(current.title)"
    }

    func next(in view: SKView?) {
        current = OutputVariant(rawValue: current.rawValue + 1) ?? .asIs
        if let view { apply(to: view) }

        showsLabel = true
        hideLabel?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.showsLabel = false }
        hideLabel = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.labelDuration, execute: work)
        #if DEBUG
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak view] in
            if let view { self.dump(view, "switched") }
        }
        #endif
    }

    /// Sets every layer property a variant touches, so each one starts from
    /// the app's normal state. The rest is in `RootView`: `inset`,
    /// `blendOnTop`, `noScene`. `transparentLayer` is in both: `SpriteView`
    /// reads its options only when it makes the view, and then undoes what
    /// `didMove` has set.
    func apply(to view: SKView) {
        view.allowsTransparency = current == .transparentLayer
        view.layer.isOpaque = current != .transparentLayer
        view.layer.rasterizationScale = view.contentScaleFactor
        view.layer.shouldRasterize = current == .rasterized
        guard let layer = view.layer as? CAMetalLayer else { return }
        let normal = Palette.usesDisplayP3 ? CGColorSpace(name: CGColorSpace.displayP3) : nil
        layer.colorspace = current == .taggedSRGB ? CGColorSpace(name: CGColorSpace.sRGB) : normal
    }

    #if DEBUG
    func dump(_ view: SKView, _ moment: String) {
        let layer = view.layer as? CAMetalLayer
        NSLog("%@", ["OUTPUT \(moment) variant=\(current) layer=\(type(of: view.layer)) metal=\(layer != nil)",
              "frame=\(view.convert(view.bounds, to: nil)) window=\(view.window?.bounds ?? .zero)",
              "opaque=\(view.layer.isOpaque) transparency=\(view.allowsTransparency) raster=\(view.layer.shouldRasterize)",
              "fbOnly=\(layer?.framebufferOnly.description ?? "-") format=\(layer?.pixelFormat.rawValue ?? 0)",
              "space=\(layer?.colorspace?.name as String? ?? "nil") sublayers=\(view.layer.sublayers?.count ?? 0)"].joined(separator: " "))
    }
    #endif
}
