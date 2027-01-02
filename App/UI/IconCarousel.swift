import SwiftUI

/// The sets' app icons in a row that goes round without end (specs 75, 79,
/// 83), each in its set's colors on the current background (spec 80,
/// `AppIconView`). The icon that rests in the middle, inside a ring that
/// stays put, is the set in play: picked as it gets there, so the board
/// behind the sheet repaints live as the icons go by. The ring is a
/// magnifying glass (spec 98): an icon is small all the way to the ring and
/// large inside it, so one halfway under the edge shows both sizes at once,
/// cut along the ring. A long press on the middle icon opens the color editor
/// (`onLongPressMiddle`, spec 96). Drag it, or tap an icon to bring it to the
/// middle. Opens on the selected set.
///
/// Not a scroll view: the row is one number, `position` — which icon is in
/// the middle, in icons, fractional between them — and only the icons
/// around it are drawn. Icon `k` (any whole number) shows set `k` modulo the
/// set count, so the row has no ends, and the row opens exactly on the
/// selected set (a long repeated scroll view did not: lazy layout landed it
/// a few icons off). A drag moves `position` with the finger; letting go
/// carries on by the drag's momentum and settles on a whole icon with a
/// spring.
struct IconCarousel: View {
    @ObservedObject private var store = PaletteStore.shared

    /// The icon as seen through the lens: it fills the ring but for `ringGap`.
    static let iconSize: CGFloat = 72
    /// The icon outside the lens, everywhere the same size.
    private static let plainIconSize: CGFloat = 56
    private static let magnification = iconSize / plainIconSize
    static let iconSpacing: CGFloat = 22
    private static let step = iconSize + iconSpacing
    /// How much the icons outside the lens are faded.
    private static let sideFade: Double = 0.4
    /// Icons drawn either side of the middle: enough to fill out to the
    /// sheet's sides and a little past them.
    private static let reach = 3
    /// The same for the lens: a neighbor is all that ever gets into it.
    private static let lensReach = 1
    /// The furthest a fling carries on past where the finger let go, icons.
    private static let maxFling: Double = 6
    /// Gap between the middle icon and the outer edge of the ring around it.
    private static let ringGap: CGFloat = 5
    private static let ringWidth: CGFloat = 2
    private static let settle = Animation.spring(response: 0.45, dampingFraction: 0.86)
    /// Finger travel within which a press is a tap.
    private static let tapSlop: CGFloat = 8
    /// How long a still press on the middle icon takes to count as a long
    /// press.
    private static let longPressDuration: TimeInterval = 0.5

    /// Every set's adaptation, built once: the icons recolor on every
    /// slider step.
    private static let adaptations = Dictionary(
        uniqueKeysWithValues: PaletteSet.all.map { ($0.id, BackgroundAdaptation(palette: $0.colors)) }
    )

    /// Which icon is in the middle, in icons.
    @State private var position: Double
    /// The icon whose set was last picked.
    @State private var picked: Int
    /// The drag in progress: where on screen it began, and `position` then.
    /// A drag is told from the last by where it began, so one the system
    /// cancelled — `onEnded` never hears of that — leaves nothing behind.
    /// (Not a `@GestureState`: that one reset itself over and over in the
    /// middle of a drag, each time restarting the count from where the row
    /// had got to, so the row ran several icons ahead of the finger.)
    @State private var dragStart: (location: CGPoint, position: Double)?
    /// The long press waiting to go off, while the finger stays still on the
    /// middle icon.
    @State private var longPressWork: DispatchWorkItem?
    /// The press in progress went off as a long press: its lift is no tap.
    @State private var didLongPress = false

    /// A long press on the icon in the middle — the set in play (spec 96).
    let onLongPressMiddle: () -> Void

    init(onLongPressMiddle: @escaping () -> Void = {}) {
        self.onLongPressMiddle = onLongPressMiddle
        // The set the colors came from, edited by hand or not (spec 97).
        let index = PaletteSet.all.firstIndex { $0.id == PaletteStore.shared.baseSetId } ?? 0
        _position = State(initialValue: Double(index))
        _picked = State(initialValue: index)
    }

    var body: some View {
        GeometryReader { geo in
            Strip(
                position: position,
                picked: picked,
                colors: { set in
                    Self.adaptations[set.id]?.colors(lightness: store.backgroundLightness) ?? set.colors
                },
                onTap: bring
            )
            .contentShape(Rectangle())
            .gesture(drag(width: geo.size.width))
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.iconSize + 2 * (Self.ringGap + Self.ringWidth))
        .overlay { ring.allowsHitTesting(false) }
    }

