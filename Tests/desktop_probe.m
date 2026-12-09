// Test only: read the WindowServer's actual placement. Search's restoration
// code does not call these functions.
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <dlfcn.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        void *sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
        int (*connection)(void) = dlsym(sky, "SLSMainConnectionID");
        CFArrayRef (*displays)(int) = dlsym(sky, "SLSCopyManagedDisplaySpaces");
        CFArrayRef (*spaces)(int, int, CFArrayRef) = dlsym(sky, "SLSCopySpacesForWindows");
        if (!connection || !displays || !spaces) return 2;

        int cid = connection();
        if (argc == 1) {
            NSArray *monitors = CFBridgingRelease(displays(cid));
            NSData *json = [NSJSONSerialization dataWithJSONObject:monitors options:0 error:nil];
            fwrite(json.bytes, 1, json.length, stdout);
            return json ? 0 : 2;
        }
        if (argc != 3) return 2;
        CGWindowID number = (CGWindowID)strtoul(argv[1], NULL, 10);
        int owner = atoi(argv[2]);
        NSArray *info = CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionIncludingWindow, number));
        if (number == 0 || owner <= 0 || [info.firstObject[(__bridge NSString *)kCGWindowOwnerPID] intValue] != owner) {
            fputs("Expected the window to belong to the isolated probe\n", stderr);
            return 2;
        }
        NSArray *windows = @[@(number)];
        NSArray *membership = CFBridgingRelease(spaces(cid, 7, (__bridge CFArrayRef)windows));
        NSData *json = [NSJSONSerialization dataWithJSONObject:membership options:0 error:nil];
        fwrite(json.bytes, 1, json.length, stdout);
        return json ? 0 : 2;
    }
}
