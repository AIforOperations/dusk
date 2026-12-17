// redswitch off|light|medium|deep : set red mode on every connected display
import AppKit
guard CommandLine.arguments.count == 2, let level = RedLevel(rawValue: CommandLine.arguments[1]) else {
    FileHandle.standardError.write(Data("usage: redswitch off|light|medium|deep\n".utf8))
    exit(2)
}
if !NSRunningApplication.runningApplications(withBundleIdentifier: RedEngine.appID).isEmpty {
    RedEngine.save(level)
    DistributedNotificationCenter.default().postNotificationName(
        RedEngine.message, object: level.rawValue, userInfo: nil, deliverImmediately: true)
    exit(0)
}
guard RedEngine.apply(level) else {
    FileHandle.standardError.write(Data("red mode failed: no display accepted it\n".utf8))
    exit(1)
}
