import AppKit
import QuartzCore

/// Core ML returns overlapping snapshots, including corrections to earlier
/// words. Measure the new tail, not the difference in total string width.
enum TranscriptTail {
    /// During a pause the eight-second input window loses words at its
    /// leading edge. A shorter copy of the same ending isn't a correction.
    /// Keep that context for display only, bounded by the caller's line cap.
    static func retainingContext(from previous: [String], for current: [String]) -> [String] {
        guard !previous.isEmpty, !current.isEmpty else { return current }
        let old = previous.map(key)
        let new = current.map(key)
        if new.starts(with: old) { return current }
        if new.count < old.count {
            let suffix = old.suffix(new.count)
            if suffix.elementsEqual(new) { return previous }
            // Some snapshots also revise the last word as the input ages.
            // Preserve the line while that word waits for confirmation.
            if new.count >= 3, suffix.dropLast().elementsEqual(new.dropLast()) {
                return Array(previous.dropLast()) + current.suffix(1)
            }
            // The input window can bisect its first word. Require at least
            // three matching following words before ignoring that fragment.
            if new.count >= 4, suffix.dropFirst().elementsEqual(new.dropFirst()) { return previous }
        }
        // Speech can resume before the previous ending leaves the window.
        // Only join an anchored overlap, never two unrelated sentences.
        for overlap in stride(from: min(old.count, new.count) - 1, through: 2, by: -1) {
            if old.suffix(overlap).elementsEqual(new.prefix(overlap)) {
                // Refresh the formerly final word, where ASR guessed a
                // sentence ending. Preserve punctuation inside the phrase.
                return Array(previous.dropLast()) + current.dropFirst(overlap - 1)
            }
        }
        return current
    }

    /// The recognizer can speculate several words beyond the audio, then
    /// replace them in the very next snapshot. Let through at most one word
    /// past the matching run and briefly hold back the unconfirmed ending.
    static func readyCount(from previous: [String], to current: [String]) -> Int {
        guard current.count > 1 else { return current.count }
        let match = alignment(from: previous, to: current)
        if match.confirmed == current.count { return current.count }
        if match.confirmed == 0 { return current.count - 1 }
        return min(current.count - 1, match.confirmed + 1)
    }

    /// The final recognition can cover much more audio than a preview.
    /// Only advance if every visible word still matches, in order.
    static func trailingAddition(after visible: ArraySlice<String>, in selected: [String]) -> Int? {
        guard !visible.isEmpty, selected.count >= visible.count else { return nil }
        let existing = visible.map(key)
        for added in 0...min(3, selected.count - visible.count) {
            let retained = selected.dropLast(added).suffix(visible.count)
            if retained.map(key) == existing { return added }
        }
        return nil
    }

    static func alignment(
        from previous: [String], to current: [String]
    ) -> (confirmed: Int, retained: Int) {
        let old = previous.map(key)
        let new = current.map(key)
        if new.starts(with: old) { return (old.count, old.count) }
        var bestMatch = 0
        var confirmed = 0
        var retained = 0
        // At the eight-second window boundary words drop off the left.
        // Match the longest common run even when its starting index moved.
        for i in old.indices {
            for j in new.indices where old[i] == new[j] {
                var length = 1
                while i + length < old.count, j + length < new.count,
                      old[i + length] == new[j + length] {
                    length += 1
                }
                if length > bestMatch || (length == bestMatch && j + length > confirmed) {
                    bestMatch = length
                    confirmed = j + length
                    retained = j + (old.count - i)
                }
            }
        }
        return (confirmed, retained)
    }

    private static func key(_ word: String) -> String {
        word.trimmingCharacters(in: .punctuationCharacters).lowercased()
    }
}

/// Fill one line at a time, keeping each completed row together. Once the
/// third line fills, the two most recent rows move up by one slot. All
/// three share a trailing edge, even as the earlier text gets smaller.
@MainActor
final class TranscriptStripView: NSView {
    enum Phase { case live, holding, result }

