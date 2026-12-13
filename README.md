# alborob
<<<<<<< HEAD

A sandbox escape toolkit for iOS 15.0 through 27.3 (RC), packaged as a buildable
iOS app. It turns the hotd0g research (siriactionsd's unguarded
`resolveBookmarkData:` plus `PhotosFileProvider` traversal and
`LocalStorage`'s `fid=` namespace) into a browser that can read and write other
apps' containers, the shared Media store, and mobile-owned Library directories.

| Feature | Where it lives |
|---|---|
| App container access | Apps → pick a container → browse / create / edit / delete |
| App data access | Apps tab, bundle IDs read from each container's metadata plist |
| Media access | Media tab (`/private/var/mobile/Media`) |
| Library access | Library tab (`/private/var/mobile/Library`) via the `fid=<inode>` route |
| File manipulation | read, write, append, mkdir, recursive delete, copy, move, export |
| Sandbox restriction bypass | Escape tab: before/after probe with the issued extension class |

Every grant is displayed with the evidence that makes it a bypass rather than an
inherited permission: the `lstat`/`access` result *before* the extension is
consumed, the same result *after*, the extension class the daemon issued
(`read-write` / `read`), and the byte length and handle.

## Requirements

- macOS with Xcode 16 or newer (the project uses file-system-synchronized groups).
- A physical iOS device on 15.0 – 27.3 (RC). The simulator has no siriactionsd and
  no app sandbox, so nothing will resolve there.
- A development signing identity. Set your team in *Signing & Capabilities*.

## Build

```
open alborob.xcodeproj
# Select the alborob target → Signing & Capabilities → Team
# Select your device → Run
```

`CFBundleIdentifier` ships as `com.alborob.alborob`; change it if the profile
complains. Deployment target is 15.0.

## Getting an IPA

Two paths, neither of which requires a Mac in your hands.

### GitHub Actions (no Mac needed)

`.github/workflows/build-ipa.yml` builds on a `macos-15` runner with
`CODE_SIGNING_ALLOWED=NO` and uploads `alborob.ipa` as an artifact.

```
cd alborob
git init && git add -A && git commit -m "alborob"
gh repo create alborob --private --source=. --push
gh run watch            # or: Actions tab on github.com
gh run download --name alborob-ipa
```

The artifact is **unsigned**. It installs only after it is signed with a
certificate your device trusts:

- **Sideloadly** or **AltStore** — free Apple ID, 7-day certificate, works fine
  for a personal device.
- `ldid -S alborob.ipa` — only on a jailbroken/rootless device, and only the
  binary is signed, so use it just as a smoke test of the Mach-O.
- **Xcode → Window → Devices and Simulators → Install** on a Mac with a
  development team.

The build needs the app to be a valid ARM64 Mach-O linked against the iOS SDK;
unsigned is fine for all three, since each of them re-signs.

### On a Mac

```
TEAM_ID=ABCDE12345 ./scripts/make-ipa.sh      # signed, installable
UNSIGNED=1         ./scripts/make-ipa.sh      # unsigned, to sign later
```

Output lands at `build/alborob.ipa`. The signed variant uses automatic
provisioning and `-allowProvisioningUpdates`, so the team needs a device
registered or a free personal team selected once in Xcode.

### What was verified here

The project was authored on Windows. There is no `xcodebuild`, Swift compiler,
`clang`, iOS SDK, `codesign`, or `ldid` on this machine, so it has **not** been
compiled. Structure, symbol wiring, file-sync group membership, and brace
balance are checked; expect first-build warnings (deprecated `NavigationView`,
`presentationMode`, `onChange(of:)` single-parameter closures) that Xcode 16
will report but not fail on. If Xcode complains about the project format, open
it once with Xcode 16+, which rewrites `objectVersion` on save.

## Use

1. **Carrier.** Tap *Escape* → *Choose carrier file* and pick any file inside
   **iCloud Drive** or **On My iPhone** in the picker. The app reads the
   `fp:` FileProvider identifier out of that bookmark and keeps its blob and
   domain. One genuine FileProvider bookmark is all the forgery needs — the
   daemon never validates the blob against the provider/item it is paired with.
2. **Connect.** The session card shows whether
   `com.apple.siri.VoiceShortcuts.xpc` answered. `Run full proof` does this
   automatically.
3. **Grant a root.** *App containers*, *Media*, *Library*, or any custom path.
   Results land in *Evidence*.
4. **Browse.** Tabs for Media, Library, and Apps; the Files tab takes an arbitrary
   absolute path. Inside a container you can open files, edit text, create,
   delete, and export a copy into this app's own `Documents/Exports`.
5. **Console** (terminal icon in every tab) shows the engine log: XPC replies,
   tokens, errno values, inode sweeps.

### Library needs an inode

`/private/var/mobile/Library` is not reachable through PhotosFileProvider, so it
uses the `LocalStorage` provider's `fid=<inode>` item namespace. The app resolves
the inode by walking down from the deepest ancestor it already knows; the first
Library access therefore pays for a bootstrap sweep of inode numbers. *Run inode
sweep* on the Escape tab builds the full path→inode map ahead of time and makes
subsequent navigation instant.

## How the escape works

`siriactionsd` vends `com.apple.siri.VoiceShortcuts.xpc` and exports
`-[VCVoiceShortcutManagerAccessWrapper resolveBookmarkData:completion:]`. That
method resolves caller-supplied bookmark data and returns an
`FPSandboxingURLWrapper` — but it never consults
`VCAccessSpecifier.allowFileBookmarksAccess`, unlike every sibling method
(`resolveFilePath:workflowID:completion:` checks it and refuses).

Resolution also validates the bookmark's integrity blob against a path that is
never actually used, so the blob can be kept while the `fp:/<blob>/<provider>/<domain>/<item>`
identifier's provider and item are rewritten. `RebuildWithKey` in
`AlborobShim.m` re-serialises the bookmark container with the replaced record,
preserving the header and TOC chain.

Two providers turn that into real reach:

- **`com.apple.mobileslideshow.PhotosFileProvider`** with a relative item of
  `../../../../<path under Containers>` or `../../../../../Media`. The provider
  walks out of its own tree into `/private/var/mobile/Containers` and
  `/private/var/mobile/Media`; only its sandbox grants limit the result.
- **`com.apple.FileProvider.LocalStorage`** with `fid=<inode>`. `fsgetpath()`
  maps paths to inodes and back, so any path on the data volume can be named,
  including ones the sandbox hides from `lstat`.

The daemon issues a `com.apple.app-sandbox.read-write` extension for the resolved
path; `sandbox_extension_consume()` applies it to this process, and every later
`open()`/`mkdir()`/`unlink()` against that subtree just works.

## Layout

```
alborob/
  AlborobShim.h/.m      escape engine, bookmark serialiser, fs + container APIs
  Bridging-Header.h
  Engine.swift          Swift surface, models, off-main dispatch, console store
  ContentView.swift     tabs, path constants, Files tab
  Views/
    EscapeView.swift    session, carrier, routed grants, evidence
    ContainersView.swift app / group / extension container survey
    FileBrowserView.swift directory listing, create, delete
    FileDetailView.swift text editor, hex view, save, export
    Components.swift    console sheet, proof card, share sheet
```

## Limits worth knowing

- Extensions are process-scoped: a relaunch or reboot drops every grant, and the
  app re-acquires them on demand.
- Keychain, TCC-protected data, and live Health data are not reachable this way.
- Writes into another app's container are real writes. That app may cache, crash,
  or overwrite; keep the delete and edit actions away from anything you care
  about.
- `bookmarkDataWithOptions:` needs a path this process can `lstat`, so the caller-
  bookmark route only helps for paths already visible; the two provider routes do
  not have that constraint.
- Nothing here escalates to kernel, root, or persistence. It is a sandbox escape.

## License

GPL-3.0-or-later. Derived from **hotd0g** by Simon Münch (lostfnm), Copyright (C)
2026, and carries the same license. The escape mechanism, bookmark container
handling, and provider probing originate there; alborob adds the write path,
container survey, inode map caching, and the app around it.
=======
sandbox escape for iOS 15.0 to 27.3 (RC)
>>>>>>> 0becd9ad235305fade328b0db4a41326d1b92d89
