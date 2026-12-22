import AppKit
import SwiftUI

struct Inventory: Decodable {
    struct Machine: Decodable { let Name, Status, Zone: String }
    let machines: [Machine]
    let time: Double
    let project: String
}
enum Portable {
    static func setup() {
        if let url = Bundle.main.url(forResource:"Setup",withExtension:"command") { NSWorkspace.shared.open(url) }
    }
    static func helper(_ args: [String]) -> Process {
        let task = Process()
        task.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/cronos-cli")
        task.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(NSHomeDirectory())/.local/bin:/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        task.environment = env
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        return task
    }
    static func call(_ op: String) async throws -> Data {
        try await Task.detached(priority:.utility) {
            let task = helper([op])
            let pipe = Pipe()
            task.standardOutput = pipe
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { throw CocoaError(.fileReadUnknown) }
            return data
        }.value
    }
}
