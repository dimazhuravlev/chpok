import SwiftUI
import BubbleShooterCore

/// Full-screen game-over screen (spec 26, reworked to the owner's mockups in
/// spec 36): the background pulses through the bubble colors — all six but
/// pure white and pure black (`backgroundColors`, spec 95) — and the
/// content is the win/lose title at the top, the new-game button at the
/// bottom and the result lines at the center of the screen: the time
/// (`new best time` when this match set the personal best, plain `time`
/// otherwise), then the *previous* best muted underneath for comparison
/// (nothing when there was none). No score (spec 90): the game shows none
/// anywhere now. Both outcomes show the result lines; only the "new best
/// time" wording is reserved for a win.
struct GameOverScreen: View {
    let info: GameOverInfo
    let onNewGame: () -> Void

    @ObservedObject private var paletteStore = PaletteStore.shared
    @State private var colorIndex = 0
    @State private var timer: Timer?

    // Background color-cycling timing — tweak both together, one edit each.
    /// How long a color stays fully settled before crossfading to the next.
    private static let pureHoldDuration: TimeInterval = 0.3
    /// How long the crossfade to the next color takes (kept < `stepInterval`
    /// so every step spends part of its time on a pure palette color instead
    /// of always mid-blend).
    private static let transitionDuration: TimeInterval = 0.2
    /// Time between color steps; a full loop takes this once per color.
    private static let stepInterval = pureHoldDuration + transitionDuration
    /// Top padding for the title, from the top safe area — one grid step
    /// (32pt) below the HUD header's own 16pt so it clears the camera
    /// cutout instead of pressing against it.
    private static let titleTopPadding: CGFloat = 48

    // Result lines (spec 36 mockups). In the mockups the tops of the letters
    // are 34pt apart from the time line to the previous-best line, so the
    // previous best is tucked up against the time. Pretendard-SemiBold at
    // 32pt sets a 38.19pt line, so that is a *negative* stack spacing. (Tuned
    // to Pretendard; with SF Rounded the lines may sit slightly differently.)
    /// Gap between the time line and the previous-best line (negative: see above).
    private static let timeToBestSpacing: CGFloat = -4.2
    /// Opacity of the standing-record line.
    private static let previousBestOpacity: Double = 0.3

    /// The colors the background pulses through, as shown on the board: the
    /// set's six less any that is pure white or pure black, authored or as
    /// shown (spec 95) — a flash of either reads as a blank screen, not a
    /// bubble color. All six if that left none.
    static func backgroundColors(_ store: PaletteStore) -> [UInt32] {
        let neutral: Set<UInt32> = [0xFFFFFF, 0x000000]
        let authored = store.authoredColors
        let kept = store.colors.indices.filter {
            !neutral.contains(store.colors[$0]) && !($0 < authored.count && neutral.contains(authored[$0]))
        }
        return kept.isEmpty ? store.colors : kept.map { store.colors[$0] }
    }

    /// Black or white, one for the whole set: whichever has the larger
    /// minimum WCAG contrast over the colors given (black for `chpok`).
    static func textColor(for colors: [UInt32]) -> Color {
        func linear(_ byte: UInt32) -> Double {
            let c = Double(byte & 0xFF) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let luminances = colors.map { 0.2126 * linear($0 >> 16) + 0.7152 * linear($0 >> 8) + 0.0722 * linear($0) }
        let blackContrast = luminances.map { ($0 + 0.05) / 0.05 }.min() ?? 0
        let whiteContrast = luminances.map { 1.05 / ($0 + 0.05) }.min() ?? 0
        return blackContrast >= whiteContrast ? .black : .white
    }

    /// Whether the text is black, i.e. the status bar wants `.light`.
    static func usesBlackText(for colors: [UInt32]) -> Bool {
        textColor(for: colors) == .black
    }

    private var backgroundColors: [UInt32] { Self.backgroundColors(paletteStore) }
    private var textColor: Color { Self.textColor(for: backgroundColors) }

    var body: some View {
        ZStack {
            Color(uiColor: Palette.display(backgroundColors[colorIndex % backgroundColors.count]))
                .ignoresSafeArea()

            VStack {
                Text(info.title)
                    .font(.appSemiBold(32))
                    .foregroundStyle(textColor)
                    .accessibilityIdentifier("gameOverTitle")
                    .padding(.top, Self.titleTopPadding)

                Spacer()

                Button("new game") {
                    Haptics.shared.buttonTapped()
                    onNewGame()
                }
                .font(.appSemiBold(32))
                .foregroundStyle(textColor)
                .buttonStyle(.plain)
                .accessibilityIdentifier("okButton")
                .padding(.bottom, 32)
            }

            // Time and the standing record show on both outcomes (owner
            // request). `timeLabel` already guards the "new best
            // time" wording behind a win, so a loss can only ever read
            // "time".
            resultLines
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("gameOverOverlay")
        .onAppear {
            Haptics.shared.prepareForButton()
            startCycling()
        }
        .onDisappear(perform: stopCycling)
    }

    /// Time and previous best, centered on the screen itself — the
    /// mockups have the block at the exact vertical center of the display, so
    /// it ignores the safe areas instead of being centered between the title
    /// and the button (which would sit it ~22pt low: the top and bottom
    /// insets and paddings are not symmetric). Labels only, so it never
    /// intercepts taps meant for the button underneath.
    private var resultLines: some View {
        VStack(spacing: Self.timeToBestSpacing) {
            Text(verbatim: "\(info.timeLabel) \(info.timeText)")
                .accessibilityIdentifier("gameOverTime")
            // The best as it was before this match, for comparison; no record
            // yet means no line at all, not a placeholder.
            if let bestText = info.bestText {
                Text(verbatim: "best time \(bestText)")
                    .foregroundStyle(textColor.opacity(Self.previousBestOpacity))
                    .accessibilityIdentifier("gameOverBest")
            }
        }
        .font(.appSemiBold(32))
        .foregroundStyle(textColor)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func startCycling() {
        timer = Timer.scheduledTimer(withTimeInterval: Self.stepInterval, repeats: true) { _ in
            withAnimation(.easeInOut(duration: Self.transitionDuration)) {
                colorIndex = (colorIndex + 1) % max(1, backgroundColors.count)
            }
        }
    }

    private func stopCycling() {
        timer?.invalidate()
        timer = nil
    }
}
