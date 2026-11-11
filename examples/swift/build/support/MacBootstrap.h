/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this
 * file, You can obtain one at http://mozilla.org/MPL/2.0/. */

#ifndef GeckoView_MacBootstrap_h
#define GeckoView_MacBootstrap_h

/* This header needs to stay valid Objective-C (not Objective-C++) when
 * built independently because it is used for Swift bridging too. */
#import "GeckoViewSwiftSupport.h"

MOZ_BEGIN_EXTERN_C

/* Starts Gecko on the calling (main) thread and runs the application event
 * loop; returns only when Gecko quits. The host bundle must contain XUL and
 * the Gecko resources (application.ini) laid out as in a Firefox .app. */
MOZ_EXPORT int MainProcessInit(int aArgc, char** aArgv,
                               id<SwiftGeckoViewRuntime> aRuntime);

MOZ_END_EXTERN_C

#endif /* GeckoView_MacBootstrap_h */
