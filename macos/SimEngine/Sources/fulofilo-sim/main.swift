import Foundation
import SimEngineCore

struct CLIArgs {
    var inputPath: String?
    var outputPath: String?
    var iterations: Int = 100_000
    var seed: UInt64?

    static func parse() -> CLIArgs {
        var args = CLIArgs()
        var iterator = CommandLine.arguments.dropFirst().makeIterator()

        while let arg = iterator.next() {
            switch arg {
            case "--input", "-i":
                args.inputPath = iterator.next()
            case "--output", "-o":
                args.outputPath = iterator.next()
            case "--iterations", "-n":
                if let val = iterator.next(), let intVal = Int(val) {
                    args.iterations = intVal
                }
            case "--seed", "-s":
                if let val = iterator.next(), let uintVal = UInt64(val) {
                    args.seed = uintVal
                }
            case "--help", "-h":
                print("""
                FulôFiló Analytics - Apple Silicon Simulation CLI (`fulofilo-sim`)
                Usage:
                  fulofilo-sim [options]

                Options:
                  -i, --input <file>        Input JSON file path (reads stdin if omitted)
                  -o, --output <file>       Output JSON file path (writes stdout if omitted)
                  -n, --iterations <count>  Iterations per SKU (default: 100000)
                  -s, --seed <uint64>       Deterministic seed for reproducible runs
                  -h, --help                Show this message
                """)
                exit(0)
            default:
                break
            }
        }
        return args
    }
}

let args = CLIArgs.parse()

let inputData: Data
if let inputPath = args.inputPath {
    guard let data = FileManager.default.contents(atPath: inputPath) else {
        FileHandle.standardError.write(Data("❌ Error: Unable to read input file at \(inputPath)\n".utf8))
        exit(1)
    }
    inputData = data
} else {
    inputData = FileHandle.standardInput.readDataToEndOfFile()
}

do {
    let decoder = JSONDecoder()
    let skus = try decoder.decode([SKUInput].self, from: inputData)

    let totalStart = ContinuousClock.now
    let outputs = VectorizedSimulator.simulateBatch(skus: skus, iterations: args.iterations, seed: args.seed)
    let totalElapsed = totalStart.duration(to: .now)
    let totalMs = Double(totalElapsed.components.seconds) * 1000.0 + Double(totalElapsed.components.attoseconds) / 1_000_000_000_000_000.0

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let outputData = try encoder.encode(outputs)

    if let outputPath = args.outputPath {
        try outputData.write(to: URL(fileURLWithPath: outputPath))
        FileHandle.standardError.write(Data("✅ Processed \(outputs.count) SKUs in \(String(format: "%.2f", totalMs)) ms -> \(outputPath)\n".utf8))
    } else {
        FileHandle.standardOutput.write(outputData)
    }
} catch {
    FileHandle.standardError.write(Data("❌ JSON Error: \(error)\n".utf8))
    exit(1)
}
