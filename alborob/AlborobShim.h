//
//  AlborobShim.h
//  alborob
//
//  Sandbox escape engine for iOS 15.0 - 27.3 (RC).
//
//  Derived from hotd0g by Simon Muench (lostfnm), GPL-3.0.
//

/*
     alborob - sandbox escape toolkit for iOS 15.0 - 27.3 (RC).

     Derived from hotd0g, Copyright (C) 2026 Simon Muench (lostfnm).

     This program is free software: you can redistribute it and/or modify
     it under the terms of the GNU General Public License as published by
     the Free Software Foundation, either version 3 of the License, or
     (at your option) any later version.

     This program is distributed in the hope that it will be useful,
     but WITHOUT ANY WARRANTY; without even the implied warranty of
     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
     GNU General Public License for more details.

     You should have received a copy of the GNU General Public License
     along with this program.  If not, see <https://www.gnu.org/licenses/>.
*/

#ifndef AlborobShim_h
#define AlborobShim_h

#import <Foundation/Foundation.h>

/// Console sink. Called from the shim's worker threads; hop to main in the caller.
void ar_set_logger(void (^log)(NSString *line));

#pragma mark - identity / session

/// Device and process identity, plus our own container path.
NSDictionary *ar_identity(void);

/// Open the VoiceShortcuts XPC connection. Blocking (up to 8s). Idempotent.
NSDictionary *ar_connect(void);

#pragma mark - carrier

/// State of the FileProvider carrier bookmark (blob / provider / domain).
NSDictionary *ar_carrier_state(void);

/// Build + install a carrier from a URL the user handed us (document picker).
NSDictionary *ar_set_carrier_url(NSURL *url);

/// Install a carrier from raw bookmark bytes.
NSDictionary *ar_set_carrier_bookmark(NSData *bookmark);

/// Graft an `fp:/<blob>/<provider>/<domain>/<item>` identifier onto the installed
/// bookmark container. Use when the picked file carries no FileProvider record.
NSDictionary *ar_set_carrier_identifier(NSString *identifier);

#pragma mark - filesystem primitives

NSDictionary *ar_status(NSString *path);
NSDictionary *ar_list(NSString *path);
NSDictionary *ar_read(NSString *path, unsigned long long offset, unsigned long long maxBytes);

/// Write `data`. `append` seeks to EOF, `createParents` builds the directory chain.
NSDictionary *ar_write(NSString *path, NSData *data, BOOL append, BOOL createParents);

/// Single-level mkdir.
NSDictionary *ar_mkdir(NSString *path);

/// Recursive remove (file, symlink or directory tree).
NSDictionary *ar_remove(NSString *path);

/// Move / copy, recursively for directories. Parent of `to` must exist.
NSDictionary *ar_move(NSString *from, NSString *to);
NSDictionary *ar_copy(NSString *from, NSString *to);

#pragma mark - the escape

/// Auto-routed grant: Media/Containers -> PhotosFileProvider, Library -> LocalStorage fid=,
/// everything else -> caller bookmark. Returns before/after proof.
NSDictionary *ar_unlock(NSString *path);

/// PhotosFileProvider relative-traversal route (Media + Containers subtrees).
NSDictionary *ar_photos_grant(NSString *path);

/// LocalStorage `fid=<inode>` route (reaches /private/var/mobile/Library).
NSDictionary *ar_fid_grant(NSString *path);

#pragma mark - survey

/// Grant `root`, then enumerate its containers with their bundle identifiers.
/// root: /private/var/mobile/Containers/Data/Application
///       /private/var/mobile/Containers/Shared/AppGroup
///       /private/var/mobile/Containers/Data/PluginKitPlugin
NSDictionary *ar_scan_containers(NSString *root);

/// fsgetpath inode walk. Builds the path -> inode map the fid= route needs.
NSDictionary *ar_inode_sweep(unsigned long long maxInodes, double seconds);

/// Summary of the last sweep without re-running it.
NSDictionary *ar_sweep_state(void);

#endif /* AlborobShim_h */
