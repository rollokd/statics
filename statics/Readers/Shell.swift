import Foundation

/// Runs one of Apple's command-line tools and returns what it printed. Used where macOS has no other way to get a reading.
enum Shell {
    static func run(_ path: String, _ arguments: [String]) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let process = Process(), output = Pipe()
                process.executableURL = URL(filePath: path)
                process.arguments = arguments
                // Fixed language and number format, so the text can be read.
                process.environment = ["LC_ALL": "C"]
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                process.qualityOfService = .utility
                do { try process.run() } catch { return continuation.resume(returning: nil) }
                let data = try? output.fileHandleForReading.readToEnd()
                process.waitUntilExit()
                continuation.resume(returning: process.terminationStatus == 0 ? data.map { String(decoding: $0, as: UTF8.self) } : nil)
            }
        }
    }

    /// Runs a tool for what it does, and returns its exit status and what it printed as an error. Nil if it couldn't start.
    static func status(_ path: String, _ arguments: [String]) async -> (status: Int32, error: String)? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process(), errors = Pipe()
                process.executableURL = URL(filePath: path)
                process.arguments = arguments
                process.environment = ["LC_ALL": "C"]
                process.standardOutput = FileHandle.nullDevice
                process.standardError = errors
                process.standardInput = FileHandle.nullDevice
                do { try process.run() } catch { return continuation.resume(returning: nil) }
                let data = try? errors.fileHandleForReading.readToEnd()
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, data.map { String(decoding: $0, as: UTF8.self) } ?? ""))
            }
        }
    }
}
