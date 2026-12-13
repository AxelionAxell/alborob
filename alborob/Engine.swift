//
//  Engine.swift
//  alborob
//
//  Swift surface over the Objective-C escape engine. Every shim call blocks (XPC
//  round trips, directory walks), so all of them are dispatched off the main actor.
//

import Foundation
import Combine

// MARK: - shim value access

@inline(__always) func dictOf(_ v: Any?) -> [String: Any] {
    if let m = v as? [String: Any] { return m }
    guard let m = v as? [AnyHashable: Any] else { return [:] }
    var out: [String: Any] = [:]
    out.reserveCapacity(m.count)
    for (k, v) in m { out[k as? String ?? "\(k)"] = v }
    return out
}

func listOfDicts(_ v: Any?) -> [[String: Any]] {
    if let a = v as? [[String: Any]] { return a }
    if let a = v as? [[AnyHashable: Any]] { return a.map { dictOf($0) } }
    if let a = v as? [Any] { return a.map { dictOf($0) } }
    return []
}

func sval(_ d: [String: Any], _ k: String) -> String { d[k] as? String ?? "" }
func ival(_ d: [String: Any], _ k: String) -> Int {
    if let n = d[k] as? NSNumber { return n.intValue }
    if let i = d[k] as? Int { return i }
    return 0
}
func bval(_ d: [String: Any], _ k: String) -> Bool {
    if let n = d[k] as? NSNumber { return n.boolValue }
    if let b = d[k] as? Bool { return b }
    return false
}
func dval(_ d: [String: Any], _ k: String) -> Double {
    if let n = d[k] as? NSNumber { return n.doubleValue }
    if let x = d[k] as? Double { return x }
    return 0
}
func u64val(_ d: [String: Any], _ k: String) -> UInt64 {
    if let n = d[k] as? NSNumber { return n.uint64Value }
    if let x = d[k] as? UInt64 { return x }
    return 0
}
func i64val(_ d: [String: Any], _ k: String) -> Int64 {
    if let n = d[k] as? NSNumber { return n.int64Value }
    if let x = d[k] as? Int64 { return x }
    return 0
}

/// Runs a blocking shim call without holding the main actor.
func offmain<T>(_ body: @escaping @Sendable () -> T) async -> T {
    await withCheckedContinuation { cont in
        DispatchQueue.global(qos: .userInitiated).async {
            cont.resume(returning: body())
        }
    }
}

// MARK: - models

struct FsProbe {
    var exists = false
    var errnoValue = 0
    var readable = false
    var writable = false
    var listable = false
    var entries = -1
    var size: UInt64 = 0
    var modeString = ""

    init() {}

    init(_ d: [String: Any]) {
        exists = bval(d, "exists")
        errnoValue = ival(d, "errnoValue")
        readable = bval(d, "readable")
        writable = bval(d, "writable")
        listable = bval(d, "listable")
        entries = ival(d, "entryCount")
        size = u64val(d, "size")
        modeString = sval(d, "modeString")
    }

    var summary: String {
        if !exists { return "denied (errno \(errnoValue))" }
        var bits = [readable ? "r" : "-", writable ? "w" : "-"]
        if entries >= 0 { bits.append("\(entries) entries") }
        return "\(bits.joined())  \(modeString)"
    }
}

struct UnlockReport {
    var ok = false
    var path = ""
    var route = "none"
    var state = ""
    var resolved = ""
    var tokenClass = "none"
    var tokenBytes = 0
    var handle: Int64 = -1
    var before = FsProbe()
    var after = FsProbe()
    var error = ""
    var ino: UInt64 = 0

    init() {}

    init(_ d: [String: Any]) {
        ok = bval(d, "ok")
        path = sval(d, "path")
        route = sval(d, "route")
        state = sval(d, "state")
        resolved = sval(d, "resolved")
        tokenClass = sval(d, "tokenClass")
        tokenBytes = ival(d, "tokenBytes")
        handle = i64val(d, "handle")
        before = FsProbe(dictOf(d["before"]))
        after = FsProbe(dictOf(d["after"]))
        error = sval(d, "error")
        ino = u64val(d, "ino")
    }

