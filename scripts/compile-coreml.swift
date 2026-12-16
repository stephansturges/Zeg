// Build tool only. The app opens the resulting local assets directly.
import CoreML
import Foundation

guard CommandLine.arguments.count == 3 else {
    fatalError("Expected an input .mlpackage and an output .mlmodelc")
}
let input = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = URL(fileURLWithPath: CommandLine.arguments[2])
let files = FileManager.default
let compiled = try MLModel.compileModel(at: input)
defer { try? files.removeItem(at: compiled) }

// The compiler's optional analytics directory includes a random build ID.
// Only copy the deterministic inference payload into the model lock.
try files.createDirectory(at: destination, withIntermediateDirectories: false)
for file in ["coremldata.bin", "model.mil", "weights"] {
    try files.moveItem(at: compiled.appendingPathComponent(file), to: destination.appendingPathComponent(file))
}
