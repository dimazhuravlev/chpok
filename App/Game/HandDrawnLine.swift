import CoreGraphics

/// Draws the aim line the way a hand with a pen would: every stretch bows a
/// little to one side and trembles, and the ink is thicker here and thinner
/// there. Only the look is loose — the line still turns exactly where the
/// shot meets a wall, and ends exactly where the shot arrives.
///
/// Everything is a function of `seed`, `pose` and the distance along a
/// stretch, with nothing random per call: while the finger slides, the same
/// stroke bends along instead of jittering from frame to frame. Only going
/// through the poses makes it quiver, like a drawing traced anew for every
/// frame of a cartoon.
///
/// Lengths are scene units, a bubble being `GameConsts.bubbleSize` (32).
struct HandDrawnLine {
    /// Picks the stroke: how far each stretch bows and where it trembles.
    let seed: UInt64
    /// Which tracing of the stroke this is: each is off the others by a hair.
    var pose = 0

    /// Clear space from the center of the ready bubble to where the pen is
    /// put down: a bubble's radius and about as much again.
    private static let startGap: CGFloat = 28
    /// How far a stretch strays from straight at most, as a share of its
    /// length, and the limit for long ones — a quarter of a bubble, so the
    /// line still shows which gap the shot goes through.
    private static let bow: ClosedRange<CGFloat> = 0.022...0.034
    private static let maxBow: CGFloat = 8
    /// The tremble: a slow drift of the hand and a finer shake on top,
    /// each as how far it strays and over what length.
    private static let drift: (size: CGFloat, length: CGFloat) = (1.1, 64)
    private static let shake: (size: CGFloat, length: CGFloat) = (0.45, 19)
    /// The quiver: how far a pose strays from the stroke they all trace, and
    /// over what length.
    private static let quiver: (size: CGFloat, length: CGFloat) = (0.5, 24)
    /// Tremble and quiver die out over this length toward both ends of a stretch.
    private static let steadyLength: CGFloat = 26
    /// How much thicker than the pen itself the line gets.
    private static let extraInk: CGFloat = 0.8
    /// How far before and after a bounce the line starts and ends its turn
    /// (spec 93): a small round instead of a sharp corner. Set by length
    /// along the line, not by radius: a fixed radius at the sharp corner of
    /// a flat shot started the turn far short of the wall, and the zigzag
    /// looked narrower than the board.
    private static let cornerCut: CGFloat = 5.5
    /// Distance between the points of a stretch.
    private static let step: CGFloat = 8

    /// The pen strokes, as polylines, that draw a line through `corners`:
    /// the line, and the same line gone over again a hair to the side (where
    /// the two part, the ink is thicker).
    func strokes(through corners: [CGPoint]) -> [[CGPoint]] {
        var line: [CGPoint] = []
        var ink: [CGPoint] = []

        let last = corners.count - 2
        guard last >= 0 else { return [] }
        for i in 0...last {
            let from = corners[i], to = corners[i + 1]
            let length = hypot(to.x - from.x, to.y - from.y)
            guard length > 0.01 else { continue }
            let along = CGVector(dx: (to.x - from.x) / length, dy: (to.y - from.y) / length)
            // Left of the way the line goes: all stretches bow to the same
            // side, like the swing of one hand.
            let side = CGVector(dx: -along.dy, dy: along.dx)
            let amount = (noise(.bow, i, at: 0) + 1) / 2
            let bow = min(Self.maxBow, length * (Self.bow.lowerBound
                + amount * (Self.bow.upperBound - Self.bow.lowerBound)))

            func point(_ s: CGFloat, extra: CGFloat = 0) -> CGPoint {
                let off = extra + bow * sin(.pi * pow(s / length, 1.3)) + tremble(i, at: s, of: length)
                return CGPoint(x: from.x + along.dx * s + side.dx * off,
                               y: from.y + along.dy * s + side.dy * off)
            }

            let start = min(i == 0 ? Self.startGap : Self.cornerCut, length / 2)
            let end = i == last ? length : length - min(Self.cornerCut, length / 2)
            let count = max(1, Int(((end - start) / Self.step).rounded(.up)))
            for k in 0...count {
                let s = start + (end - start) * CGFloat(k) / CGFloat(count)
                let extra = Self.extraInk * (noise(.ink, i, at: s / 40) + 1) / 2
                let linePoint = point(s), inkPoint = point(s, extra: extra)
                if k == 0, i > 0 {
                    Self.turn(&line, around: from, to: linePoint)
                    Self.turn(&ink, around: from, to: inkPoint)
                }
                line.append(linePoint)
                ink.append(inkPoint)
            }
        }
        guard line.count > 1 else { return [] }
        return [line, ink]
    }

    /// Rounds a bounce: carries `line` on from its last point almost to
    /// `end`, along a curve pulled toward `corner`.
    private static func turn(_ line: inout [CGPoint], around corner: CGPoint, to end: CGPoint) {
        guard let start = line.last else { return }
        for t: CGFloat in [0.2, 0.4, 0.6, 0.8] {
            let a = (1 - t) * (1 - t), b = 2 * t * (1 - t), c = t * t
            line.append(CGPoint(x: a * start.x + b * corner.x + c * end.x,
                                y: a * start.y + b * corner.y + c * end.y))
        }
    }

    /// How far the hand strays off stretch `index`, `s` along it. None at
    /// its ends, which are where the shot really bounces and arrives.
    private func tremble(_ index: Int, at s: CGFloat, of length: CGFloat) -> CGFloat {
        let t = max(0, min(1, min(s, length - s) / Self.steadyLength))
        return t * t * (3 - 2 * t) * (Self.drift.size * noise(.drift, index, at: s / Self.drift.length)
            + Self.shake.size * noise(.shake, index, at: s / Self.shake.length)
            // Every pose has noise of its own; no line has 64 stretches.
            + Self.quiver.size * noise(.quiver, index + pose * 64, at: s / Self.quiver.length))
    }

    // MARK: - Noise

    private enum Channel: UInt64 {
        case bow, drift, shake, ink, quiver
    }

    /// Smooth noise in -1...1: a value of its own at every whole `x`, eased
    /// in between; unrelated for different channels and indices.
    private func noise(_ channel: Channel, _ index: Int, at x: CGFloat) -> CGFloat {
        let cell = x.rounded(.down)
        let t = x - cell
        let a = value(channel, index, Int(cell)), b = value(channel, index, Int(cell) + 1)
        return a + (b - a) * t * t * (3 - 2 * t)
    }

    /// Hashes (SplitMix64) the seed and the arguments into -1...1.
    private func value(_ channel: Channel, _ index: Int, _ cell: Int) -> CGFloat {
        var z = seed
        for part in [channel.rawValue, UInt64(truncatingIfNeeded: index), UInt64(truncatingIfNeeded: cell)] {
            z = (z ^ part) &+ 0x9E37_79B9_7F4A_7C15
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
        }
        return CGFloat(z >> 11) * 0x1p-52 - 1
    }
}
