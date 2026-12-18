//
//  GenerationProgressBarOverflowTests.swift
//  ModellingGeneratorsTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ModellingGenerators
import Testing

/// Verifies that progress bar rendering clamps out-of-range counts deterministically across
/// debug, release and unchecked optimisation levels.
@Suite("GenerationProgressBar boundary counts")
struct GenerationProgressBarOverflowTests {
    @inline(never)
    private func renderUpdate(completed: Int, total: Int?) -> String {
        GenerationProgressBar.render(GenerationProgressUpdate(message: "work", completed: completed, total: total))
    }

    @Test("Negative completed count clamps to zero without trapping")
    func negativeCompletedClampsToZero() {
        let update = GenerationProgressUpdate(message: "work", completed: -5, total: 10)
        #expect(update.fraction == 0)
        let rendered = renderUpdate(completed: -5, total: 10)
        #expect(rendered.hasPrefix("[\(String(repeating: " ", count: GenerationProgressBar.width))]"))
    }

    @Test("Completed exceeding total clamps to one without trapping")
    func completedExceedingTotalClampsToOne() {
        let update = GenerationProgressUpdate(message: "work", completed: 20, total: 10)
        #expect(update.fraction == 1)
        let rendered = renderUpdate(completed: 20, total: 10)
        #expect(rendered.hasPrefix("[\(String(repeating: "=", count: GenerationProgressBar.width))]"))
    }

    @Test("Non-positive total omits the bar")
    func nonPositiveTotalOmitsBar() {
        #expect(GenerationProgressUpdate(message: "work", completed: 0, total: 0).fraction == nil)
        #expect(GenerationProgressUpdate(message: "work", completed: 0, total: -1).fraction == nil)
        #expect(renderUpdate(completed: 3, total: 0) == "work (3 files)")
    }
}
