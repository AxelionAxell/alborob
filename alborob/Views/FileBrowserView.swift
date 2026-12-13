//
//  FileBrowserView.swift
//  alborob
//
//  Directory listing for any path. Grants the path first; every grant is a fresh
//  extension minted by siriactionsd, so navigation into a new tree never inherits
//  access from the parent.
//

import SwiftUI

struct FileBrowserView: View {
    @EnvironmentObject var engine: AlborobEngine
    let path: String

    @State private var entries: [FsEntry] = []
    @State private var report: UnlockReport?
    @State private var loading = true
    @State private var newName = ""
    @State private var showingNewFile = false
    @State private var showingNewFolder = false
    @State private var pendingDelete: FsEntry?
    @State private var status: String?

    private var title: String {
        let last = (path as NSString).lastPathComponent
        return last.isEmpty ? "/" : last
    }

    private var summary: String {
        if let status = status { return status }
        guard let r = report else { return "granting…" }
        if r.ok {
            return "\(entries.count) items · \(r.route) · \(r.tokenClass)"
        }
        return "not granted · \(r.state)"
    }

    var body: some View {
        List {
            if let r = report, !r.ok {
                Section {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(.orange)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(r.error.isEmpty ? "grant refused" : r.error)
                                .font(.footnote)
                            Text("\(r.route) · before \(r.before.summary)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }

            Section(header: Text(summary)) {
                if loading && entries.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("granting and listing…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                } else if entries.isEmpty {
                    Text("empty").foregroundColor(.secondary)
                }

                ForEach(entries) { entry in
                    row(entry)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                pendingDelete = entry
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        newName = ""
                        showingNewFile = true
                    } label: {
                        Label("New file", systemImage: "doc.badge.plus")
                    }
                    Button {
                        newName = ""
                        showingNewFolder = true
                    } label: {
                        Label("New folder", systemImage: "folder.badge.plus")
                    }
                    Divider()
                    Button {
                        Task { await load() }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .alert("New file", isPresented: $showingNewFile) {
            TextField("name", text: $newName)
            Button("Create") { Task { await createFile() } }
            Button("Cancel", role: .cancel) { newName = "" }
        } message: {
            Text(path)
        }
        .alert("New folder", isPresented: $showingNewFolder) {
            TextField("name", text: $newName)
            Button("Create") { Task { await createFolder() } }
            Button("Cancel", role: .cancel) { newName = "" }
        } message: {
            Text(path)
        }
        .confirmationDialog("Delete “\(pendingDelete?.name ?? "")”?",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let entry = pendingDelete { Task { await delete(entry) } }
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("This removes the item from the owning app's container.")
        }
    }

    @ViewBuilder
    private func row(_ entry: FsEntry) -> some View {
        if entry.isDir {
            NavigationLink(destination: LazyView(FileBrowserView(path: entry.path))) {
                EntryRow(entry: entry)
            }
        } else {
            NavigationLink(destination: LazyView(FileDetailView(entry: entry))) {
                EntryRow(entry: entry)
            }
        }
    }

    // MARK: actions

    private func load() async {
        loading = true
        let r = await engine.unlock(path)
        report = r
        if r.ok {
            entries = await engine.list(path)
            status = nil
            if entries.isEmpty { status = "empty · \(r.route)" }
        } else {
            entries = []
            status = nil
        }
        loading = false
    }

    private func createFile() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        newName = ""
        guard !name.isEmpty else { return }
        let full = (path as NSString).appendingPathComponent(name)
        let (ok, err) = await engine.write(full, data: Data())
        await load()
        status = ok ? "created \(name)" : "create failed (errno \(err))"
    }

    private func createFolder() async {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        newName = ""
        guard !name.isEmpty else { return }
        let full = (path as NSString).appendingPathComponent(name)
        let (ok, err) = await engine.mkdir(full)
        await load()
        status = ok ? "created \(name)/" : "mkdir failed (errno \(err))"
    }

    private func delete(_ entry: FsEntry) async {
        let (ok, err) = await engine.remove(entry.path)
        pendingDelete = nil
        await load()
        status = ok ? "removed \(entry.name)" : "remove failed (errno \(err))"
    }
}

private struct EntryRow: View {
    let entry: FsEntry

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .foregroundColor(entry.isDir ? .accentColor : .secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .font(.system(size: 13, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    if !entry.isDir {
                        Text(bytesString(entry.size))
                    }
                    if entry.isLink {
                        Text("→ \(shortPath(entry.linkTarget))").lineLimit(1)
                    }
                    if !entry.readable { Text("no-read") }
                    if entry.writable { Text("w") }
                }
                .font(.system(size: 10, design: .monospaced))
                .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 1)
    }

    private var icon: String {
        if entry.isLink { return "link" }
        if entry.isDir { return "folder" }
        return "doc"
    }
}
