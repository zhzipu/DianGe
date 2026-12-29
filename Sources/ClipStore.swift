import Foundation
import SQLite3

// A private, local database keeps writes incremental as the history grows.
// Only the page currently displayed is loaded into memory.
final class ClipStore {
    enum Failure:Error { case database }
    private let db:OpaquePointer
    static let pageSize = 40

    init(file:URL?) throws {
        if let file {
            try FileManager.default.createDirectory(at:file.deletingLastPathComponent(),
                withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        }
        var handle:OpaquePointer?
        guard sqlite3_open(file?.path ?? ":memory:",&handle) == SQLITE_OK, let handle else {
            sqlite3_close(handle)
            throw Failure.database
        }
        db = handle
        if let file {
            try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:file.path)
        }
        sqlite3_busy_timeout(db,250)
        try run("PRAGMA secure_delete=ON")
        try run("CREATE TABLE IF NOT EXISTS clips (id INTEGER PRIMARY KEY, body TEXT NOT NULL UNIQUE, pinned INTEGER NOT NULL DEFAULT 0)")
        try run("CREATE INDEX IF NOT EXISTS ordering ON clips(pinned DESC,id DESC)")
    }
    deinit { sqlite3_close(db) }

    private func run(_ sql:String, _ text:String? = nil, row:(OpaquePointer)->Void = { _ in }) throws {
        var stmt:OpaquePointer?
        guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK, let stmt else { throw Failure.database }
        defer { sqlite3_finalize(stmt) }
        if let text {
            let transient = unsafeBitCast(-1,to:sqlite3_destructor_type.self)
            guard sqlite3_bind_text(stmt,1,text,Int32(text.utf8.count),transient) == SQLITE_OK else { throw Failure.database }
        }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: row(stmt)
            case SQLITE_DONE: return
            default: throw Failure.database
            }
        }
    }

    func record(_ value:String) throws {
        // Re-copying an existing item moves it to the top, except pinned items.
        try run("""
            INSERT OR REPLACE INTO clips(body) SELECT ?1
            WHERE NOT EXISTS (SELECT 1 FROM clips WHERE body=?1 AND pinned=1)
            AND ?1 IS NOT (SELECT body FROM clips WHERE pinned=0 ORDER BY id DESC LIMIT 1)
            """,value)
    }
    func pin(_ value:String, _ pinned:Bool) throws {
        try run("INSERT OR REPLACE INTO clips(body,pinned) SELECT body,\(pinned ? 1 : 0) FROM clips WHERE body=?1",value)
    }
    func remove(_ value:String) throws { try run("DELETE FROM clips WHERE body=?1",value) }
    func clear() throws { try run("DELETE FROM clips") }

    func count() throws -> Int {
        var count = 0
        try run("SELECT count(*) FROM clips") { count = Int(sqlite3_column_int64($0,0)) }
        return count
    }
    func page(_ index:Int) throws -> (items:[String],pinned:Set<String>) {
        var items = [String](), pinned = Set<String>()
        try run("SELECT body,pinned FROM clips ORDER BY pinned DESC,id DESC LIMIT \(Self.pageSize) OFFSET \(index*Self.pageSize)") { stmt in
            guard let pointer = sqlite3_column_text(stmt,0) else { return }
            let bytes = UnsafeBufferPointer(start:pointer,count:Int(sqlite3_column_bytes(stmt,0)))
            let body = String(decoding:bytes,as:UTF8.self)
            items.append(body)
            if sqlite3_column_int(stmt,1) != 0 { pinned.insert(body) }
        }
        return (items,pinned)
    }
}