    /// The one gesture of the row, drags and taps alike (spec 89). It starts
    /// on the touch, so the row moves with the finger's first point of
    /// travel; a tap of its own on each icon held a drag back until the tap
    /// gave up, about ten points in, and the row then caught up with a jump.
    /// A press that hardly moves is a tap on the icon under it.
    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesture in
                if dragStart?.location != gesture.startLocation {
                    dragStart = (gesture.startLocation, position)
                    armLongPress(at: gesture.startLocation, width: width)
                }
                if !Self.isStill(gesture.translation) {
                    longPressWork?.cancel()
                    longPressWork = nil
                }
                guard !didLongPress, let start = dragStart?.position else { return }
                position = start - Double(gesture.translation.width / Self.step)
                pick(Int(position.rounded()))
            }
            .onEnded { gesture in
                dragStart = nil
                longPressWork?.cancel()
                longPressWork = nil
                if didLongPress {
                    didLongPress = false
                    settle(at: position.rounded())
                    return
                }
                if Self.isStill(gesture.translation) {
                    let across = Double((gesture.location.x - width / 2) / Self.step)
                    bring(Int((position + across).rounded()))
                    return
                }
                // The row is already where the finger left it; the drag's
                // momentum carries it on by the rest of the predicted travel.
                let momentum = Double(
                    (gesture.predictedEndTranslation.width - gesture.translation.width) / Self.step
                )
                settle(at: (position - min(Self.maxFling, max(-Self.maxFling, momentum))).rounded())
            }
    }

    private static func isStill(_ translation: CGSize) -> Bool {
        abs(translation.width) < tapSlop && abs(translation.height) < tapSlop
    }

    /// Starts the long-press clock for a press on the middle icon; a press
    /// anywhere else, or one that moves, never goes off.
    private func armLongPress(at location: CGPoint, width: CGFloat) {
        longPressWork?.cancel()
        didLongPress = false
        guard abs(location.x - width / 2) <= Self.iconSize / 2 else {
            longPressWork = nil
            return
        }
        let work = DispatchWorkItem {
            longPressWork = nil
            guard dragStart != nil else { return }
            didLongPress = true
            Haptics.shared.buttonTapped()
            onLongPressMiddle()
        }
        longPressWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longPressDuration, execute: work)
    }

    private func settle(at target: Double) {
        withAnimation(Self.settle) { position = target }
        pick(Int(target))
    }

    /// Brings icon `k` to the middle.
    private func bring(_ k: Int) {
        settle(at: Double(k))
    }

    /// Plays icon `k`'s set, with a tick, unless it already is.
    private func pick(_ k: Int) {
        guard k != picked else { return }
        picked = k
        let set = Self.set(at: k)
        guard set.id != store.selectedSetId else { return }
        Haptics.shared.selectionChanged()
        store.apply(set)
    }

    static func set(at k: Int) -> PaletteSet {
        let count = PaletteSet.all.count
        return PaletteSet.all[(k % count + count) % count]
    }

    /// Marks the middle, where the set in play rests: the lens's rim.
    private var ring: some View {
        let side = Self.iconSize + 2 * Self.ringGap
        return RoundedRectangle(cornerRadius: Self.ringCorner, style: .continuous)
            .strokeBorder(Color.primary, lineWidth: Self.ringWidth)
            .frame(width: side, height: side)
    }

    private static let ringCorner = iconSize * AppIconView.cornerRatio + ringGap

    /// The lens's glass, in the middle of whatever it is drawn in. Its edge
    /// runs under the middle of the ring's line, which hides the seam.
    private struct Glass: Shape {
        /// All but the glass instead, far enough out to cut nothing off the
        /// row (to be filled even-odd).
        var inverted = false

        func path(in rect: CGRect) -> Path {
            let inset = IconCarousel.ringWidth / 2
            let side = IconCarousel.iconSize + 2 * (IconCarousel.ringGap - inset)
            var path = Path(
                roundedRect: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side),
                cornerRadius: IconCarousel.ringCorner - inset, style: .continuous
            )
            if inverted {
                path.addRect(rect.insetBy(dx: -2 * IconCarousel.step, dy: -IconCarousel.step))
            }
            return path
        }
    }

    /// The icons around `position`, laid out from it. Animatable by
    /// `position`, so a settle redraws the whole row at every step of the
    /// spring — icons coming into view on the way included — rather than
    /// only moving the icons that were already drawn.
    private struct Strip: View, Animatable {
        var position: Double
        let picked: Int
        let colors: (PaletteSet) -> [UInt32]
        /// For VoiceOver; a tap on screen goes through the row's gesture.
        let onTap: (Int) -> Void

        var animatableData: Double {
            get { position }
            set { position = newValue }
        }

        var body: some View {
            ZStack {
                // The row as it is, but for what the lens covers.
                row(reach: IconCarousel.reach, step: IconCarousel.step) { k in
                    let set = IconCarousel.set(at: k)
                    AppIconView(set: set, size: IconCarousel.plainIconSize, colors: colors(set))
                        .opacity(1 - IconCarousel.sideFade)
                        // As large to a finger or VoiceOver as in the lens.
                        .frame(width: IconCarousel.iconSize, height: IconCarousel.iconSize)
                        .accessibilityElement()
                        .accessibilityIdentifier("paletteSet.\(set.id)")
                        .accessibilityLabel(Text(verbatim: set.name))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAddTraits(k == picked ? .isSelected : [])
                        .accessibilityAction { onTap(k) }
                }
                .mask { Glass(inverted: true).fill(style: FillStyle(eoFill: true)) }

                // The same row through the lens: everything, the way between
                // the icons too, is larger around the lens's middle.
                row(reach: IconCarousel.lensReach, step: IconCarousel.step * IconCarousel.magnification) { k in
                    let set = IconCarousel.set(at: k)
                    AppIconView(set: set, size: IconCarousel.iconSize, colors: colors(set))
                }
                .mask { Glass() }
                .accessibilityHidden(true)
            }
        }

        /// The icons up to `reach` either side of the middle one, `step`
        /// apart.
        private func row<Icon: View>(
            reach: Int, step: CGFloat, @ViewBuilder icon: @escaping (Int) -> Icon
        ) -> some View {
            let middle = Int(position.rounded())
            // Placed by `position`, not shifted by `offset`: an offset only
            // moves the drawing, leaving every icon's frame — what taps and
            // accessibility go by — piled up in the middle.
            return GeometryReader { geo in
                ForEach((middle - reach)...(middle + reach), id: \.self) { k in
                    icon(k)
                        .position(
                            x: geo.size.width / 2 + CGFloat(Double(k) - position) * step,
                            y: geo.size.height / 2
                        )
                }
            }
        }
    }
}
