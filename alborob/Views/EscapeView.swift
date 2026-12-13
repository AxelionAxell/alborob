//
//  EscapeView.swift
//  alborob
//
//  The bypass console: session state, carrier, routed grants, and the before/after
//  evidence table that proves the sandbox boundary moved.
//

import SwiftUI
import UniformTypeIdentifiers

struct EscapeView: View {
    @EnvironmentObject var engine: AlborobEngine

    @State private var importing = false
    @State private var running = false
    @State private var target = ARPath.media
    @State private var fpid = ""
    @State private var results: [UnlockReport] = []
    @State private var sweepNote = ""

    var body: some View {
        NavigationView {
            Form {
                sessionSection
                carrierSection
                targetsSection
                proofSection
                if !results.isEmpty { resultsSection }
            }
            .navigationTitle("alborob")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { LogButton() }
            }
        }
        .navigationViewStyle(.stack)
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.item],
                      allowsMultipleSelection: false,
                      onCompletion: handleImport)
    }

    // MARK: sections

    private var sessionSection: some View {
        Section(header: Text("Session")) {
            HStack {
                Circle()
                    .fill(engine.connected ? Color.green : (engine.connecting ? .orange : .red))
                    .frame(width: 9, height: 9)
                Text(engine.connected ? "VoiceShortcuts XPC open" : "not connected")
                    .font(.subheadline)
                Spacer()
                Button(engine.connected ? "Recheck" : "Connect") {
                    Task { await engine.connect() }
                }
                .buttonStyle(.bordered)
                .disabled(engine.connecting)
            }

            KeyValueRow(key: "status", value: engine.statusLine)

            if !engine.identity.isEmpty {
                KeyValueRow(key: "device", value: sval(engine.identity, "machine"))
                KeyValueRow(key: "ios",
                            value: "\(sval(engine.identity, "os")) (\(sval(engine.identity, "build")))")
                KeyValueRow(key: "bundle", value: sval(engine.identity, "bundleID"))
                KeyValueRow(key: "uid", value: "\(ival(engine.identity, "uid"))")
            }
        }
    }

    private var carrierSection: some View {
        Section(header: Text("FileProvider carrier")) {
            if engine.hasCarrier {
                KeyValueRow(key: "provider", value: sval(engine.carrier, "provider"))
                KeyValueRow(key: "domain", value: sval(engine.carrier, "domain"))
                KeyValueRow(key: "blob", value: sval(engine.carrier, "blobPrefix") + "…")
            } else {
                Text("No carrier yet. The daemon resolves the blob out of a real bookmark and never checks it against the provider/item it is paired with — so one genuine FileProvider bookmark is enough to mint extensions for any provider.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }

            Button {
                importing = true
            } label: {
                Label(engine.hasCarrier ? "Replace carrier file" : "Choose carrier file",
                      systemImage: "folder.badge.plus")
            }
            Text("Pick any file inside iCloud Drive or On My iPhone in the Files picker.")
                .font(.caption2)
                .foregroundColor(.secondary)

            if bval(engine.carrier, "bookmark") && !engine.hasCarrier {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Bookmark kept, no fp: record in it. Paste a real identifier:")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    TextField("fp:/<blob>/<provider>/<domain>/<item>", text: $fpid)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .font(.system(size: 11, design: .monospaced))
                    Button("Use identifier") {
                        Task { await engine.setCarrierIdentifier(fpid) }
                    }
                    .buttonStyle(.bordered)
                    .font(.footnote)
                }
            }
        }
    }

    private var targetsSection: some View {
        Section(header: Text("Grant a root")) {
            Button { grant(ARPath.appData) } label: {
                Label("App containers (other apps' data)", systemImage: "square.stack.3d.up")
            }
            Button { grant(ARPath.media) } label: {
                Label("Media", systemImage: "photo.on.rectangle")
            }
            Button { grant(ARPath.library) } label: {
                Label("Library", systemImage: "books.vertical")
            }
            HStack(spacing: 6) {
                TextField("custom path", text: $target)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .font(.system(size: 12, design: .monospaced))
                Button("Grant") { grant(target) }
                    .buttonStyle(.bordered)
            }
            Button {
                Task {
                    let r = await engine.sweep()
                    sweepNote = "\(ival(r, "stored")) paths · \(ival(r, "resolved")) inodes · "
                        + String(format: "%.1fs", dval(r, "elapsed"))
                }
            } label: {
                Label(sweepNote.isEmpty ? "Run inode sweep (unlocks Library paths)" : sweepNote,
                      systemImage: "magnifyingglass")
            }
            .font(.footnote)
        }
    }

    private var proofSection: some View {
        Section(header: Text("Bypass proof")) {
            Button {
                Task { await runProof() }
            } label: {
                HStack {
                    Label("Run full proof", systemImage: "lock.open")
                    Spacer()
                    if running { ProgressView() }
                }
            }
            .disabled(running || !engine.hasCarrier)
            Text("Unlocks each root, then re-probes it: the sandbox denies the path before the grant and allows it after.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private var resultsSection: some View {
        Section(header: HStack {
            Text("Evidence")
            Spacer()
            Button("Clear") { results.removeAll() }.font(.caption)
        }) {
            ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                ProofCard(report: r)
            }
        }
    }

    // MARK: actions

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            Task { await engine.setCarrier(url: url) }
        case .failure(let error):
            engine.log.append("carrier pick failed: \(error.localizedDescription)")
        }
    }

    private func grant(_ path: String) {
        guard engine.hasCarrier else {
            engine.log.append("grant \(path): no carrier installed")
            return
        }
        Task {
            let report = await engine.unlock(path)
            results.insert(report, at: 0)
        }
    }

    private func runProof() async {
        running = true
        results.removeAll()
        defer { running = false }

        for path in [ARPath.appData, ARPath.media, ARPath.library] {
            let report = await engine.unlock(path)
            results.append(report)
        }

        // One real app container, if the root grant produced anything.
        let (containers, _, _) = await engine.scanContainers(.appData)
        if let first = containers.first {
            let report = await engine.unlock(first.path)
            results.append(report)
        }
    }
}
