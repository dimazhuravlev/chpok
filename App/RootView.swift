import SwiftUI
import SpriteKit

struct RootView: View {
    @StateObject var vm = GameViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var paletteStore = PaletteStore.shared
    /// Grey-veil diagnostics (temporary, see `OutputVariant`).
    @ObservedObject private var output = OutputVariants.shared
    /// Debug entry point: launching with `-showGameOverDemo` shows
    /// `GameOverScreen` immediately with sample data — the "win with a new
    /// record" mockup of spec 36 (score 45062, time 05:21, previous best
    /// 08:32) — so the fullscreen game-over look can be eyeballed without
    /// playing a match to the end. Tapping "new game" clears it and falls
    /// through to the normal game, same as a real game over.
    @State private var showGameOverDemo = CommandLine.arguments.contains("-showGameOverDemo")

    private var isShowingGameOver: Bool { showGameOverDemo || vm.gameOver != nil }
    private var statusBarWantsDarkContent: Bool {
        isShowingGameOver
            ? GameOverScreen.usesBlackText(for: GameOverScreen.backgroundColors(paletteStore))
            : paletteStore.isLight
    }
    /// Sheet with ready-made palette sets (spec 56): the `settings` button
    /// (spec 71), or launch with `-showPaletteSets`.
    @State private var showPaletteSets = CommandLine.arguments.contains("-showPaletteSets")
    /// Between the board and the screen edges. The scene is drawn over it too
    /// (spec 72); only the board sits inside it.
    private static let boardSideMargin: CGFloat = 10
    /// Header text and dots: black on a light palette background, white on a
    /// dark one.
    private var foreground: Color { paletteStore.isLight ? .black : .white }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                HUDView(
                        livesLeft: vm.livesLeft,
                        maxLives: vm.maxLives,
                        foreground: foreground
                    )
                    // Hidden while the board goes out and comes in (spec 69).
                    .opacity(vm.headerOpacity)
                    .accessibilityHidden(vm.headerOpacity == 0)
                    .overlay {
                        Color.clear
                            .frame(width: 140, height: 48)
                            .contentShape(Rectangle())
                            .onLongPressGesture {
                                Haptics.shared.buttonTapped()
                                output.next(in: vm.scene?.view)
                            }
                            .accessibilityHidden(true)
                    }
                    // Over the scene, which is drawn on up under it.
                    .zIndex(1)
                GeometryReader { geo in
                    ZStack {
                        if let scene = vm.scene {
                            SpriteView(
                                scene: scene,
                                options: output.current == .transparentLayer
                                    ? [.ignoresSiblingOrder, .allowsTransparency] : [.ignoresSiblingOrder]
                            )
                                // Drawn on up to the top of the screen, under
                                // the header, so a new board pours in from
                                // there (spec 69); the board stays put.
                                .padding(.top, -vm.sceneTopExtension)
                                // And out over the side margins, so a bubble
                                // at a wall isn't cut off (spec 72).
                                .padding(.horizontal, -Self.boardSideMargin)
                                .padding(output.current == .inset ? 1 : 0)
                                .opacity(output.current == .noScene ? 0 : 1)
                        } else {
                            Color(uiColor: Palette.displayBackground)
                        }
                        Rectangle()
                            .fill(.clear)
                            .allowsHitTesting(false)
                            .accessibilityElement(children: .ignore)
                            .accessibilityIdentifier("gameScene")
                            .accessibilityValue(vm.status)
                    }
                    // Extra gap above the board so the first bubble row lands
                    // 42.5pt below the header (see GameViewModel.sceneTopInset).
                    // Reducing the *height* passed to `prepare` by the same
                    // amount keeps the rendered scene's bottom edge flush with
                    // this GeometryReader's own bottom, so the cannon/queue
                    // bubbles still land at their absolute Figma positions.
                    .padding(.top, GameViewModel.sceneTopInset(areaWidth: Double(geo.size.width)))
                    .onAppear {
                        Haptics.shared.prepareForButton()
                        vm.prepare(
                            containerSize: sceneContainerSize(for: geo.size),
                            topExtension: sceneTopExtension(geo), sideExtension: Self.boardSideMargin
                        )
                    }
                    .onChange(of: geo.size) {
                        vm.prepare(
                            containerSize: sceneContainerSize(for: $0),
                            topExtension: sceneTopExtension(geo), sideExtension: Self.boardSideMargin
                        )
                    }
                }
                .padding(.horizontal, Self.boardSideMargin)
            }
            .ignoresSafeArea(edges: .bottom)
            // `settings` and `restart` either side of the Dynamic Island,
            // where the status bar was (spec 71); they come and go with the
            // lives.
            // The inset is read in the safe area and the row moved up by it:
            // a reader that ignores the safe area sees no inset at all.
            .overlay(alignment: .top) {
                GeometryReader { screen in
                    let inset = screen.safeAreaInsets.top
                    IslandBarView(
                        onSettings: {
                            guard !isShowingGameOver, !vm.isChangingBoard else { return }
                            showPaletteSets = true
                        },
                        onRestart: vm.restart,
                        foreground: foreground
                    )
                    .frame(height: max(inset, IslandBarView.minHeight))
                    .offset(y: -inset)
                    .opacity(vm.headerOpacity)
                    .accessibilityHidden(vm.headerOpacity == 0)
                }
            }
            // Own opacity, driven by `GameViewModel.gameOpacity` (spec 31):
            // zero while the game-over screen is up, animated back to one
            // by `dismissGameOver()` only after that screen has fully faded
            // out, so the two screens never show through each other.
            .opacity(vm.gameOpacity)
            // No input while the board goes out and comes in (spec 69).
            .allowsHitTesting(!vm.isChangingBoard)

            if showGameOverDemo {
                GameOverScreen(
                    info: GameOverInfo(won: true, score: 45062, bonus: 0, elapsedMs: 321_000, previousBestMs: 512_000),
                    onNewGame: {
                        withAnimation(.easeInOut(duration: GameViewModel.gameOverFadeDuration)) {
                            showGameOverDemo = false
                        }
                        vm.fadeGameInAfterOverlay()
                    }
                )
                .transition(.opacity)
                // Hide the game behind the demo the same way a real game
                // over does, so dismissing it shows the real transition.
                .onAppear { vm.gameOpacity = 0 }
            } else if let info = vm.gameOver {
                GameOverScreen(info: info, onNewGame: vm.dismissGameOver)
                    .transition(.opacity)
            }

            if output.current == .blendOnTop {
                Color.black
                    .blendMode(.plusLighter)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if output.showsLabel {
                Text(verbatim: output.label)
                    .font(.appSemiBold(22))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(foreground)
                    .allowsHitTesting(false)
            }

            // The sets sheet leaves the board undimmed behind it, which
            // takes touches through to the board; this catches them, so a
            // tap anywhere outside the sheet closes it instead of firing,
            // restarting or anything else (spec 74).
            if showPaletteSets {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { showPaletteSets = false }
                    .accessibilityHidden(true)
            }
        }
        .background(Color(uiColor: Palette.displayBackground).ignoresSafeArea())
        // Its place is taken by `IslandBarView` (spec 71).
        .statusBarHidden(true)
        // Light color scheme = dark status-bar content. Game screen: dark
        // content on a light palette background, light on a dark one. The
        // game-over screen follows its text: black text wants dark content.
        .preferredColorScheme(statusBarWantsDarkContent ? .light : .dark)
        .onChange(of: scenePhase) { if $0 != .active { vm.persistIfPossible() } }
        // The icon follows the palette set (spec 66): at launch and on
        // return, unless a palette sheet is open — it syncs when that closes.
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active, !showPaletteSets { HomeScreenIcon.sync() }
        }
        // Live repaint (spec 32 step 3): whenever the palette changes, push
        // the new colors onto every bubble node that already exists instead
        // of waiting for them to be recreated.
        // The background changes together with the colors (spec 56) and the
        // scene repaints both.
        .onChange(of: paletteStore.colors) { _ in vm.scene?.repaintBubbles() }
        .onChange(of: paletteStore.background) { vm.scene?.repaintBubbles() }
        .sheet(isPresented: $showPaletteSets, onDismiss: HomeScreenIcon.sync) {
            PaletteSetsSheet()
        }
    }

    /// From the top of the screen down to the top of the scene's container:
    /// status bar, header and the gap above the board (spec 69).
    private func sceneTopExtension(_ geo: GeometryProxy) -> CGFloat {
        geo.frame(in: .global).minY + GameViewModel.sceneTopInset(areaWidth: Double(geo.size.width))
    }

    private func sceneContainerSize(for areaSize: CGSize) -> CGSize {
        let inset = GameViewModel.sceneTopInset(areaWidth: Double(areaSize.width))
        return CGSize(width: areaSize.width, height: max(areaSize.height - inset, 0))
    }
}

#Preview {
    RootView()
}