    var headline: String {
        switch route {
        case "photos":  return "PhotosFileProvider traversal"
        case "fid":     return "LocalStorage fid=\(ino)"
        case "generic": return "Caller bookmark"
        default:        return "unrouted"
        }
    }
}

struct FsEntry: Identifiable {
    let id = UUID()
    let name: String
    let path: String
    let isDir: Bool
    let isLink: Bool
    let size: UInt64
    let modeString: String
    let mtime: Date
    let readable: Bool
    let writable: Bool
    let linkTarget: String

    init(_ d: [String: Any]) {
        name = sval(d, "name")
        path = sval(d, "path")
        isDir = bval(d, "isDir") || bval(d, "linkIsDir")
        isLink = bval(d, "isLink")
        size = u64val(d, "size")
        modeString = sval(d, "modeString")
        mtime = Date(timeIntervalSince1970: dval(d, "mtime"))
        readable = bval(d, "readable")
        writable = bval(d, "writable")
        linkTarget = sval(d, "linkTarget")
    }
}

struct ContainerInfo: Identifiable {
    let id = UUID()
    let path: String
    let identifier: String
    let bundleID: String
    let documents: Int
    let writable: Bool
    let readable: Bool
    let mtime: Date

    init(_ d: [String: Any]) {
        path = sval(d, "path")
        identifier = sval(d, "identifier")
        bundleID = sval(d, "bundleID")
        documents = ival(d, "documents")
        writable = bval(d, "writable")
        readable = bval(d, "readable")
        mtime = Date(timeIntervalSince1970: dval(d, "mtime"))
    }

    var title: String { bundleID.isEmpty ? identifier : bundleID }
}

// MARK: - console

final class LogStore: ObservableObject {
    @Published private(set) var lines: [String] = []

    func append(_ line: String) {
        DispatchQueue.main.async {
            self.lines.append(line)
            if self.lines.count > 4000 { self.lines.removeFirst(self.lines.count - 4000) }
        }
    }

    func clear() {
        DispatchQueue.main.async { self.lines.removeAll() }
    }

    var text: String { lines.joined(separator: "\n") }
}

// MARK: - engine

/// The three container trees that carry a per-app payload.
enum ContainerScope: String, CaseIterable, Identifiable {
    case appData = "/private/var/mobile/Containers/Data/Application"
    case appGroups = "/private/var/mobile/Containers/Shared/AppGroup"
    case extensions = "/private/var/mobile/Containers/Data/PluginKitPlugin"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .appData:    return "App data"
        case .appGroups:  return "App groups"
        case .extensions: return "Extensions"
        }
    }
}

@MainActor
final class AlborobEngine: ObservableObject {
    let log = LogStore()

    @Published var connected = false
    @Published var connecting = false
    @Published var carrier: [String: Any] = [:]
    @Published var identity: [String: Any] = [:]
    @Published var statusLine = "idle"
    @Published var busy = false

    private var booted = false

    init() {
        ar_set_logger { [log] line in log.append(line ?? "") }
    }

    // MARK: lifecycle

    func boot() async {
        guard !booted else { return }
        booted = true
        identity = await offmain { dictOf(ar_identity()) }
        carrier = await offmain { dictOf(ar_carrier_state()) }
        await connect()
    }

    func connect() async {
        guard !connecting else { return }
        connecting = true
        statusLine = "connecting to com.apple.siri.VoiceShortcuts.xpc…"
        let r = await offmain { dictOf(ar_connect()) }
        connected = bval(r, "ok")
        connecting = false
        statusLine = connected
            ? "connected · \(sval(r, "control"))"
            : (sval(r, "error").isEmpty ? "connect failed" : sval(r, "error"))
    }

    // MARK: carrier

    func setCarrier(url: URL) async {
        let scoped = url.startAccessingSecurityScopedResource()
        let r = await offmain { dictOf(ar_set_carrier_url(url)) }
        if scoped { url.stopAccessingSecurityScopedResource() }
        carrier = await offmain { dictOf(ar_carrier_state()) }
        if bval(r, "ok") {
            statusLine = "carrier installed · \(sval(r, "provider"))"
        } else {
            statusLine = sval(r, "error")
        }
    }

