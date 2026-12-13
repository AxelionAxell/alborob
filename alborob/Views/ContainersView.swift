//
//  ContainersView.swift
//  alborob
//
//  Every app container on the device, read out of the container metadata plists
//  after the Containers root has been granted.
//

import SwiftUI

struct ContainersView: View {
    @EnvironmentObject var engine: AlborobEngine

    @State private var scope: ContainerScope = .appData
    @State private var items: [ContainerInfo] = []
    @State private var report: UnlockReport?
    @State private var loading = false
    @State private var filter = ""
    @State private var note = ""

    private var filtered: [ContainerInfo] {
        guard !filter.isEmpty else { return items }
        let needle = filter.lowercased()
        return items.filter {
            $0.bundleID.lowercased().contains(needle) || $0.identifier.lowercased().contains(needle)
        }
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    Picker("Scope", selection: $scope) {
                        ForEach(ContainerScope.allCases) { root in
                            Text(root.label).tag(root)
                        }
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .onChange(of: scope) { _ in
                        Task { await load() }
                    }
                }

                if let report = report {
                    Section(header: Text("Route")) {
                        ProofCard(report: report)
                    }
                }

                Section(header: Text(note.isEmpty ? "containers" : note)) {
                    if loading && items.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("granting root and reading metadata…")
                                .font(.footnote)
                                .foregroundColor(.secondary)
                        }
                    }
                    ForEach(filtered) { container in
                        NavigationLink(destination: LazyView(FileBrowserView(path: container.path))) {
                            ContainerRow(container: container)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("App data")
            .searchable(text: $filter, prompt: "Filter bundle id")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        Task { await load() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .disabled(loading)
                }
                ToolbarItem(placement: .navigationBarTrailing) { LogButton() }
            }
            .task { await load() }
        }
        .navigationViewStyle(.stack)
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        let (list, unlock, summary) = await engine.scanContainers(scope)
        items = list
        report = unlock
        note = summary
        loading = false
    }
}

private struct ContainerRow: View {
    let container: ContainerInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(container.title)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)

            HStack(spacing: 8) {
                Text(container.identifier.prefix(8))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
                if container.documents > 0 {
                    Text("\(container.documents) docs")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                Spacer()
                if container.readable { Pill(text: "r", tint: .blue) }
                if container.writable { Pill(text: "w", tint: .green) }
            }
        }
        .padding(.vertical, 2)
    }
}
