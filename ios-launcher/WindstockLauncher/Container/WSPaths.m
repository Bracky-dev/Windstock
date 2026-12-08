#import "WSPaths.h"
#import "WSContainer.h"

@implementation WSPaths

+ (NSString *)realHome {
    const char *h = WSContainerRealHome();
    return h ? @(h) : NSHomeDirectory();
}

+ (NSString *)launcherRoot {
    return [[self.realHome stringByAppendingPathComponent:@"Documents"]
            stringByAppendingPathComponent:@"Windstock"];
}

+ (NSString *)modsConfigFile {
    return [self.launcherRoot stringByAppendingPathComponent:@"mods.json"];
}

+ (NSString *)launcherPrefsFile {
    return [self.launcherRoot stringByAppendingPathComponent:@"launcher.json"];
}

+ (NSString *)logsDir {
    return [self.launcherRoot stringByAppendingPathComponent:@"logs"];
}

+ (NSString *)serverDataDir {
    // 0.71 is a different fork with its own players.json / settings.json: never
    // share a data folder with 0.35. (World packs are linked in by the Swift side.)
    return [self.launcherRoot stringByAppendingPathComponent:
            [[self activeGame] isEqualToString:@"071"] ? @"server071" : @"server"];
}

+ (BOOL)isFullEdition {
    static BOOL full;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *info = [NSBundle bundleWithPath:self.hostBundlePath].infoDictionary;
        full = [info[@"WSEdition"] isEqual:@"full"];
    });
    return full;
}

+ (NSString *)activeGameFile {
    return [self.launcherRoot stringByAppendingPathComponent:@"active_game.txt"];
}

