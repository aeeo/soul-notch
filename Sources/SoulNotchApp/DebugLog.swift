import Foundation

/// 可选文件日志：只有设置 `SOULNOTCH_DEBUG=1` 才写，平时无副作用。
enum DebugLog {
    static func write(_ line: String) {
        guard ProcessInfo.processInfo.environment["SOULNOTCH_DEBUG"] == "1" else { return }
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Logs")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("soul-notch.log")
        let text = "\(Date()) \(line)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(text.utf8))
            try? handle.close()
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}