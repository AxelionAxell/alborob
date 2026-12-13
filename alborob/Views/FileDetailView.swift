//
//  FileDetailView.swift
//  alborob
//
//  View / edit / export a file inside a foreign container. Reads go through the
//  sandbox extension the browser already consumed; writes land in the owning app's
//  container, which is the part ordinary sandboxed apps cannot do.
//

import SwiftUI

struct FileDetailView: View {
    @EnvironmentObject var engine: AlborobEngine
    let entry: FsEntry

    @State private var data: Data?
    @State private var text = ""
    @State private var original = ""
    @State private var isText = false
    @State private var loading = true
    @State private var status = ""
    @State private var errorText = ""
    @State private var shareURL: URL?
    @State private var showingShare = false

    private var dirty: Bool { text != original }

    var body: some View {
        List {
            Section(header: Text("File")) {
                KeyValueRow(key: "size", value: bytesString(entry.size))
                KeyValueRow(key: "mode", value: entry.modeString)
                KeyValueRow(key: "modified", value: dateString(entry.mtime))
                KeyValueRow(key: "access",
                            value: "\(entry.readable ? "r" : "-")\(entry.writable ? "w" : "-")")
                KeyValueRow(key: "path", value: entry.path)
            }

            Section(header: Text(isText ? "Text" : "Hex (first 2 KB)")) {
                if loading {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("reading…").font(.footnote).foregroundColor(.secondary)
                    }
                } else if !errorText.isEmpty {
                    Text(errorText).font(.footnote).foregroundColor(.red)
                } else if isText {
                    TextEditor(text: $text)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(minHeight: 260)
                } else {
                    ScrollView(.horizontal) {
                        Text(hexPreview)
                            .font(.system(size: 10, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(.vertical, 2)
                    }
                }
            }

            Section {
                if isText {
                    Button {
                        Task { await save() }
                    } label: {
                        Label(dirty ? "Save changes" : "Saved", systemImage: "square.and.arrow.down")
                    }
                    .disabled(!dirty || !entry.writable)
                }
                Button {
                    Task { await export() }
                } label: {
                    Label("Export to my Documents", systemImage: "tray.and.arrow.down")
                }
                if !status.isEmpty {
                    Text(status).font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(isPresented: $showingShare) {
            if let url = shareURL {
                ActivityView(items: [url])
            }
        }
    }

    // MARK: data

    private var hexPreview: String {
        guard let data = data else { return "—" }
        let slice = data.prefix(2048)
        var out = ""
        var offset = 0
        var ascii = ""
        for (i, byte) in slice.enumerated() {
            if i % 16 == 0 {
                if i > 0 { out += "  " + ascii + "\n"; ascii = "" }
                out += String(format: "%08x  ", offset)
                offset += 16
            }
            out += String(format: "%02x ", byte)
            ascii += (byte >= 0x20 && byte < 0x7f) ? String(UnicodeScalar(byte)) : "."
        }
        if !ascii.isEmpty {
            let pad = 16 - (slice.count % 16 == 0 ? 16 : slice.count % 16)
            out += String(repeating: "   ", count: pad) + "  " + ascii
        }
        return out
    }

    private func load() async {
        loading = true
        let (payload, err) = await engine.read(entry.path)
        loading = false
        guard let payload = payload else {
            errorText = "read failed (errno \(err))"
            return
        }
        data = payload
        if payload.count <= 512 * 1024,
           !looksBinary(payload),
           let string = String(data: payload, encoding: .utf8) {
            text = string
            original = string
            isText = true
        } else {
            isText = false
            text = ""
            original = ""
        }
        status = ""
    }

    private func looksBinary(_ payload: Data) -> Bool {
        let probe = payload.prefix(1024)
        return probe.contains(0)
    }

    private func save() async {
        guard let payload = text.data(using: .utf8) else { return }
        let (ok, err) = await engine.write(entry.path, data: payload)
        if ok {
            original = text
            data = payload
            status = "wrote \(payload.count) B to \(shortPath(entry.path))"
        } else {
            status = "write failed (errno \(err))"
        }
    }

    private func export() async {
        let dir = (ARPath.ownDocuments as NSString).appendingPathComponent("Exports")
        try? FileManager.default.createDirectory(atPath: dir,
                                                 withIntermediateDirectories: true,
                                                 attributes: nil)
        let dest = (dir as NSString).appendingPathComponent(entry.name)
        let (ok, message) = await engine.copy(entry.path, dest)
        if ok {
            shareURL = URL(fileURLWithPath: dest)
            showingShare = true
            status = "exported to \(shortPath(dest))"
        } else {
            status = "export failed: \(message)"
        }
    }
}
