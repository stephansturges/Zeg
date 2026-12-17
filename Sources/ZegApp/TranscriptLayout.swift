import Foundation

/// A display-only tail. The recognizer works on a rolling window and may
/// start in the middle of a word or revise its last few guesses on each tick.
enum TranscriptTail {
    static func key(_ word: String) -> String {
        let key = word.trimmingCharacters(in: .punctuationCharacters).lowercased()
        return key.isEmpty ? word : key
    }

    static func retainingContext(from previous: [String], for current: [String]) -> [String] {
        guard !previous.isEmpty, !current.isEmpty else { return current }
        let old = previous.map(key)
        let new = current.map(key)
        if new.starts(with: old) { return current }
        if old.suffix(new.count).elementsEqual(new) { return previous }
        // The last sliver of an aging window may contain only a fragment
        // and a long final word, occasionally missing an ending.
        if new.count <= 3, old.count > new.count + 3,
           let a = old.last, let b = new.last, min(a.count, b.count) >= 5,
           a.hasPrefix(b) || b.hasPrefix(a), abs(a.count - b.count) <= 1 {
            return previous
        }

        // Anchor consecutive words, allowing a clipped or misheard start.
        // On repeated phrases prefer the run nearest the previous ending.
        var best = (start: 0, end: 0, length: 0)
        for i in old.indices {
            for j in 0...min(i, new.count - 1) where old[i] == new[j] {
                if i > 0, j > 0, old[i - 1] == new[j - 1] { continue }
                var count = 1
                while i + count < old.count, j + count < new.count, old[i + count] == new[j + count] {
                    count += 1
                }
                guard count >= (j == 0 ? 2 : 3), count >= best.length else { continue }
                if count > best.length || i + count > best.end {
                    best = (j, i + count, count)
                }
            }
        }
        let cursor = best.start + best.length
        let offset = best.end - cursor
        guard offset > 0 else { return current }

        // A shrinking window during a pause isn't evidence that the speaker
        // deleted words. Keep the aligned wording when no words were added.
        let remaining = old.count - best.end
        if new.count == cursor, remaining == 0 { return previous }
        guard remaining <= max(3, best.length) else { return current }
        // Keep punctuation inside the settled phrase, but refresh the join
        // where the recognizer may previously have guessed a sentence end.
        return Array(previous.prefix(best.end - 1)) + current.dropFirst(cursor - 1)
    }

    /// Map occurrences, including repeated words, rather than looking them up
    /// by spelling. The presentation bounds both sequences to 36 words.
    static func matches(from old: [String], to new: [String]) -> [Int?] {
        let diff = new.difference(from: old)
        var kept = old.indices.map(Optional.some)
        for change in diff {
            switch change {
            case .remove(let offset, _, _): kept.remove(at: offset)
            case .insert(let offset, _, _): kept.insert(nil, at: offset)
            }
        }
        return kept
    }
}

/// Break a continuous suffix into at most three rows. Keep established
/// breaks when possible. Under pressure discard only the oldest words.
struct TranscriptLayout {
    struct Placement {
        let index: Int
        let row: Int
        let x: CGFloat
        let width: CGFloat
        let scale: CGFloat
    }

    let rows: Int
    let placements: [Placement]

    init(width: CGFloat, widths: [[CGFloat]], spaces: [CGFloat], previousRows: [Int?], oldest: Int) {
        let n = previousRows.count
        guard n > 0, width > 0 else {
            rows = 0
            placements = []
            return
        }

        // Measure the tail first so the final word is always on screen.
        // Each earlier row is set a little smaller and holds more context.
        // A little typographic compression avoids moving an entire long
        // word between lines when the recognizer adds a letter or a comma.
        let minimumScale: CGFloat = 0.97
        let minimumGap: CGFloat = 0.8
        var first = n
        var count = 0
        while count < 3, first > oldest {
            var remaining = width
            let end = first
            while first > oldest, first == end || widths[count][first - 1] * minimumScale <= remaining {
                first -= 1
                remaining -= widths[count][first] * minimumScale + spaces[count] * minimumGap
            }
            count += 1
        }
        // A correction shortening the newest word by a few letters shouldn't
        // close a line just opened for it.
        if let prior = previousRows.compactMap({ $0 }).max(), prior >= count, n - first > prior {
            count = prior + 1
        }
        rows = count

        // Find the least disruptive legal line breaks. An unfinished final
        // row grows naturally from the right. Once full, all three rows share
        // the slack, with a cap on spacing even for unusually long words.
        var costs = [CGFloat](repeating: .infinity, count: n + 1)
        costs[first] = 0
        var breaks: [[Int]] = []
        for row in 0..<count {
            let age = count - row - 1
            let space = spaces[age]
            var next = [CGFloat](repeating: .infinity, count: n + 1)
            var starts = [Int](repeating: first, count: n + 1)
            for start in first..<n where costs[start].isFinite {
                var used: CGFloat = 0
                var movement: CGFloat = 0
                for i in start..<n {
                    used += min(width, widths[age][i])
                    let gaps = CGFloat(i - start)
                    guard used * minimumScale + space * minimumGap * gaps <= width + 0.001 else { break }
                    if let prior = previousRows[i], prior != row {
                        // Compare with squared unused space below. A normal
                        // wrap upward costs about 16pt of slack. Undoing it
                        // for a transient correction should need about 80pt.
                        movement += prior < row ? 6400 : 260
                    }
                    let slack = width - used - space * gaps
                    let ragged = max(0, slack - 3 * gaps)
                    let balance = row == count - 1 && first == 0 ? 0 : ragged * ragged + 0.15 * slack * slack
                    let cost = costs[start] + balance + movement
                    if cost < next[i + 1] {
                        next[i + 1] = cost
                        starts[i + 1] = start
                    }
                }
            }
            costs = next
            breaks.append(starts)
        }

        var end = n
        var result: [Placement] = []
        for row in (0..<count).reversed() {
            let start = breaks[row][end]
            let age = count - row - 1
            let gaps = CGFloat(end - start - 1)
            let total = widths[age][start..<end].reduce(CGFloat.zero) { $0 + min($1, width) }
            let scale = min(1, (width - spaces[age] * minimumGap * gaps) / max(1, total))
            let free = width - total * scale
            let growing = age == 0 && first == 0 && free > (spaces[age] + 3) * gaps
            let gap = min(spaces[age] + (growing ? 0 : 3), free / max(1, gaps))
            var x = width
            for index in (start..<end).reversed() {
                let w = min(width, widths[age][index])
                x -= w * scale
                result.append(Placement(index: index, row: row, x: x, width: w, scale: scale))
                x -= gap
            }
            end = start
        }
        placements = result.reversed()
    }
}
