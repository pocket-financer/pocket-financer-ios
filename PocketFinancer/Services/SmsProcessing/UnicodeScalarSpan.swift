import Foundation

/// Frozen extractor offsets are Unicode-scalar offsets, never UTF-16 offsets.
nonisolated struct UnicodeScalarSpan: Codable, Equatable, Hashable, Sendable {
    let startScalar: Int
    let endScalar: Int
    let text: String

    enum CodingKeys: String, CodingKey {
        case startScalar = "start_scalar"
        case endScalar = "end_scalar"
        case text
    }

    init(source: String, startScalar: Int, endScalar: Int, text: String) throws {
        try self.init(
            source: source,
            startScalar: startScalar,
            endScalar: endScalar,
            text: text,
            strictCoordinates: true
        )
    }

    init(
        source: String,
        startScalar: Int,
        endScalar: Int,
        text: String,
        strictCoordinates: Bool
    ) throws {
        let scalars = source.unicodeScalars
        if strictCoordinates {
            guard startScalar >= 0, endScalar > startScalar else {
                throw SmsExtractorValidationError.evidenceOutOfBounds
            }
            guard
                let lower = scalars.index(
                    scalars.startIndex,
                    offsetBy: startScalar,
                    limitedBy: scalars.endIndex
                ),
                let upper = scalars.index(
                    scalars.startIndex,
                    offsetBy: endScalar,
                    limitedBy: scalars.endIndex
                ),
                lower < upper
            else {
                throw SmsExtractorValidationError.evidenceOutOfBounds
            }
            let expected = String(scalars[lower..<upper])
            guard expected == text else { throw SmsExtractorValidationError.evidenceMismatch }
            self.startScalar = startScalar
            self.endScalar = endScalar
            self.text = text
            return
        }

        let targetScalars = Array(text.unicodeScalars)
        guard !targetScalars.isEmpty else {
            throw SmsExtractorValidationError.evidenceMismatch
        }
        if startScalar >= 0,
            endScalar > startScalar,
            let lower = scalars.index(
                scalars.startIndex,
                offsetBy: startScalar,
                limitedBy: scalars.endIndex
            ),
            let upper = scalars.index(
                scalars.startIndex,
                offsetBy: endScalar,
                limitedBy: scalars.endIndex
            ),
            lower < upper,
            scalars[lower..<upper].elementsEqual(targetScalars)
        {
            self.startScalar = startScalar
            self.endScalar = endScalar
            self.text = text
            return
        }

        let sourceScalars = Array(scalars)
        if targetScalars.count <= sourceScalars.count {
            var occurrences: [Int] = []
            let lastPossibleStart = sourceScalars.count - targetScalars.count
            var index = 0
            while index <= lastPossibleStart {
                if sourceScalars[index..<(index + targetScalars.count)].elementsEqual(targetScalars) {
                    occurrences.append(index)
                }
                index += 1
            }
            if !occurrences.isEmpty {
                let chosenStart: Int
                if occurrences.count == 1 || startScalar < 0 {
                    chosenStart = occurrences[0]
                } else {
                    chosenStart =
                        occurrences.min { lhs, rhs in
                            let lhsDistance = abs(lhs - startScalar)
                            let rhsDistance = abs(rhs - startScalar)
                            if lhsDistance != rhsDistance {
                                return lhsDistance < rhsDistance
                            }
                            return lhs < rhs
                        } ?? occurrences[0]
                }
                self.startScalar = chosenStart
                self.endScalar = chosenStart + targetScalars.count
                self.text = text
                return
            }
        }

        let flexOccurrences = Self.findFlexibleOccurrences(in: source, matching: text)
        guard !flexOccurrences.isEmpty else {
            throw SmsExtractorValidationError.evidenceMismatch
        }
        let chosen: (start: Int, end: Int)
        if flexOccurrences.count == 1 || startScalar < 0 {
            chosen = flexOccurrences[0]
        } else {
            chosen =
                flexOccurrences.min { lhs, rhs in
                    let lhsDistance = abs(lhs.start - startScalar)
                    let rhsDistance = abs(rhs.start - startScalar)
                    if lhsDistance != rhsDistance {
                        return lhsDistance < rhsDistance
                    }
                    if lhs.start != rhs.start {
                        return lhs.start < rhs.start
                    }
                    return lhs.end < rhs.end
                } ?? flexOccurrences[0]
        }
        self.startScalar = chosen.start
        self.endScalar = chosen.end
        self.text = String(String.UnicodeScalarView(sourceScalars[chosen.start..<chosen.end]))
    }

    static func findFlexibleOccurrences(
        in source: String,
        matching text: String
    ) -> [(start: Int, end: Int)] {
        let collapsedTarget = collapseWhitespaceAndCasefoldWithMap(text).collapsed
        guard !collapsedTarget.isEmpty else { return [] }
        let (collapsedSource, spanMap) = collapseWhitespaceAndCasefoldWithMap(source)
        let targetLen = collapsedTarget.count
        let sourceLen = collapsedSource.count
        guard targetLen <= sourceLen else { return [] }
        let lastPossibleStart = sourceLen - targetLen
        var occurrences: [(start: Int, end: Int)] = []
        var found = 0
        while found <= lastPossibleStart {
            if collapsedSource[found..<(found + targetLen)].elementsEqual(collapsedTarget) {
                let matchEnd = found + targetLen
                let splitsScalar =
                    (found > 0 && spanMap[found] == spanMap[found - 1])
                    || (matchEnd < sourceLen && spanMap[matchEnd - 1] == spanMap[matchEnd])
                if !splitsScalar {
                    occurrences.append((start: spanMap[found].start, end: spanMap[matchEnd - 1].end))
                }
            }
            found += 1
        }
        return occurrences
    }

    private static func collapseWhitespaceAndCasefoldWithMap(
        _ source: String
    ) -> (collapsed: [Unicode.Scalar], spanMap: [(start: Int, end: Int)]) {
        var collapsed: [Unicode.Scalar] = []
        var spanMap: [(start: Int, end: Int)] = []
        var pendingWhitespaceStart: Int?
        for (index, scalar) in source.unicodeScalars.enumerated() {
            if scalar.properties.isWhitespace {
                if !collapsed.isEmpty && pendingWhitespaceStart == nil {
                    pendingWhitespaceStart = index
                }
                continue
            }
            if let wsStart = pendingWhitespaceStart {
                collapsed.append(Unicode.Scalar(32))
                spanMap.append((start: wsStart, end: index))
                pendingWhitespaceStart = nil
            }
            let folded = SmsExtractorNormalizer.frozenCaseFold(String(scalar))
            for foldedScalar in folded.unicodeScalars {
                collapsed.append(foldedScalar)
                spanMap.append((start: index, end: index + 1))
            }
        }
        return (collapsed, spanMap)
    }

    init?(source: String, nsRange: NSRange) {
        guard
            nsRange.location >= 0,
            nsRange.length > 0,
            nsRange.location <= source.utf16.count,
            nsRange.length <= source.utf16.count - nsRange.location
        else { return nil }
        let utf16 = source.utf16
        let utf16Start = utf16.index(utf16.startIndex, offsetBy: nsRange.location)
        let utf16End = utf16.index(utf16Start, offsetBy: nsRange.length)
        let scalars = source.unicodeScalars
        guard
            let scalarStart = utf16Start.samePosition(in: scalars),
            let scalarEnd = utf16End.samePosition(in: scalars),
            scalarStart < scalarEnd
        else { return nil }
        let startScalar = scalars.distance(from: scalars.startIndex, to: scalarStart)
        let endScalar = scalars.distance(from: scalars.startIndex, to: scalarEnd)
        let text = String(scalars[scalarStart..<scalarEnd])
        guard !text.isEmpty else { return nil }
        self.startScalar = startScalar
        self.endScalar = endScalar
        self.text = text
    }

    func stringRange(in source: String) throws -> Range<String.Index> {
        guard startScalar >= 0, endScalar > startScalar else {
            throw SmsExtractorValidationError.evidenceOutOfBounds
        }
        let scalars = source.unicodeScalars
        guard
            let lower = scalars.index(
                scalars.startIndex,
                offsetBy: startScalar,
                limitedBy: scalars.endIndex
            ),
            let upper = scalars.index(
                scalars.startIndex,
                offsetBy: endScalar,
                limitedBy: scalars.endIndex
            ),
            lower < upper
        else {
            throw SmsExtractorValidationError.evidenceOutOfBounds
        }
        return lower..<upper
    }

    func nsRange(in source: String) throws -> NSRange {
        let range = try stringRange(in: source)
        guard String(source.unicodeScalars[range]) == text else {
            throw SmsExtractorValidationError.evidenceMismatch
        }
        let utf16 = source.utf16
        guard
            let utf16Start = range.lowerBound.samePosition(in: utf16),
            let utf16End = range.upperBound.samePosition(in: utf16)
        else {
            throw SmsExtractorValidationError.evidenceOutOfBounds
        }
        let location = utf16.distance(from: utf16.startIndex, to: utf16Start)
        let length = utf16.distance(from: utf16Start, to: utf16End)
        return NSRange(location: location, length: length)
    }
}
