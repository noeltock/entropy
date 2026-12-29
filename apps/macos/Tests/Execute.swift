import Foundation
@main struct Execute {
 static func blocked(_ test:() throws -> Void) {
    do {try test(); fatalError("Unsafe plan accepted")} catch {print("Held:",error.localizedDescription)}
 }
 static func main() throws {
    let s = try Snapshot.read()
    let r = s.picks.first!
    let cache = home.appendingPathComponent("Library/Caches/pip")
    let example = cache.appendingPathComponent("example")
    let fm = FileManager.default
    precondition(home.deletingLastPathComponent().lastPathComponent.hasPrefix("cache-test."))
    precondition(r.paths == [cache.path])
    let check = {try Cleanup.prepare(run:s.run,ref:r.ref)}
    precondition(Cleanup.candidate(r))
    let ticket = try check()
    let file = try FileHandle(forReadingFrom:example)
    blocked {_ = try check()}
    try file.close()
    let hold = root.appendingPathComponent("lock")
    try Data("\(getpid())\n".utf8).write(to:hold)
    blocked {_ = try Cleanup.apply(ticket)}
    try fm.moveItem(at:hold,to:home.appendingPathComponent("old-lock"))
    let other = s.rows.first(where:{$0.key == "path:backups"})!
    blocked {_ = try Cleanup.prepare(run:s.run,ref:other.ref)}
    let mismatch = Ticket(run:ticket.run,ref:ticket.ref,key:ticket.key,path:ticket.path,cost:ticket.cost,kib:ticket.kib,device:ticket.device,inode:ticket.inode+1)
    blocked {_ = try Cleanup.apply(mismatch)}
    precondition(fm.fileExists(atPath:example.path))
    let result = try Cleanup.apply(ticket)
    precondition(!s.excludingMoves([result]).rows.contains { $0.id == r.id })
    var later = s
    later.run += 1
    precondition(later.excludingMoves([result]).rows.contains { $0.id == r.id })
    var pending = result
    pending.state = "pending"
    precondition(s.excludingMoves([pending]).rows.contains { $0.id == r.id })
    precondition(result.privateBytes == ticket.privateBytes)
    precondition(result.observedDelta == result.after! - result.before!)
    precondition(result.state == "trashed" && !fm.fileExists(atPath:cache.path))
    blocked {_ = try Cleanup.apply(ticket)}
    try fm.createSymbolicLink(at:cache,withDestinationURL:home.appendingPathComponent("backups"))
    blocked {_ = try check()}
    precondition(fm.fileExists(atPath:cache.appendingPathComponent("sentinel").path))
    print("PASS exact cache moved to Trash, stale, busy, locked, replaced, replay and alias refused")
 }
}
