import XCTest
import CoreGraphics
@testable import BlurCheck

@MainActor
final class ExecutionSafetyTests: XCTestCase {
    func testCancelDiscardsNoncooperativeResultAndAllowsLaterRun() async throws {
        let work = AnalysisWork<Int>()
        let started = expectation(description: "worker started")
        let release = DispatchSemaphore(value: 0)
        let task = Task {
            try await work.run {
                started.fulfill()
                _ = release.wait(timeout: .now() + 5)
                return 42 // Intentionally ignores cancellation.
            }
        }
        await fulfillment(of: [started], timeout: 5)
        work.cancel()
        XCTAssertTrue(work.isActive) // Must drain before the next allocation.
        release.signal()
        do { _ = try await task.value; XCTFail("Stale result must be discarded") }
        catch is CancellationError { }
        XCTAssertFalse(work.isActive)
        let next = try await work.run { 7 }
        XCTAssertEqual(next, 7)
    }

    func testParentCancellationReachesDetachedWorker() async throws {
        let work = AnalysisWork<Int>()
        let started = expectation(description: "worker started")
        let release = DispatchSemaphore(value: 0)
        let task = Task {
            try await work.run {
                started.fulfill()
                _ = release.wait(timeout: .now() + 5)
                try Task.checkCancellation()
                return 1
            }
        }
        await fulfillment(of: [started], timeout: 5)
        task.cancel(); release.signal()
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError { }
        XCTAssertFalse(work.isActive)
    }

    func testConcurrentRunIsRejectedWhileOriginalDrains() async throws {
        let work = AnalysisWork<Int>()
        let started = expectation(description: "worker started")
        let release = DispatchSemaphore(value: 0)
        let task = Task {
            try await work.run {
                started.fulfill()
                _ = release.wait(timeout: .now() + 5)
                return 1
            }
        }
        await fulfillment(of: [started], timeout: 5)
        do { _ = try await work.run { 2 }; XCTFail("Expected busy") }
        catch AnalysisExecutionError.busy { }
        release.signal()
        _ = try await task.value
    }

    func testErrorDoesNotLeaveWorkerActive() async throws {
        let work = AnalysisWork<Int>()
        do { _ = try await work.run { throw DifferenceError.invalidRaster }; XCTFail("Expected error") }
        catch DifferenceError.invalidRaster { }
        XCTAssertFalse(work.isActive)
        let next = try await work.run { 9 }
        XCTAssertEqual(next, 9)
    }
}

final class ResourceSafetyTests: XCTestCase {
    func testBudgetChecksPixelsNotLongestEdgeAndRejectsOverflow() throws {
        let budget = AnalysisMemoryBudget(limitBytes: 1_000_000)
        XCTAssertNoThrow(try budget.validate(width: 8192, height: 1))
        XCTAssertThrowsError(try budget.validate(width: 8192, height: 8192))
        XCTAssertThrowsError(try budget.validate(width: Int.max, height: Int.max))
        XCTAssertThrowsError(try budget.validate(width: 0, height: 1))
    }

    func testLongThinImageKeepsFullDimensions() throws {
        let original = try EffectGroundTruth.image(width: 4097, height: 2) { _, _ in [80, 80, 80, 255] }
        let result = try DifferenceEngine.analyze(original: original, processed: original)
        XCTAssertEqual(result.combined.width, 4097)
        XCTAssertEqual(result.combined.height, 2)
        XCTAssertTrue(result.regions.isEmpty)
    }

    func testCancelledEnginesRejectWorkBeforeAllocating() async throws {
        let image = try EffectGroundTruth.texture(width: 32, height: 32)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try ReconstructionEngine.render(original: image, layers: [])
        }
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError { }
    }

    func testInvalidMapAndCoordinatesReturnErrors() throws {
        let bad = DifferenceMap(width: Int.max, height: 2, values: [])
        XCTAssertThrowsError(try HeatmapRenderer.render(bad))
        XCTAssertThrowsError(try RegionExtractor.extract(bad, sourceSize: PixelSize(width: 1, height: 1)))
        let map = DifferenceMap(width: 1, height: 1, values: [1])
        XCTAssertThrowsError(try RegionExtractor.extract(map, sourceSize: PixelSize(width: 0, height: 1)))
    }
}
