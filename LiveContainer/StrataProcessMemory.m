#import "StrataProcessMemory.h"
#import <os/proc.h>
#import <mach/mach.h>
#import <Security/Security.h>
#import <unistd.h>
#import <sys/sysctl.h>
#import <TargetConditionals.h>

#if !TARGET_OS_OSX
extern void *SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(void *task, CFStringRef key, CFErrorRef *error);
#endif

// Capture the real process identity before the guest runtime replaces bundle/home metadata.
// Samples contain no pairing data, account identifiers, paths, or game contents.
void StrataStartProcessMemoryDiagnostics(NSString *group, NSString *guestName, NSString *executionMode) {
    NSURL *root = group.length ? [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group] : nil;
    if (!root) return;
    NSURL *directory = [root URLByAppendingPathComponent:@"Library/StrataDiagnostics" isDirectory:YES];
    if (![NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil]) return;
    void *task = SecTaskCreateFromSelf(NULL);
    CFTypeRef value = task ? SecTaskCopyValueForEntitlement(task, CFSTR("com.apple.developer.kernel.increased-memory-limit"), NULL) : NULL;
    BOOL increased = value && CFEqual(value, kCFBooleanTrue);
    if (value) CFRelease(value);
    if (task) CFRelease(task);
    const pid_t pid = getpid();
    NSString *name = guestName.lastPathComponent ?: @"Guest";
    NSURL *latest = [directory URLByAppendingPathComponent:@"guest-memory.json"];
    NSURL *byPID = [directory URLByAppendingPathComponent:[NSString stringWithFormat:@"%d-memory.json", pid]];
    NSTimeInterval startedAt = NSDate.date.timeIntervalSince1970;
    void (^sample)(void) = ^{
        @autoreleasepool {
            task_vm_info_data_t vm = {0};
            mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
            BOOL hasFootprint = task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm, &count) == KERN_SUCCESS;
#if TARGET_OS_OSX
            uint64_t available = 0; // iOS headroom API is unavailable on native macOS.
#else
            uint64_t available = os_proc_available_memory();
#endif
            struct kinfo_proc process = {0}; size_t processSize = sizeof(process); int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid};
            BOOL attached = sysctl(mib, 4, &process, &processSize, NULL, 0) == 0 && (process.kp_proc.p_flag & P_TRACED);
            NSMutableDictionary *record = [@{@"schema":@1, @"pid":@(pid), @"guest":name, @"executionMode":executionMode ?: @"unknown",
                @"startedAt":@(startedAt), @"sampledAt":@(NSDate.date.timeIntervalSince1970),
                @"increasedMemoryEntitlement":@(increased), @"debuggerAttached":@(attached), @"availableBytes":@(available),
                @"availableReported":@(available > 0), @"footprintReported":@(hasFootprint)} mutableCopy];
            if (hasFootprint) record[@"footprintBytes"] = @(vm.phys_footprint);
            NSData *json = [NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingPrettyPrinted error:nil];
            [json writeToURL:byPID options:NSDataWritingAtomic error:nil];
            [json writeToURL:latest options:NSDataWritingAtomic error:nil];
        }
    };
    sample();
    static dispatch_source_t timer;
    if (timer) dispatch_source_cancel(timer);
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC), 5 * NSEC_PER_SEC, NSEC_PER_SEC);
    dispatch_source_set_event_handler(timer, sample);
    dispatch_resume(timer);
}

