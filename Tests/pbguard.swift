// Runs a command with the general pasteboard saved in memory and put back
// afterwards, whatever the command did. Nothing it saves is printed or written.
import AppKit

let board = NSPasteboard.general
let saved: [[(NSPasteboard.PasteboardType, Data)]] = (board.pasteboardItems ?? []).map { item in
    item.types.compactMap { t in item.data(forType: t).map { (t, $0) } }
}
let args = Array(CommandLine.arguments.dropFirst())
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
p.arguments = args
signal(SIGINT, SIG_IGN)
try! p.run()
p.waitUntilExit()
board.clearContents()
let items: [NSPasteboardItem] = saved.map { pairs in
    let item = NSPasteboardItem()
    for (t, d) in pairs {
        item.setData(d, forType: t)
    }
    return item
}
if !items.isEmpty {
    board.writeObjects(items)
}
FileHandle.standardError.write("pbguard: pasteboard put back (\(saved.count) item(s))\n".data(using: .utf8)!)
exit(p.terminationStatus)