    nonisolated static let rowHeight: CGFloat = 18
    nonisolated static let stripHeight = 3 * rowHeight
    var onRowCountChange: ((Int) -> Void)?
    private var rowCount = 0
    private let fade = CAGradientLayer()
    private let font = NSFont.systemFont(ofSize: 12.6, weight: .medium)
    private let contextScale: CGFloat = 0.91
    private let earlierScale: CGFloat = 0.83
    private let slideTime: CFTimeInterval = 0.28
    private var current = CALayer()
    private var context = CALayer()
    private var earlier = CALayer()
    private var departing: CALayer?
    private var words: [String] = []
    private var snapshot: [String] = []
    private var phase = Phase.live
    private var motionEnabled = true
    private var revealTask: Task<Void, Never>?
    private var lastSize: CGSize = .zero
    private var lineCount: Int { current.sublayers?.count ?? 0 }
    private var visibleCount: Int { lineCount + (context.sublayers?.count ?? 0) + (earlier.sublayers?.count ?? 0) }
    private lazy var spacing = (" " as NSString).size(withAttributes: [.font: font]).width

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.addSublayer(earlier)
        layer?.addSublayer(context)
        layer?.addSublayer(current)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor]
        layer?.mask = fade
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        fade.locations = [0, NSNumber(value: min(1, 16 / max(1, bounds.width)))]
        render(words, animated: false, reflow: true)
        CATransaction.commit()
    }

    func display(_ incoming: [String], phase: Phase = .live, animated: Bool) {
        guard snapshot != incoming || self.phase != phase || motionEnabled != animated else { return }
        self.phase = phase
        motionEnabled = animated
        revealTask?.cancel()
        revealTask = nil
        let previous = snapshot
        snapshot = incoming
        guard animated, !incoming.isEmpty else {
            if phase != .holding || words.isEmpty || incoming.isEmpty { render(incoming, animated: false) }
            return
        }
        switch phase {
        case .holding:
            // No speculative ending, reflow or new movement during cleanup.
            if words.isEmpty { render(incoming, animated: false) }
            return
        case .result:
            finish(with: incoming)
            return
        case .live:
            break
        }
        let count = TranscriptTail.readyCount(from: previous, to: incoming)
        if count < incoming.count {
            if words.count == incoming.count, words.dropLast() == incoming.dropLast() { return }
            revealTask = Task { [weak self] in
                // Allow one more preview tick to confirm a speculative
                // ending. A single word can appear immediately.
                do { try await Task.sleep(for: .milliseconds(340)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.render(self.snapshot, animated: true)
            }
            if count < words.count, words.starts(with: incoming.prefix(count)) { return }
        }
        render(Array(incoming.prefix(count)), animated: true)
    }

    private func finish(with selected: [String]) {
        guard selected != words else { return }
        if words.isEmpty {
            render(selected, animated: false)
        } else if let added = TranscriptTail.trailingAddition(after: words.suffix(visibleCount), in: selected) {
            render(selected, animated: false, added: added)
            for item in visibleLayers.suffix(added) {
                animate(item, "opacity", from: 0, to: 1, duration: 0.26)
            }
        } else {
            // Different final wording must not squeeze or scroll over the
            // old phrase. Replace changed glyphs between two short fades.
            let common = zip(words.reversed(), selected.reversed()).prefix { $0 == $1 }.count
            let changing = visibleLayers.dropLast(common)
            for item in changing {
                animate(item, "opacity", from: CGFloat(item.presentation()?.opacity ?? 1), to: 0, duration: 0.09)
                item.opacity = 0
            }
            revealTask = Task { [weak self] in
                do { try await Task.sleep(for: .milliseconds(90)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.render(selected, animated: false)
                for item in self.visibleLayers.dropLast(common) {
                    self.animate(item, "opacity", from: 0, to: 1, duration: 0.23)
                }
            }
        }
    }

    private var visibleLayers: [CALayer] {
        (earlier.sublayers ?? []) + (context.sublayers ?? []) + (current.sublayers ?? [])
    }

    private func render(_ incoming: [String], animated: Bool, added: Int? = nil, reflow: Bool = false) {
        guard words != incoming || reflow || !animated else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let previous = words
        words = incoming
        setAccessibilityValue(words.joined(separator: " "))
        if !animated {
            departing?.removeFromSuperlayer()
            departing = nil
            for item in [earlier, context, current] + visibleLayers { item.removeAllAnimations() }
        }
        guard !words.isEmpty, bounds.width > 0 else {
            if words.isEmpty { rowCount = 0 }
            current.sublayers = nil
            context.sublayers = nil
            earlier.sublayers = nil
            return
        }

        let scale = window?.backingScaleFactor ?? 2
        let widths = words.map { word in
            ceil((word as NSString).size(withAttributes: [.font: font]).width * scale) / scale
        }
        func fittingStart(endingAt end: Int, available: CGFloat) -> Int {
            var start = end
            var remaining = available
            while start > 0, start == end || widths[start - 1] <= remaining {
                start -= 1
                remaining -= widths[start] + spacing
            }
            return start
        }

        let alignment = TranscriptTail.alignment(from: previous, to: incoming)
        let retained = added.map { words.count - $0 } ?? alignment.retained
        let advance = max(0, words.count - retained)
        let room = max(1, bounds.width - 13)
        let earliest = fittingStart(endingAt: words.count, available: room)
        // A microphone or model can return several lines in one update.
        // When an entire row arrived at once, lay out the available
        // context, even if the previous snapshot filled only one line.
        let first = previous.isEmpty || reflow || lineCount == 0 || retained < earliest
            || (alignment.confirmed == 0 && added == nil)
        let oldStart = min(words.count - 1, max(0, retained - lineCount))
        // Keep the existing break even when an earlier snapshot is shorter.
        // On overflow leave the filled line intact and start a fresh one.
        let promote = !first && advance > 0 && oldStart < earliest && retained >= earliest
        let split = first ? earliest : promote ? retained : max(earliest, oldStart)
        let contextLimit = first ? split : promote ? lineCount : (context.sublayers?.count ?? 0)
        let contextStart = max(fittingStart(endingAt: split, available: room / contextScale), split - contextLimit)
        let earlierLimit = first ? contextStart : ((promote ? context : earlier).sublayers?.count ?? 0)
        let earlierStart = max(fittingStart(endingAt: contextStart, available: room / earlierScale),
                               contextStart - earlierLimit)
        let needed = earlierStart < contextStart ? 3 : contextStart < split ? 2 : 1
        if needed > rowCount {
            rowCount = needed
            onRowCountChange?(rowCount)
        }
        let previousX = current.presentation()?.position.x ?? bounds.width
        let lift = animated && promote
        if lift {
            departing?.removeFromSuperlayer()
            departing = earlier
            if earlier.sublayers?.isEmpty == false {
                let old = earlier.presentation() ?? earlier
                animate(earlier, "position.y", from: old.position.y, to: bounds.height + 2, duration: slideTime)
                animate(earlier, "opacity", from: CGFloat(old.opacity), to: 0, duration: slideTime * 0.58)
                earlier.opacity = 0
            }
            earlier = context
            context = current
            current = CALayer()
            layer?.addSublayer(current)
        }

        let newCount = min(3, first ? words.count : advance, words.count - split)
        draw(row: earlier, range: earlierStart..<contextStart, widths: widths, age: 2, lift: lift)
        draw(row: context, range: contextStart..<split, widths: widths, age: 1, lift: lift)
        draw(row: current, range: split..<words.count, widths: widths, age: 0, newCount: animated ? newCount : 0)
        guard animated else { return }
        guard newCount > 0 else { return }
        let distance = widths.suffix(newCount).reduce(0, +) + spacing * CGFloat(newCount)
        let offset = first || promote ? min(11, distance) : min(bounds.width, distance + max(0, previousX - bounds.width))
        animate(current, "position.x", from: bounds.width + offset, to: bounds.width,
                duration: slideTime + 0.07 * Double(newCount - 1))
    }

    private func draw(row: CALayer, range: Range<Int>, widths: [CGFloat], age: Int,
                      lift: Bool = false, newCount: Int = 0) {
        let scale: CGFloat = age == 0 ? 1 : age == 1 ? contextScale : earlierScale
        let old = row.presentation() ?? row
        let oldY = old.position.y
        let oldScale = old.transform.m11
        let oldOpacity = CGFloat(old.opacity)
        let slot = rowCount - 1 - age
        row.anchorPoint = CGPoint(x: 1, y: 0.5)
        row.bounds = bounds
        row.position = CGPoint(x: bounds.width, y: bounds.height - Self.rowHeight * (CGFloat(slot) + 0.5))
        row.transform = CATransform3DMakeScale(scale, scale, 1)
        row.opacity = age == 0 ? 1 : age == 1 ? 0.83 : 0.63
        if lift, !range.isEmpty {
            row.removeAllAnimations()
            animate(row, "position.y", from: oldY, to: row.position.y, duration: slideTime)
            animate(row, "transform.scale", from: oldScale, to: scale, duration: slideTime)
            animate(row, "opacity", from: oldOpacity, to: CGFloat(row.opacity), duration: slideTime)
        }
        let prior = row.sublayers ?? []
        let height = ceil(font.ascender - font.descender + font.leading) + 2
        var x = bounds.width
        var items: [CALayer] = []
        for (offset, i) in range.reversed().enumerated() {
            x -= widths[i]
            let priorIndex = prior.count - 1 - (offset - newCount)
            let item: CATextLayer
            if offset >= newCount, prior.indices.contains(priorIndex),
               let old = prior[priorIndex] as? CATextLayer,
               (old.string as? NSAttributedString)?.string == words[i] {
                item = old
            } else {
                item = CATextLayer()
                item.contentsScale = window?.backingScaleFactor ?? 2
                item.string = NSAttributedString(string: words[i], attributes: [
                    .font: font, .foregroundColor: NSColor.white,
                ])
            }
            item.opacity = 1
            item.frame = CGRect(x: x, y: round((bounds.height - height) / 2), width: widths[i] + 1, height: height)
            x -= spacing
            items.append(item)
            if offset < newCount {
                animate(item, "opacity", from: 0, to: 1, duration: 0.39,
                        delay: 0.075 * Double(newCount - offset - 1))
            }
        }
        row.sublayers = items.reversed()
    }

    private func animate(_ layer: CALayer, _ key: String, from: CGFloat, to: CGFloat,
                         duration: CFTimeInterval, delay: CFTimeInterval = 0) {
        let animation = CABasicAnimation(keyPath: key)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = key == "opacity"
            ? CAMediaTimingFunction(name: .easeInEaseOut)
            : CAMediaTimingFunction(controlPoints: 0.22, 0.1, 0.28, 1)
        if delay > 0 {
            animation.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            animation.fillMode = .backwards
        }
        layer.add(animation, forKey: key)
    }
}