    func setCarrierIdentifier(_ fpid: String) async {
        let r = await offmain { dictOf(ar_set_carrier_identifier(fpid)) }
        carrier = await offmain { dictOf(ar_carrier_state()) }
        statusLine = bval(r, "ok")
            ? "carrier installed · \(sval(r, "provider"))"
            : sval(r, "error")
    }

    func refreshCarrier() async {
        carrier = await offmain { dictOf(ar_carrier_state()) }
    }

    var hasCarrier: Bool { bval(carrier, "present") }

    // MARK: escape

    func unlock(_ path: String) async -> UnlockReport {
        let r = await offmain { dictOf(ar_unlock(path)) }
        return UnlockReport(r)
    }

    func photosGrant(_ path: String) async -> UnlockReport {
        let r = await offmain { dictOf(ar_photos_grant(path)) }
        return UnlockReport(r)
    }

    func fidGrant(_ path: String) async -> UnlockReport {
        let r = await offmain { dictOf(ar_fid_grant(path)) }
        return UnlockReport(r)
    }

    // MARK: filesystem

    func status(_ path: String) async -> FsProbe {
        let r = await offmain { dictOf(ar_status(path)) }
        return FsProbe(r)
    }

    func list(_ path: String) async -> [FsEntry] {
        let r = await offmain { dictOf(ar_list(path)) }
        return listOfDicts(r["entries"]).map { FsEntry($0) }
    }

    func read(_ path: String, max: UInt64 = 1_048_576) async -> (Data?, Int32) {
        let r = await offmain { dictOf(ar_read(path, 0, max)) }
        let err = Int32(ival(r, "errnoValue"))
        guard bval(r, "ok"), let data = r["data"] as? Data else { return (nil, err) }
        return (data, 0)
    }

    func write(_ path: String, data: Data, append: Bool = false) async -> (Bool, Int32) {
        let r = await offmain { dictOf(ar_write(path, data, append, true)) }
        return (bval(r, "ok"), Int32(ival(r, "errnoValue")))
    }

    func mkdir(_ path: String) async -> (Bool, Int32) {
        let r = await offmain { dictOf(ar_mkdir(path)) }
        return (bval(r, "ok"), Int32(ival(r, "errnoValue")))
    }

    func remove(_ path: String) async -> (Bool, Int32) {
        let r = await offmain { dictOf(ar_remove(path)) }
        return (bval(r, "ok"), Int32(ival(r, "errnoValue")))
    }

    func copy(_ from: String, _ to: String) async -> (Bool, String) {
        let r = await offmain { dictOf(ar_copy(from, to)) }
        return (bval(r, "ok"), sval(r, "error"))
    }

    func move(_ from: String, _ to: String) async -> (Bool, String) {
        let r = await offmain { dictOf(ar_move(from, to)) }
        return (bval(r, "ok"), sval(r, "error"))
    }

    // MARK: survey

    func scanContainers(_ root: ContainerScope) async -> ([ContainerInfo], UnlockReport, String) {
        busy = true
        statusLine = "granting \(root.label.lowercased())…"
        let r = await offmain { dictOf(ar_scan_containers(root.rawValue)) }
        busy = false
        let items = listOfDicts(r["containers"]).map { ContainerInfo($0) }
        let report = UnlockReport(dictOf(r["unlock"]))
        let note = bval(r, "ok")
            ? "\(items.count) containers"
            : "scan failed (errno \(ival(r, "errnoValue")))"
        statusLine = note
        return (items, report, note)
    }

    func sweep(maxInodes: UInt64 = 400_000, seconds: Double = 8) async -> [String: Any] {
        busy = true
        statusLine = "sweeping inodes…"
        let r = await offmain { dictOf(ar_inode_sweep(maxInodes, seconds)) }
        busy = false
        statusLine = "inode sweep: \(ival(r, "stored")) paths known"
        return r
    }
}
