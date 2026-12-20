//
//  Hotd0gShim.h
//  hotd0g
//
//  Created by Simon Münch on 7/24/26.
//

/*
     hotd0g - A sandbox escape for iOS 15.0 - 27.3 (RC).
     Copyright (C) 2026 Simon Münch (lostfnm)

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

#ifndef Hotd0gShim_h
#define Hotd0gShim_h

#import <Foundation/Foundation.h>

void hd_set_logger(void (^log)(NSString *line));

NSDictionary *hd_connect(void);
NSDictionary *hd_carrier_status(void); // source name and whether a carrier with fpid is ready
NSDictionary *hd_prepare_carrier(void); // run carrier discovery now and return its status
NSDictionary *hd_clear_carrier(void);    // forget the cached carrier bookmark and force re-discovery
NSDictionary *hd_set_carrier_bookmark(NSData *bookmark); // validate and adopt a user-picked carrier bookmark
NSDictionary *hd_grant(NSString *path);         // resolve a user-space bookmark and consume its scope
int hd_release_grant(int64_t handle);            // 0 on success or when there is no handle

// SwissKnife-compatible Library/Caches route: keep a Mobile Documents grant alive,
// then grant /private/var/mobile/Library, then verify the cache target.
NSDictionary *hd_grant_library_route(NSString *path);

NSDictionary *hd_status(NSString *path);
NSDictionary *hd_list(NSString *path);
NSDictionary *hd_read(NSString *path, unsigned long long offset, unsigned long long maxBytes);

NSDictionary *hd_identity(void);
NSDictionary *hd_inode_sweep(unsigned long long maxInodes, double seconds);

// Reads bundle identifiers for data containers. Paths are hints from the inode sweep;
// the function also lists /private/var/mobile/Containers/Data/Application when possible.
// Each row has path, uuid, identifier, source and detail.
NSArray<NSDictionary *> *hd_container_identities(NSArray<NSString *> *hintPaths);
BOOL hd_open_posterboard(void);

NSDictionary *hd_fid_grant(NSString *path);     // LocalStorage route, fid=<inode>
NSDictionary *hd_photos_grant(NSString *path);  // PhotosFileProvider route, relative traversal
NSDictionary *hd_photos_traversal(NSString *item, NSString *expectedPath); // explicit item variant

// Tries kill(killall), launchctl kickstart and a Darwin notification in that order.
NSDictionary *hd_respring(void);

#endif /* Hotd0gShim_h */
