// macOS has no os_proc_available_memory, so the check supplies a fixed value.
#import <os/proc.h>
#import <stddef.h>
static inline size_t StrataTestAvailableMemory(void) { return 1024 * 1024 * 1024; }
#define os_proc_available_memory StrataTestAvailableMemory
