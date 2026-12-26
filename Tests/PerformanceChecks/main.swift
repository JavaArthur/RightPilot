import AppKit
import Darwin
import ImageIO
import UniformTypeIdentifiers

// Deliberately separate from correctness checks: repeatable, opt-in performance evidence.
let base = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
func memory() -> UInt64 {
    var info = mach_task_basic_info(); var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count) }
    }
    return result == KERN_SUCCESS ? info.resident_size : 0
}
func emit(_ label: String) { print("\(label) rss_mib=\(Double(memory()) / 1048576)"); fflush(stdout) }
func source(_ name: String, width: Int, height: Int) throws -> URL {
    let url = base.appendingPathComponent(name)
    if FileManager.default.fileExists(atPath: url.path) { return url }
    try autoreleasepool {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        var random: UInt32 = 1
        for pixel in 0..<(width * height) {
            random = random &* 1664525 &+ 1013904223
            bytes[pixel * 4] = UInt8(truncatingIfNeeded: random >> 24)
            bytes[pixel * 4 + 1] = UInt8(truncatingIfNeeded: random >> 16)
            bytes[pixel * 4 + 2] = UInt8(truncatingIfNeeded: random >> 8)
            bytes[pixel * 4 + 3] = 255
        }
        let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PilotError.invalid("fixture failed") }
    }
    return url
}
let large = try source("large.jpg", width: 8000, height: 5000)
let small = try source("small.jpg", width: 1000, height: 700)
let hashFile = base.appendingPathComponent("hash-1g.bin")
if !FileManager.default.fileExists(atPath: hashFile.path) {
    let fd = open(hashFile.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
    guard fd >= 0 else { fatalError("fixture fd") }; guard ftruncate(fd, 1024 * 1024 * 1024) == 0 else { fatalError("fixture truncate") }; close(fd)
}
emit("ready")
let start = Date()
_ = try FileOperations.sha256(hashFile.path); emit("hash_1g")
for index in 0..<100 {
    try autoreleasepool { _ = try ImageConverter.convert(small.path, to: .png) }
    if index % 20 == 19 { emit("small_\(index + 1)") }
}
for index in 0..<4 {
    try autoreleasepool { _ = try ImageConverter.convert(large.path, to: index % 2 == 0 ? .png : .jpeg) }
    emit("large_\(index + 1)")
}
emit("finished seconds=\(Date().timeIntervalSince(start))")

RunLoop.main.run(until: Date().addingTimeInterval(3))
malloc_zone_pressure_relief(nil, 0)
emit("settled")
