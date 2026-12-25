// Counts the visible dialog boxes of one app on macOS (engine issue #16). Prints the number, and each box on stderr.
//
//   swift boxes-macos.swift <pid> [<window number to leave out> ...]
//
// On macOS a dialog can be a sheet with no title, so a count of window titles does not work. This counts every window
// of the process that macOS shows on the screen, without the app's own windows: give their numbers, which Electron
// tells with win.getMediaSourceId() ("window:<number>:0"). It needs no permission: it reads no titles and no pixels.
import CoreGraphics
import Foundation

let numbers = CommandLine.arguments.dropFirst().map { Int($0) }
guard let first = numbers.first, let pid = first, !numbers.contains(where: { $0 == nil }) else {
  FileHandle.standardError.write("usage: swift boxes-macos.swift <pid> [<window number to leave out> ...]\n".data(using: .utf8)!)
  exit(2)
}
let ownWindows = Set(numbers.dropFirst().compactMap { $0 })
guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
  FileHandle.standardError.write("macOS gave no window list: is anybody logged in?\n".data(using: .utf8)!)
  exit(3)
}
var boxes = 0
for window in list where window[kCGWindowOwnerPID as String] as? Int == pid {
  let number = window[kCGWindowNumber as String] as? Int ?? 0
  let bounds = window[kCGWindowBounds as String] as? [String: Double] ?? [:]
  let width = bounds["Width"] ?? 0, height = bounds["Height"] ?? 0
  // Shadows and helper windows of a sheet are tiny or have no opacity.
  let alpha = window[kCGWindowAlpha as String] as? Double ?? 1
  if ownWindows.contains(number) || alpha == 0 || width < 100 || height < 60 { continue }
  boxes += 1
  FileHandle.standardError.write("box: window \(number), \(Int(width))x\(Int(height))\n".data(using: .utf8)!)
}
print(boxes)
