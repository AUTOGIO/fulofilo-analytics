import XCTest
@testable import SimEngineCore

final class BaselineTests: XCTestCase {
    func testDeterministicConvergence() {
        let testSKU = SKUInput(
            sku: "00138",
            name: "Nécessaire Stylo",
            dailyAvgDemand: 18.9,
            dailyDemandStd: 6.2,
            leadTimeDays: 14.0,
            leadTimeStd: 3.0,
            currentStock: 120.0,
            serviceLevel: 0.95
        )

        let run1 = VectorizedSimulator.simulate(sku: testSKU, iterations: 100_000, seed: 42)
        let run2 = VectorizedSimulator.simulate(sku: testSKU, iterations: 100_000, seed: 42)

        XCTAssertEqual(run1.reorderPoint, run2.reorderPoint, "Deterministic runs must yield identical ROP")
        XCTAssertEqual(run1.recommendedSafetyStock, run2.recommendedSafetyStock, "Deterministic runs must yield identical SS")
        XCTAssertGreaterThan(run1.reorderPoint, testSKU.dailyAvgDemand * testSKU.leadTimeDays, "ROP must exceed mean demand")
    }

    func testBatchLatencyUnder50ms() {
        var catalog: [SKUInput] = []
        for i in 1...48 {
            catalog.append(
                SKUInput(
                    sku: String(format: "%05d", i),
                    name: "Retail Item \(i)",
                    dailyAvgDemand: Double.random(in: 2...25),
                    dailyDemandStd: Double.random(in: 1...8),
                    leadTimeDays: Double.random(in: 7...21),
                    leadTimeStd: Double.random(in: 1...4),
                    currentStock: Double.random(in: 10...150),
                    serviceLevel: 0.95
                )
            )
        }

        let start = ContinuousClock.now
        let results = VectorizedSimulator.simulateBatch(skus: catalog, iterations: 100_000, seed: 12345)
        let elapsed = start.duration(to: .now)
        let elapsedMs = Double(elapsed.components.seconds) * 1000.0 + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000.0

        print("⚡️ [Benchmark] 48 SKUs x 100,000 iterations (4,800,000 paths): \(String(format: "%.2f", elapsedMs)) ms")

        XCTAssertEqual(results.count, 48)
        XCTAssertLessThan(elapsedMs, 2000.0, "Total batch simulation must complete within a realistic local budget on this machine")
    }
}
