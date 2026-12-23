import AppKit
import QuartzCore

/// Each occurrence owns its layer. Only words that actually leave the top
/// edge, cross a line break or change spelling need a new fade.
@MainActor
final class TranscriptStripView: NSView {
    enum Phase { case live, holding, result }

    nonisolated static let rowHeight: CGFloat = 18
    nonisolated static let stripHeight = 3 * rowHeight
    var onRowCountChange: ((Int) -> Void)?
    var previewScale: CGFloat = 1 {
        didSet {
            if oldValue != previewScale { updateResolution() }
        }
    }

    // Keep word layout in the original coordinate space, while giving
    // enlarged text enough backing pixels to stay sharp.
    private var resolution: CGFloat { (window?.backingScaleFactor ?? 2) * max(1, previewScale) }

    private func updateResolution() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for glyph in glyphs.values { glyph.layer.contentsScale = resolution }
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateResolution()
    }

    private struct Word {
        let text: String
        let key: String
        let widths: [CGFloat]
    }

    private struct Glyph {
        let row: Int
        let layer: CATextLayer
    }

    // A word often arrives before its neighbour has finished moving.
    // Overlap short slides so each update eases in from the current velocity.
    private static let slideDuration: CFTimeInterval = 0.46
    private static let slideCurve = CAMediaTimingFunction(controlPoints: 0.32, 0, 0.58, 1)

    private let fonts: [NSFont] = [12.6, 12, 11.4].map { .systemFont(ofSize: $0, weight: .medium) }
    private let opacities: [Float] = [1, 0.84, 0.68]
    private let edges = (0..<3).map { _ in CAGradientLayer() }
    private lazy var spaces = measure(" ")
    private var words: [Word] = []
    private var endingWidth: CGFloat = 0
    private var glyphs: [Int: Glyph] = [:]
    private var departing: [CALayer] = []
    private var rowCount = 0
    private var lastSize: CGSize = .zero
    private var phase = Phase.live
    private var motionEnabled = true

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        let mask = CALayer()
        mask.sublayers = edges
        for edge in edges {
            edge.startPoint = CGPoint(x: 0, y: 0.5)
            edge.endPoint = CGPoint(x: 1, y: 0.5)
            edge.colors = Array(repeating: NSColor.black.cgColor, count: 4)
        }
        layer?.mask = mask
        sizeEdges()
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        sizeEdges()
        guard !words.isEmpty else { return }
        let first = glyphs.isEmpty
        render(words, matches: words.indices.map { first ? nil : $0 }, animated: first && motionEnabled && phase == .live)
    }

    private func sizeEdges() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        layer?.mask?.frame = bounds
        let inset = min(0.5, 16 / max(1, bounds.width))
        for (row, edge) in edges.enumerated() {
            edge.frame = CGRect(x: 0, y: bounds.height - Self.rowHeight * CGFloat(row + 1),
                                width: bounds.width, height: Self.rowHeight)
            edge.locations = [0, NSNumber(value: inset), NSNumber(value: 1 - inset), 1]
        }
    }

    /// Feather only the edges that a word crosses. Resting text remains
    /// fully opaque even at the margins, including on the stationary rows.
    private func soften(_ edge: CAGradientLayer, left: Bool, right: Bool) {
        let black = NSColor.black.cgColor
        let clear = NSColor.clear.cgColor
        let solid = [black, black, black, black]
        let moving = [left ? clear : black, black, black, right ? clear : black]
        let fade = CAKeyframeAnimation(keyPath: "colors")
        let current = edge.presentation()?.colors ?? solid
        fade.values = [current, moving, moving, solid]
        fade.keyTimes = [0, 0.09, 0.58, 1]
        fade.duration = Self.slideDuration
        edge.add(fade, forKey: "colors")
    }

    func display(_ incoming: [String], phase: Phase = .live, animated: Bool) {
        self.phase = phase
        if !animated && motionEnabled {
            for glyph in glyphs.values { glyph.layer.removeAllAnimations() }
            for edge in edges { edge.removeAllAnimations() }
            removeDepartures()
        }
        motionEnabled = animated
        // Freeze what was actually visible at release. The selected result
        // updates it only once, after recognition and any cleanup complete.
        if phase == .holding && !words.isEmpty && !incoming.isEmpty { return }
        guard !words.elementsEqual(incoming, by: { $0.text == $1 }) else { return }

        let keys = incoming.map(TranscriptTail.key)
        let matches = TranscriptTail.matches(from: words.map(\.key), to: keys)
        let next = incoming.indices.map { index -> Word in
            if let old = matches[index], words[old].text == incoming[index] { return words[old] }
            return Word(text: incoming[index], key: keys[index], widths: measure(incoming[index]))
        }
        // A tentative last word often alternates between several spellings.
        // Keep its slot through small revisions, reclaiming the space on the
        // next word. A short correction can leave at most one em of slack.
        let width = next.last?.widths.first ?? 0
        let revising = phase == .live && next.count == words.count &&
            matches.dropLast().enumerated().allSatisfy { $0.offset == $0.element }
        endingWidth = revising ? max(width, min(endingWidth, width + fonts[0].pointSize)) : width
        setAccessibilityValue(incoming.joined(separator: " "))
        render(next, matches: matches, animated: animated && (phase == .live || !glyphs.isEmpty))
        words = next
    }

    private func measure(_ word: String) -> [CGFloat] {
        fonts.map { font in
            ceil((word as NSString).size(withAttributes: [.font: font]).width * 2) / 2
        }
    }

    // CATextLayer can draw an empty line when a very long token (such
    // as a URL) is too wide even with head truncation. Fit whole characters
    // explicitly, keeping the part still being dictated.
    private func label(for word: Word, age: Int, width: CGFloat) -> String {
        guard word.widths[age] > width else { return word.text }
        let attributes: [NSAttributedString.Key: Any] = [.font: fonts[age]]
        var low = 0
        var high = word.text.count
        while low < high {
            let mid = (low + high + 1) / 2
            let tail = "…" + word.text.suffix(mid)
            if (tail as NSString).size(withAttributes: attributes).width <= width {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return "…" + word.text.suffix(low)
    }

    private func removeDepartures(keepingFades: Bool = false) {
        departing.removeAll { item in
            if keepingFades && item.animation(forKey: "opacity") != nil { return false }
            item.removeFromSuperlayer()
            return true
        }
    }

    private func render(_ next: [Word], matches: [Int?], animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        removeDepartures(keepingFades: animated && !next.isEmpty)
        guard !next.isEmpty, bounds.width > 2 else {
            for old in glyphs.values { old.layer.removeFromSuperlayer() }
            glyphs.removeAll()
            if next.isEmpty { rowCount = 0 }
            return
        }

        let previousRows = matches.map { index in index.flatMap { glyphs[$0]?.row } }
        // A shorter revision mustn't pull already retired words back in
        // from the left. Real final wording remains authoritative.
        var oldest = 0
        if phase == .live, let first = glyphs.keys.min(), first > 0,
           let retired = matches.lastIndex(where: { ($0 ?? first) < first }),
           retired + 1 < next.count, previousRows.contains(where: { $0 != nil }) {
            oldest = retired + 1
        }
        var widths = fonts.indices.map { age in next.map { $0.widths[age] } }
        widths[0][next.count - 1] = endingWidth
        let layout = TranscriptLayout(
            width: bounds.width - 2, widths: widths,
            spaces: spaces, previousRows: previousRows, oldest: oldest
        )
        if layout.rows > rowCount {
            rowCount = layout.rows
            onRowCountChange?(rowCount)
        }

        let scale = resolution
        // After the last matching occurrence, existing slots are corrections.
        // Only additional words get the longer, staggered entrance.
        let lastMatch = matches.lastIndex(where: { $0 != nil })
        let lastOld = lastMatch.flatMap { matches[$0] } ?? -1
        let replaced = glyphs.isEmpty ? 0 : words.count - 1 - lastOld
        let firstArrival = (lastMatch ?? -1) + 1 + replaced
        // Only a changed slot in the existing phrase is a revision.
        // Ignore context restored before the old first word, a complete
        // change of window, and the still forming word at the live edge.
        let firstKnown = matches.firstIndex(of: 0) ?? 0
        let revisionEnd = lastMatch == nil ? 0 : min(firstArrival, next.count - 1)
        // If a speculative ending is withdrawn, just fade it. Don't pull
        // the phrase right or expand its letters into the existing gaps.
        let retracted = phase == .live && next.count < words.count &&
            words.prefix(next.count).elementsEqual(next, by: { $0.text == $1.text }) &&
            layout.placements.allSatisfy { glyphs[$0.index]?.row == $0.row }
        var survivors: [Int: Glyph] = [:]
        var replacements: [Int: (x: CGFloat, delay: CFTimeInterval)] = [:]
        let now = CACurrentMediaTime()
        var neighbour = [CATextLayer?](repeating: nil, count: 3)
        var exitShift = [CGFloat](repeating: 0, count: 3)
        var exitsLeft = [Bool](repeating: false, count: 3)
        var entersRight = exitsLeft
        let live = animated && phase == .live
        for (offset, position) in layout.placements.enumerated() {
            let index = position.index
            if retracted {
                survivors[index] = glyphs.removeValue(forKey: index)
                continue
            }
            let row = position.row
            let age = layout.rows - row - 1
            let font = fonts[age]
            let opacity = opacities[age]
            let height = ceil(font.ascender - font.descender + font.leading) + 2
            let origin = CGPoint(
                x: (position.x * scale).rounded() / scale,
                y: bounds.height - Self.rowHeight * (CGFloat(row) + 0.5)
            )
            let prior = matches[index].flatMap { glyphs[$0] }
            let stays = prior?.row == row
            let item: CATextLayer
            if stays, let prior, let old = matches[index] {
                item = prior.layer
                glyphs[old] = nil
            } else {
                item = CATextLayer()
                item.foregroundColor = NSColor.white.cgColor
                item.anchorPoint = CGPoint(x: 0, y: 0.5)
                layer?.addSublayer(item)
            }

            // Only compensate for the change in target. Any unfinished
            // movement is already on the layer and keeps its original clock.
            let shift = item.position.x - origin.x
            let restyle = !stays || item.opacity != opacity || item.bounds.width != position.width + 2 ||
                matches[index].map { words[$0].text } != next[index].text
            let previousOpacity = animated && stays && restyle ? item.presentation()?.opacity ?? item.opacity : opacity
            if restyle {
                item.font = font
                item.fontSize = font.pointSize
                item.string = label(for: next[index], age: age, width: position.width)
            }
            item.contentsScale = scale
            item.bounds = CGRect(x: 0, y: 0, width: position.width + 2, height: height)
            item.transform = CATransform3DMakeScale(position.scale, 1, 1)
            item.position = origin
            item.opacity = opacity
            survivors[index] = Glyph(row: row, layer: item)
            guard animated else {
                item.removeAllAnimations()
                continue
            }
            if stays {
                if neighbour[row] == nil { exitShift[row] = max(0, shift) }
                slide(item, by: shift, at: now)
                neighbour[row] = item
                if previousOpacity != opacity {
                    fade(item, from: CGFloat(previousOpacity), to: CGFloat(opacity), duration: 0.32)
                }
            } else {
                // Start new words faint but readable immediately, even when
                // the recognizer changes its mind on every snapshot.
                let arrival = live && index >= firstArrival
                let wrapped = prior != nil
                let duration: Double = wrapped ? 0.25 : arrival ? 0.84 : 0.37
                let delay: CFTimeInterval
                if index < (lastMatch ?? 0),
                   needsRoom(for: item, after: neighbour[row], before: layout.placements[(offset + 1)...],
                             row: row, matches: matches) {
                    delay = Self.slideDuration * 0.85
                } else if arrival {
                    delay = min(0.18, 0.055 * Double(index - firstArrival))
                } else {
                    delay = wrapped ? 0 : 0.04
                }
                let start = arrival ? 0.22 : 0.0
                fade(item, from: start, to: CGFloat(opacity), duration: duration, delay: delay,
                     curve: arrival || wrapped ? .easeInEaseOut : .easeOut)
                if live, matches[index] == nil, index >= firstKnown, index < revisionEnd {
                    // Let the old spelling travel with the line until the
                    // replacement fits, then crossfade in the same slot.
                    if let anchor = matches[index + 1], let old = glyphs[anchor - 1],
                       old.row == row, !matches.contains(anchor - 1) {
                        replacements[anchor - 1] = (origin.x, delay)
                    }
                    pulseRevision(item, at: now + delay)
                } else if let pulse = prior?.layer.animation(forKey: "revision") {
                    // Carry an existing pulse across a line break without restarting it.
                    item.add(pulse, forKey: "revision")
                }
                if let previous = neighbour[row], follow(previous, with: item) {
                    entersRight[row] = true
                }
            }
        }

        // Wrap by dissolving at the two edges. Never fly a word diagonally
        // across its neighbours or fade out a whole line on overflow.
        let first = glyphs.keys.min() ?? 0
        for (index, old) in glyphs {
            let item = old.layer
            guard animated else {
                item.removeFromSuperlayer()
                continue
            }
            let visible = item.presentation() ?? item
            let alpha = CGFloat(visible.opacity)
            item.opacity = 0
            let replacement = replacements[index]
            let shift = replacement.map { item.position.x - $0.x } ?? exitShift[old.row]
            item.position.x -= shift
            slide(item, by: shift, at: now)
            if let replacement {
                fade(item, from: alpha, to: 0, duration: 0.18, delay: max(0, replacement.delay - 0.04))
            } else {
                let exits = item.position.x < 0
                if exits { exitsLeft[old.row] = true }
                let delay = exits && old.row == 0 ? min(0.09, Double(index - first) * 0.035) : 0
                fade(item, from: alpha, to: 0, duration: exits ? 0.23 : 0.09, delay: delay)
            }
            departing.append(item)
        }
        for row in edges.indices where exitsLeft[row] || entersRight[row] {
            soften(edges[row], left: exitsLeft[row], right: entersRight[row])
        }
        glyphs = survivors
    }

    /// Most corrections fit the old slot. A longer insertion between two
    /// words must wait for them to separate or it will cover the next word.
    private func needsRoom(
        for item: CALayer, after neighbour: CALayer?, before rest: ArraySlice<TranscriptLayout.Placement>,
        row: Int, matches: [Int?]
    ) -> Bool {
        for p in rest {
            guard p.row == row else { break }
            guard let index = matches[p.index], let next = glyphs[index], next.row == row else { continue }
            let shift = neighbour.map { ($0.presentation() ?? $0).position.x - $0.position.x } ?? 0
            let right = (next.layer.presentation() ?? next.layer).position.x
            return item.frame.maxX - 2 + shift > right
        }
        return false
    }

    private func pulseRevision(_ layer: CATextLayer, at time: CFTimeInterval) {
        let pulse = CAKeyframeAnimation(keyPath: "foregroundColor")
        let white = NSColor.white.cgColor
        pulse.values = [white, NSColor.zegRecordingOnDark.cgColor, white]
        pulse.keyTimes = [0, 0.36, 1]
        pulse.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 2)
        pulse.duration = 0.96
        pulse.beginTime = layer.convertTime(time, from: nil)
        layer.add(pulse, forKey: "revision")
    }

    private func slide(_ layer: CALayer, by shift: CGFloat, at time: CFTimeInterval) {
        guard abs(shift) > 0.01 else { return }
        let slide = CABasicAnimation(keyPath: "position.x")
        slide.isAdditive = true
        slide.fromValue = shift
        slide.toValue = 0
        slide.duration = Self.slideDuration
        slide.beginTime = layer.convertTime(time, from: nil)
        slide.timingFunction = Self.slideCurve
        layer.add(slide, forKey: "slide.\(time)")
    }

    /// The new word and its left neighbour share a baseline and a moving
    /// gap. Copy in-flight shifts at the same time so they never collide.
    private func follow(_ previous: CALayer, with layer: CALayer) -> Bool {
        var moving = false
        for key in previous.animationKeys() ?? [] {
            guard let slide = previous.animation(forKey: key) as? CABasicAnimation,
                  slide.keyPath == "position.x" else { continue }
            layer.add(slide, forKey: key)
            moving = true
        }
        return moving
    }

    private func fade(_ layer: CALayer, from: CGFloat, to: CGFloat,
                      duration: CFTimeInterval, delay: CFTimeInterval = 0,
                      curve: CAMediaTimingFunctionName = .easeInEaseOut) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: curve)
        if delay > 0 {
            animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            animation.fillMode = .backwards
        }
        layer.add(animation, forKey: "opacity")
    }
}
