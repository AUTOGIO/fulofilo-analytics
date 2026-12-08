import Foundation
import Accelerate

public struct SplitMix64PRNG {
    private var state: UInt64
    public init(seed: UInt64) { self.state = seed }

    public mutating func nextUniform() -> Float {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z &>> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z &>> 27)) &* 0x94D049BB133111EB
        z = z ^ (z &>> 31)
        let bits = (z &>> 40) | 0x3F800000
        let f = Float(bitPattern: UInt32(bits))
        return max(1.0e-7, min(f - 1.0, 0.9999999))
    }

    /// Fill a buffer while preserving the same PRNG sequence as scalar calls.
    public mutating func nextUniforms(into buffer: inout [Float]) {
        for i in buffer.indices {
            buffer[i] = nextUniform()
        }
    }
}

public enum VectorizedSimulator {
    private static let chunkSize = 4096

    public static func simulate(sku: SKUInput, iterations: Int = 100_000, seed: UInt64? = nil) -> SimulationOutput {
        let startTime = ContinuousClock.now

        var prng = SplitMix64PRNG(seed: seed ?? UInt64.random(in: 1...UInt64.max))
        var leadTimeDemands = [Float](repeating: 0.0, count: iterations)

        let muD = Float(sku.dailyAvgDemand)
        let sigmaD = Float(sku.dailyDemandStd)
        let muL = Float(sku.leadTimeDays)
        let sigmaL = Float(sku.leadTimeStd)
        let currentStock = Float(sku.currentStock)

        var stockouts: Int = 0

        // Pre-allocate all chunk buffers.
        var u1 = [Float](repeating: 0.0, count: chunkSize)
        var u2 = [Float](repeating: 0.0, count: chunkSize)
        var u3 = [Float](repeating: 0.0, count: chunkSize)
        var u4 = [Float](repeating: 0.0, count: chunkSize)

        var logBuf = [Float](repeating: 0.0, count: chunkSize)
        var sqrtBuf = [Float](repeating: 0.0, count: chunkSize)
        var cosBuf = [Float](repeating: 0.0, count: chunkSize)
        var z0 = [Float](repeating: 0.0, count: chunkSize)
        var z1 = [Float](repeating: 0.0, count: chunkSize)
        var lead = [Float](repeating: 0.0, count: chunkSize)
        var demand = [Float](repeating: 0.0, count: chunkSize)
        var angle = [Float](repeating: 0.0, count: chunkSize)
        var term1 = [Float](repeating: 0.0, count: chunkSize)
        var term2 = [Float](repeating: 0.0, count: chunkSize)

        var processed = 0
        while processed < iterations {
            let remaining = iterations - processed
            let size = min(chunkSize, remaining)
            let count = [Int32(size)]

            // Preserve scalar PRNG ordering: u1, u2, u3, u4 per iteration.
            prng.nextUniforms(into: &u1)
            prng.nextUniforms(into: &u2)
            prng.nextUniforms(into: &u3)
            prng.nextUniforms(into: &u4)

            // Box-Muller: z0 = sqrt(-2 * log(u1)) * cos(2 * pi * u2)
            vvlogf(&logBuf, u1, count)
            vDSP.multiply(-2.0, logBuf, result: &sqrtBuf)
            vvsqrtf(&sqrtBuf, sqrtBuf, count)

            // cos(2 * pi * u2) == cospi(2 * u2)
            vDSP.multiply(2.0, u2, result: &angle)
            vvcospif(&cosBuf, angle, count)

            vDSP.multiply(sqrtBuf, cosBuf, result: &z0)

            // sampledLead = max(1.0, muL + sigmaL * z0)
            vDSP.multiply(sigmaL, z0, result: &lead)
            vDSP.add(muL, lead, result: &lead)
            for i in 0..<size {
                lead[i] = max(1.0, lead[i])
            }

            // Box-Muller: z1 = sqrt(-2 * log(u3)) * cos(2 * pi * u4)
            vvlogf(&logBuf, u3, count)
            vDSP.multiply(-2.0, logBuf, result: &sqrtBuf)
            vvsqrtf(&sqrtBuf, sqrtBuf, count)

            vDSP.multiply(2.0, u4, result: &angle)
            vvcospif(&cosBuf, angle, count)

            vDSP.multiply(sqrtBuf, cosBuf, result: &z1)

            // sampledDemand = max(0.0, (sampledLead * muD) + (sqrt(sampledLead) * sigmaD * z1))
            vvsqrtf(&sqrtBuf, lead, count)

            vDSP.multiply(muD, lead, result: &term1)
            vDSP.multiply(sigmaD, sqrtBuf, result: &term2)
            vDSP.multiply(term2, z1, result: &term2)
            vDSP.add(term1, term2, result: &demand)

            for i in 0..<size {
                demand[i] = max(0.0, demand[i])
                leadTimeDemands[processed + i] = demand[i]
                if demand[i] > currentStock {
                    stockouts += 1
                }
            }

            processed += size
        }

        leadTimeDemands.sort()

        let pIndex = min(iterations - 1, max(0, Int(Double(iterations) * sku.serviceLevel)))
        let pLeadDemand = Double(leadTimeDemands[pIndex])

        let meanLeadDemand = Double(muD * muL)
        let safetyStock = max(0.0, pLeadDemand - meanLeadDemand)
        let reorderPoint = meanLeadDemand + safetyStock
        let stockoutRiskPct = (Double(stockouts) / Double(iterations)) * 100.0

        let elapsed = startTime.duration(to: .now)
        let elapsedMs = Double(elapsed.components.seconds) * 1000.0 + Double(elapsed.components.attoseconds) / 1_000_000_000_000_000.0

        return SimulationOutput(
            sku: sku.sku,
            name: sku.name,
            p95LeadDemand: (pLeadDemand * 10.0).rounded() / 10.0,
            recommendedSafetyStock: (safetyStock * 10.0).rounded() / 10.0,
            reorderPoint: (reorderPoint * 10.0).rounded() / 10.0,
            stockoutRiskCurrentPct: (stockoutRiskPct * 10.0).rounded() / 10.0,
            computeEngine: "CPU_Accelerate_SIMD",
            elapsedMs: (elapsedMs * 1000.0).rounded() / 1000.0
        )
    }

    public static func simulateBatch(skus: [SKUInput], iterations: Int = 100_000, seed: UInt64? = nil) -> [SimulationOutput] {
        var results = [SimulationOutput?](repeating: nil, count: skus.count)
        let lock = NSLock()

        DispatchQueue.concurrentPerform(iterations: skus.count) { index in
            let skuSeed = seed.map { $0 &+ UInt64(index) &* 104729 }
            let output = simulate(sku: skus[index], iterations: iterations, seed: skuSeed)
            lock.lock()
            results[index] = output
            lock.unlock()
        }

        return results.compactMap { $0 }
    }
}
