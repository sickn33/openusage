import Foundation

enum BillingCLI {
    static func read(root: URL, executable: String, arguments: [String], failure: ProviderError) throws -> Data {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let process = Process()
        process.executableURL = root.appending(path: executable)
        process.currentDirectoryURL = root
        process.arguments = arguments
        process.environment = ["HOME": home.path, "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin",
                               "CI": "1", "NO_COLOR": "1", "NEON_CLI_TELEMETRY_DISABLED": "1"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw failure }
        let deadline = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: deadline)
        defer { deadline.cancel() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw failure }
        return data
    }
}
