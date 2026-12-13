//
//  ContentView.swift
//  alborob
//

import SwiftUI

enum ARPath {
    static let media = "/private/var/mobile/Media"
    static let library = "/private/var/mobile/Library"
    static let containers = "/private/var/mobile/Containers"
    static let appData = "/private/var/mobile/Containers/Data/Application"
    static let appGroups = "/private/var/mobile/Containers/Shared/AppGroup"
    static let extensions = "/private/var/mobile/Containers/Data/PluginKitPlugin"

    static var ownDocuments: String {
        NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first
            ?? NSHomeDirectory()
    }
}

struct ContentView: View {
    @StateObject private var engine = AlborobEngine()

    var body: some View {
        TabView {
            EscapeView()
                .tabItem { Label("Escape", systemImage: "bolt.shield.fill") }

            ContainersView()
                .tabItem { Label("Apps", systemImage: "square.stack.3d.up.fill") }

            RootBrowserView(root: ARPath.media)
                .tabItem { Label("Media", systemImage: "photo.on.rectangle.angled") }

            RootBrowserView(root: ARPath.library)
                .tabItem { Label("Library", systemImage: "books.vertical.fill") }

            BrowserTabView()
                .tabItem { Label("Files", systemImage: "folder.fill") }
        }
        .environmentObject(engine)
        .onAppear { Task { await engine.boot() } }
    }
}

struct RootBrowserView: View {
    @EnvironmentObject var engine: AlborobEngine
    let root: String

    var body: some View {
        NavigationView {
            FileBrowserView(path: root)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) { LogButton() }
                }
        }
        .navigationViewStyle(.stack)
    }
}

struct BrowserTabView: View {
    @EnvironmentObject var engine: AlborobEngine
    @State private var typed = ARPath.media
    @State private var current = ARPath.media

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    TextField("/absolute/path", text: $typed)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .font(.system(size: 12, design: .monospaced))
                    Button("Go") {
                        let trimmed = typed.trimmingCharacters(in: .whitespaces)
                        if !trimmed.isEmpty { current = trimmed }
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)

                Menu {
                    Button("Media") { jump(ARPath.media) }
                    Button("Library") { jump(ARPath.library) }
                    Button("App containers") { jump(ARPath.appData) }
                    Button("App groups") { jump(ARPath.appGroups) }
                    Button("Extensions") { jump(ARPath.extensions) }
                    Button("My Documents") { jump(ARPath.ownDocuments) }
                } label: {
                    HStack {
                        Image(systemName: "location")
                        Text(shortPath(current)).font(.system(size: 11, design: .monospaced))
                        Spacer()
                        Image(systemName: "chevron.down").font(.caption)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }

                Divider()
                FileBrowserView(path: current)
            }
            .navigationTitle("Files")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { LogButton() }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func jump(_ p: String) {
        typed = p
        current = p
    }
}
