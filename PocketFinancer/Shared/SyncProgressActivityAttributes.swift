import ActivityKit
import Foundation

nonisolated enum SyncProgressPhase: String, Codable, Hashable, Sendable {
    case syncing
    case paused
    case completed
}

nonisolated struct SyncProgressActivityAttributes: ActivityAttributes, Hashable, Sendable {
    nonisolated struct ContentState: Codable, Hashable, Sendable {
        let phase: SyncProgressPhase
        let processedCount: Int
        let totalCount: Int
        let importedCount: Int
        let needsReviewCount: Int
        let remainingCount: Int

        init(
            phase: SyncProgressPhase,
            processedCount: Int,
            totalCount: Int,
            importedCount: Int = 0,
            needsReviewCount: Int = 0,
            remainingCount: Int? = nil
        ) {
            let clampedProcessed = max(0, processedCount)
            let clampedTotal = max(0, totalCount)
            self.phase = phase
            self.processedCount = clampedProcessed
            self.totalCount = clampedTotal
            self.importedCount = max(0, importedCount)
            self.needsReviewCount = max(0, needsReviewCount)
            if let remainingCount {
                self.remainingCount = max(0, remainingCount)
            } else {
                self.remainingCount = max(0, clampedTotal - clampedProcessed)
            }
        }

        var effectiveTotalCount: Int { max(totalCount, processedCount + remainingCount) }

        var progressFraction: Double {
            if phase == .completed && remainingCount == 0 {
                return 1.0
            }
            let denominator = effectiveTotalCount
            guard denominator > 0 else {
                return phase == .completed ? 1.0 : 0.0
            }
            return min(max(Double(processedCount) / Double(denominator), 0.0), 1.0)
        }

        var progressPercent: Int { Int((progressFraction * 100.0).rounded()) }

        var progressCounterText: String { "\(processedCount)/\(effectiveTotalCount)" }

        var statusTitle: String {
            switch phase {
            case .syncing:
                "Syncing alerts"
            case .paused:
                "Sync paused"
            case .completed:
                "Sync complete"
            }
        }

        var statusSubtitle: String {
            switch phase {
            case .syncing:
                if remainingCount > 0 {
                    "\(remainingCount) \(remainingCount == 1 ? "alert" : "alerts") remaining"
                } else if effectiveTotalCount > 0 {
                    "Finishing \(processedCount) of \(effectiveTotalCount)"
                } else {
                    "Processing on-device"
                }
            case .paused:
                "Paused — open app to resume"
            case .completed:
                if importedCount > 0 && needsReviewCount > 0 {
                    "\(importedCount) saved · \(needsReviewCount) to review"
                } else if importedCount > 0 {
                    "\(importedCount) \(importedCount == 1 ? "transaction" : "transactions") saved"
                } else if needsReviewCount > 0 {
                    "\(needsReviewCount) \(needsReviewCount == 1 ? "alert" : "alerts") to review"
                } else if processedCount > 0 {
                    "\(processedCount) \(processedCount == 1 ? "alert" : "alerts") processed"
                } else {
                    "All caught up"
                }
            }
        }

        var compactTrailingText: String {
            switch phase {
            case .syncing:
                progressCounterText
            case .paused:
                "Paused"
            case .completed:
                "Done"
            }
        }

        var accessibilitySummary: String {
            "\(statusTitle), \(progressCounterText), \(statusSubtitle)"
        }
    }

    let startedAt: Date

    init(startedAt: Date = .now) {
        self.startedAt = startedAt
    }
}