+ (NSString *)activeGame {
    if (!self.isFullEdition) return @"035";
    NSString *s = [[NSString stringWithContentsOfFile:[self activeGameFile]
                                             encoding:NSUTF8StringEncoding error:nil]
                   stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return [s isEqualToString:@"071"] ? @"071" : @"035";
}

+ (void)setActiveGame:(NSString *)game {
    [self ensureDirectory:self.launcherRoot error:nil];
    [([game isEqualToString:@"071"] ? @"071" : @"035")
        writeToFile:[self activeGameFile] atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

+ (NSString *)serversDir {
    return [self.launcherRoot stringByAppendingPathComponent:@"servers"];
}

+ (NSString *)packDirForGame:(NSString *)game {
    return [self.serversDir stringByAppendingPathComponent:game];
}

/// 0.35's server ships inside the app again (PythonServer/), never downloaded.
+ (nullable NSString *)bundledServerDir {
    NSString *d = [self.hostBundlePath stringByAppendingPathComponent:@"PythonServer"];
    return [NSFileManager.defaultManager fileExistsAtPath:
            [d stringByAppendingPathComponent:@"server.py"]] ? d : nil;
}

+ (BOOL)packInstalledForGame:(NSString *)game {
    if ([game isEqualToString:@"035"] && self.bundledServerDir) return YES;
    return [NSFileManager.defaultManager fileExistsAtPath:
            [[self packDirForGame:game] stringByAppendingPathComponent:@"server.py"]];
}

+ (NSString *)containerForProfile:(NSString *)profile {
    NSString *base = [[self.realHome stringByAppendingPathComponent:@"Documents"]
                      stringByAppendingPathComponent:@"Containers"];
    // The 0.67 client and the 0.35 client must never share a home: different
    // Unity versions, different PlayerPrefs, different caches.
    NSString *name = profile.length ? profile : @"default";
    if ([[self activeGame] isEqualToString:@"071"]) name = [name stringByAppendingString:@"-071"];
    return [base stringByAppendingPathComponent:name];
}

+ (BOOL)ensureDirectory:(NSString *)path error:(NSError **)error {
    return [NSFileManager.defaultManager createDirectoryAtPath:path
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:error];
}

+ (BOOL)prepareContainer:(NSString *)container error:(NSError **)error {
    NSArray<NSString *> *subdirs = @[
        @"Documents", @"tmp", @"Library", @"Library/Caches",
        @"Library/Preferences", @"Library/Application Support",
        @"Library/SplashBoard",
    ];
    for (NSString *sub in subdirs) {
        NSString *p = [container stringByAppendingPathComponent:sub];
        if (![self ensureDirectory:p error:error]) return NO;
    }
    return YES;
}

/// The launcher's own bundle, captured in main() -- NSBundle.mainBundle is
/// swizzled to the guest once the game boots, so it cannot be used here.
+ (NSString *)hostBundlePath {
    const char *p = WSContainerRealBundlePath();
    return p ? @(p) : NSBundle.mainBundle.bundlePath;
}

+ (NSString *)frameworksDir {
    return [self.hostBundlePath stringByAppendingPathComponent:@"Frameworks"];
}

+ (nullable NSString *)guestBundlePath {
    NSString *guestDir = [self.hostBundlePath stringByAppendingPathComponent:@"Guest"];
    if (self.isFullEdition) {
        // Two games side by side: Guest/game (0.35) and Guest/game067 (0.71's client).
        NSString *dir = [guestDir stringByAppendingPathComponent:
                         [[self activeGame] isEqualToString:@"071"] ? @"game067" : @"game"];
        return [NSFileManager.defaultManager fileExistsAtPath:
                [dir stringByAppendingPathComponent:@"Info.plist"]] ? dir : nil;
    }
    NSArray<NSString *> *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:guestDir error:nil];
    for (NSString *name in names) {
        // Guest/game (any folder holding the game's Info.plist). Not a .app:
        // sideloaders reject a nested .app whose executable is missing.
        NSString *dir = [guestDir stringByAppendingPathComponent:name];
        if ([NSFileManager.defaultManager fileExistsAtPath:
                [dir stringByAppendingPathComponent:@"Info.plist"]]) {
            return dir;
        }
    }
    return nil;
}

+ (nullable NSString *)guestExecutablePath {
    // Frameworks/pokemongo.framework/pokemongo -- a framework because that is
    // what a sideload signer signs, and named exactly "pokemongo" because the
    // tweak finds the game by a path ending in "/pokemongo".
    NSString *fw = [[self activeGame] isEqualToString:@"071"] ? @"pokemongo067.framework"
                                                              : @"pokemongo.framework";
    NSString *p = [[self.frameworksDir stringByAppendingPathComponent:fw]
                   stringByAppendingPathComponent:@"pokemongo"];
    return [NSFileManager.defaultManager fileExistsAtPath:p] ? p : nil;
}

+ (nullable NSString *)tweakPath {
    // The mods tweak is built for 0.35's offsets. The 0.67 client gets WSTrust
    // instead (accept the server's certificate, past NiaNet's pinning).
    NSString *p = [self.frameworksDir stringByAppendingPathComponent:
                   [[self activeGame] isEqualToString:@"071"] ? @"WSTrust.dylib" : @"windstock.dylib"];
    return [NSFileManager.defaultManager fileExistsAtPath:p] ? p : nil;
}

+ (nullable NSString *)gpsTweakPath {
    NSString *p = [self.frameworksDir stringByAppendingPathComponent:@"windstockgps.dylib"];
    return [NSFileManager.defaultManager fileExistsAtPath:p] ? p : nil;
}

+ (NSString *)pythonServerDir {
    if (self.isFullEdition) {
        // The downloaded pack for the active game, else the small core the bundle
        // carries (ws_boot + the Windstock Online tunnel), so Online works before
        // anything is downloaded.
        NSString *game = [self activeGame];
        if ([game isEqualToString:@"035"] && self.bundledServerDir) return self.bundledServerDir;
        if ([self packInstalledForGame:game]) return [self packDirForGame:game];
        return [self.hostBundlePath stringByAppendingPathComponent:@"PythonCore"];
    }
    return [self.hostBundlePath stringByAppendingPathComponent:@"PythonServer"];
}

+ (NSString *)pythonStdlibDir {
    return [self.hostBundlePath stringByAppendingPathComponent:@"python-stdlib"];
}

@end
