// @copyright André Trettin

#if canImport(Testing)
import Darwin

/// Whether this test process runs with the Thread Sanitizer. Its stack frames are much larger than
/// the usual ones, so a test that recurses as deep as the app allows overflows the 512 KB stack of a
/// test thread and takes the process with it.
let isThreadSanitizerActive: Bool = {
    // `RTLD_DEFAULT`, which Swift does not import.
    dlsym(UnsafeMutableRawPointer(bitPattern: -2), "__tsan_init") != nil
}()
#endif
