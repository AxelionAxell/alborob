//
//  Components.swift
//  alborob
//
//  Small shared pieces: deferred destinations, the console sheet, share sheet.
//

import SwiftUI
import UIKit

/// Defers construction of a NavigationLink destination until it is pushed.
/// NavigationView has no value-based links, and building a browser per row is wasteful.
struct LazyView<Content: View>: View {
    private let build: () -> Content

    init(_ build: @autoclosure @escaping () -> Content) {
        self.build = build
    }

    var body: some View { build() }
}

struct ConsoleView: View {
    @ObservedObject var store: LogStore
    @Environment(\.presentationMode) private var presentation

    var body: some View {
        NavigationView {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(store.lines.isEmpty ? "no output yet" : store.text)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .id("end")
                }
                .onChange(of: store.lines.count) { _ in
                    proxy.scrollTo("end", anchor: .bottom)
                }
            }
            .navigationTitle("Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Clear") { store.clear() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { presentation.wrappedValue.dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}

/// Toolbar button that presents the console. Every tab carries one.
struct LogButton: View {
    @EnvironmentObject var engine: AlborobEngine
    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            Image(systemName: "terminal")
        }
        .sheet(isPresented: $showing) {
            ConsoleView(store: engine.log)
        }
    }
}

struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct KeyValueRow: View {
    let key: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).foregroundColor(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .multilineTextAlignment(.trailing)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
        }
    }
}

struct Pill: View {
    let text: String
    var tint: Color = .accentColor

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15))
            .foregroundColor(tint)
            .clipShape(Capsule())
    }
}

/// Compact before/after evidence for one granted path.
struct ProofCard: View {
    let report: UnlockReport

    private var tint: Color { report.ok ? .green : .red }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: report.ok ? "lock.open.fill" : "lock.fill")
                    .foregroundColor(tint)
                Text(shortPath(report.path))
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                Pill(text: report.ok ? report.tokenClass : report.state, tint: tint)
            }

            Text(report.headline)
                .font(.caption)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text("before").foregroundColor(.secondary)
                    Text(report.before.summary)
                }
                HStack(spacing: 5) {
                    Text("after").foregroundColor(report.ok ? .green : .secondary)
                    Text(report.after.summary)
                }
            }
            .font(.system(size: 11, design: .monospaced))

            if report.ok {
                Text("ext \(report.tokenBytes) B · handle \(report.handle)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.secondary)
            } else if !report.error.isEmpty {
                Text(report.error)
                    .font(.system(size: 10))
                    .foregroundColor(.red)
            }
        }
        .padding(.vertical, 3)
    }
}

func shortPath(_ p: String) -> String {
    p.replacingOccurrences(of: "/private/var/mobile/", with: "~/")
}

func bytesString(_ n: UInt64) -> String {
    let units = ["B", "KB", "MB", "GB"]
    var value = Double(n)
    var i = 0
    while value >= 1024 && i < units.count - 1 { value /= 1024; i += 1 }
    return i == 0 ? "\(n) B" : String(format: "%.1f %@", value, units[i])
}

func dateString(_ d: Date) -> String {
    guard d.timeIntervalSince1970 > 0 else { return "—" }
    let f = DateFormatter()
    f.dateStyle = .short
    f.timeStyle = .short
    return f.string(from: d)
}