// What holds this process's memory, from its own regions. An app can look only inside itself.
// Tag numbers are VM_MEMORY_* in xnu's osfmk/mach/vm_statistics.h.
static NSString *StrataMemoryKind(unsigned tag, BOOL file, BOOL runs) {
    if (file) return @"files";
    if (tag == 64 || tag == 65 || (runs && (tag == 0 || tag >= 240))) return @"jit";
    if (tag == 21 || tag == 88 || tag == 100 || tag == 42 || tag == 51 || tag == 52 || (tag >= 54 && tag <= 58) || tag == 66 || tag == 68 || tag == 70 || tag == 76 || tag == 77 || tag == 103) return @"graphics";
    if (tag >= 1 && tag <= 13) return @"heap";
    if (tag == 0 || tag >= 240) return @"blocks";
    if (tag == 63) return @"scripts";
    if (tag == 90) return @"audio";
    if (tag == 30 || tag == 31) return @"stacks";
    return @"system";
}
/// Bytes of each kind that count against the limit: written to, in memory or compressed.
static NSDictionary *StrataMemoryParts(void) {
    NSMutableDictionary<NSString *, NSNumber *> *parts = [NSMutableDictionary dictionary];
    vm_address_t address = 0; vm_size_t size = 0; natural_t depth = 0;
    uint64_t compressed = 0;
    // A game has a few thousand regions; the limit only guards against going round for ever.
    for (int seen = 0; seen < 60000; seen++) {
        struct vm_region_submap_info_64 info; mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
        if (vm_region_recurse_64(mach_task_self(), &address, &size, &depth, (vm_region_recurse_info_t)&info, &count) != KERN_SUCCESS) break;
        if (info.is_submap) { depth++; continue; }
        uint64_t bytes = ((uint64_t)info.pages_dirtied + info.pages_swapped_out) * vm_page_size;
        compressed += (uint64_t)info.pages_swapped_out * vm_page_size;
        if (bytes) {
            NSString *kind = StrataMemoryKind(info.user_tag, info.external_pager != 0, (info.protection & VM_PROT_EXECUTE) != 0);
            parts[kind] = @(parts[kind].unsignedLongLongValue + bytes);
        }
        address += size;
    }
    parts[@"compressed"] = @(compressed);
    return parts;
}

// Live memory overlay: every Strata process (Strata, apps in their own process, helper/donor processes)
// writes its footprint and limit once a second while the overlay is enabled.
void StrataStartMemoryOverlaySampler(NSString *group, NSString *role, NSString *name) {
    static dispatch_source_t timer;
    static NSString *currentRole, *currentName;
    static NSUserDefaults *settings;
    static NSURL *file;
    @synchronized ([NSProcessInfo class]) { currentRole = [role copy]; currentName = [name copy]; }
    if (timer || !group) return;
    NSURL *root = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:group];
    if (!root) return;
    NSURL *directory = [root URLByAppendingPathComponent:@"Library/StrataDiagnostics/Live" isDirectory:YES];
    file = [directory URLByAppendingPathComponent:[NSString stringWithFormat:@"proc-%d.json", getpid()]];
    settings = [[NSUserDefaults alloc] initWithSuiteName:group];
    timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 5);
    dispatch_source_set_event_handler(timer, ^{
        if (![settings boolForKey:@"StrataMemoryOverlay"]) { [NSFileManager.defaultManager removeItemAtURL:file error:nil]; return; }
        task_vm_info_data_t vm = {0};
        mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
        if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm, &count) != KERN_SUCCESS) return;
        NSString *r, *n;
        @synchronized ([NSProcessInfo class]) { r = currentRole ?: @"process"; n = currentName ?: @""; }
        NSMutableDictionary *sample = [@{@"pid": @(getpid()), @"role": r, @"name": n, @"footprint": @(vm.phys_footprint),
                                         @"available": @(os_proc_available_memory()), @"time": @(NSDate.date.timeIntervalSince1970)} mutableCopy];
        // Walking every region costs a little, so only when asked for, and every third second.
        static NSDictionary *parts; static int turn;
        if (![settings boolForKey:@"StrataMemoryOverlayDetail"]) parts = nil;
        else if (turn++ % 3 == 0 || !parts) parts = StrataMemoryParts();
        if (parts) sample[@"parts"] = parts;
        [NSFileManager.defaultManager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil];
        [[NSJSONSerialization dataWithJSONObject:sample options:0 error:nil] writeToURL:file atomically:YES];
    });
    dispatch_resume(timer);
}
