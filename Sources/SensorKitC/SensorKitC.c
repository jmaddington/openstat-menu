// SensorKitC.c — private-API temperature bridge (IOHID + AppleSMC). See SensorKitC.h.
//
// AIDEV-NOTE: OS-SEN-C-IMPL; every CoreFoundation / IOKit object created here is released on
// EVERY return path. The private symbols below are undeclared in public SDK headers — hand-declared
// per docs/sensors-gpu.md §1a/§1b. They link out of IOKit.framework at load time; an OS update that
// drops them would fail to launch (accepted risk for this class of app — ship unsandboxed).

#include "SensorKitC.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <string.h>

// ---------------------------------------------------------------------------
// IOHID event-system client (private). Symbols exist in IOKit.framework but not in any public
// header, so we declare the ones we use. Only the temperature usage page/usage is matched.
// ---------------------------------------------------------------------------

typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEvent *IOHIDEventRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef match);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef key);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type,
                                                 int32_t options, int64_t timestamp);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

#define kIOHIDEventTypeTemperature 15
#define IOHIDEventFieldTemperature (kIOHIDEventTypeTemperature << 16)

static CFDictionaryRef sk_make_usage_match(int page, int usage) {
    CFNumberRef p = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef u = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    if (!p || !u) {
        if (p) CFRelease(p);
        if (u) CFRelease(u);
        return NULL;
    }
    const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
    const void *vals[] = { p, u };
    CFDictionaryRef d = CFDictionaryCreate(kCFAllocatorDefault, keys, vals, 2,
                                           &kCFTypeDictionaryKeyCallBacks,
                                           &kCFTypeDictionaryValueCallBacks);
    CFRelease(p);
    CFRelease(u);
    return d;
}

int sk_hid_copy_temperatures(SKHIDReading *out, int cap) {
    if (!out || cap <= 0) return 0;

    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (!client) return -1;

    int written = 0;
    CFDictionaryRef match = sk_make_usage_match(0xff00, 5); // temperature
    if (match) {
        IOHIDEventSystemClientSetMatching(client, match);
        CFRelease(match);

        CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
        if (services) {
            CFIndex n = CFArrayGetCount(services);
            for (CFIndex i = 0; i < n && written < cap; i++) {
                IOHIDServiceClientRef svc =
                    (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
                if (!svc) continue;

                IOHIDEventRef ev = IOHIDServiceClientCopyEvent(svc, kIOHIDEventTypeTemperature, 0, 0);
                if (!ev) continue; // sensor exposes no current temperature event — skip
                double celsius = IOHIDEventGetFloatValue(ev, IOHIDEventFieldTemperature);
                CFRelease(ev);

                SKHIDReading r;
                memset(&r, 0, sizeof(r));
                r.celsius = celsius;
                CFStringRef name = (CFStringRef)IOHIDServiceClientCopyProperty(svc, CFSTR("Product"));
                if (name) {
                    CFStringGetCString(name, r.name, sizeof(r.name), kCFStringEncodingUTF8);
                    CFRelease(name);
                }
                out[written++] = r;
            }
            CFRelease(services);
        }
    }

    CFRelease(client);
    return written;
}

// ---------------------------------------------------------------------------
// AppleSMC user client. Struct layout must match the kernel's SMCParamStruct exactly (from
// beltex/SMCKit + exelban/stats). Read = two-call dance: kSMCGetKeyInfo then kSMCReadKey.
// ---------------------------------------------------------------------------

typedef struct {
    unsigned char  major;
    unsigned char  minor;
    unsigned char  build;
    unsigned char  reserved;
    unsigned short release;
} SMCVersion;

typedef struct {
    uint16_t version;
    uint16_t length;
    uint32_t cpuPLimit;
    uint32_t gpuPLimit;
    uint32_t memPLimit;
} SMCPLimitData;

typedef struct {
    uint32_t dataSize;
    uint32_t dataType;
    uint8_t  dataAttributes;
} SMCKeyInfoData;

typedef struct {
    uint32_t       key;
    SMCVersion     vers;
    SMCPLimitData  pLimitData;
    SMCKeyInfoData keyInfo;
    uint8_t        result;
    uint8_t        status;
    uint8_t        data8;
    uint32_t       data32;
    uint8_t        bytes[32];
} SMCParamStruct;

enum {
    KERNEL_INDEX_SMC     = 2,
    kSMCReadKey          = 5,
    kSMCGetKeyFromIndex  = 8,
    kSMCGetKeyInfo       = 9,
};

static uint32_t sk_str_to_key(const char *s) {
    return ((uint32_t)(unsigned char)s[0] << 24) | ((uint32_t)(unsigned char)s[1] << 16) |
           ((uint32_t)(unsigned char)s[2] << 8) | (uint32_t)(unsigned char)s[3];
}

static kern_return_t sk_smc_call(uint32_t conn, SMCParamStruct *in, SMCParamStruct *out) {
    size_t outSize = sizeof(SMCParamStruct);
    return IOConnectCallStructMethod((io_connect_t)conn, KERNEL_INDEX_SMC,
                                     in, sizeof(SMCParamStruct), out, &outSize);
}

uint32_t sk_smc_open(void) {
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault,
                                                   IOServiceMatching("AppleSMC"));
    if (!svc) return 0;
    io_connect_t conn = 0;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &conn);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS) return 0;
    return (uint32_t)conn;
}

void sk_smc_close(uint32_t conn) {
    if (conn) IOServiceClose((io_connect_t)conn);
}

int sk_smc_copy_temp_keys(uint32_t conn, SKSMCKeyDesc *out, int cap) {
    if (!conn || !out || cap <= 0) return -1;

    // #KEY = total key count.
    SMCParamStruct in, res;
    memset(&in, 0, sizeof(in));
    memset(&res, 0, sizeof(res));
    in.key = sk_str_to_key("#KEY");
    in.data8 = kSMCReadKey;
    in.keyInfo.dataSize = 4;
    if (sk_smc_call(conn, &in, &res) != KERN_SUCCESS) return -1;
    uint32_t count = ((uint32_t)res.bytes[0] << 24) | ((uint32_t)res.bytes[1] << 16) |
                     ((uint32_t)res.bytes[2] << 8) | (uint32_t)res.bytes[3];

    int written = 0;
    for (uint32_t i = 0; i < count && written < cap; i++) {
        // Key name at index i.
        memset(&in, 0, sizeof(in));
        memset(&res, 0, sizeof(res));
        in.data8 = kSMCGetKeyFromIndex;
        in.data32 = i;
        if (sk_smc_call(conn, &in, &res) != KERN_SUCCESS) continue;
        uint32_t key = res.key;
        if (((key >> 24) & 0xff) != (uint32_t)'T') continue; // temperature keys only

        // Learn its data type + size.
        memset(&in, 0, sizeof(in));
        memset(&res, 0, sizeof(res));
        in.key = key;
        in.data8 = kSMCGetKeyInfo;
        if (sk_smc_call(conn, &in, &res) != KERN_SUCCESS) continue;

        out[written].key = key;
        out[written].type = res.keyInfo.dataType;
        out[written].size = res.keyInfo.dataSize;
        written++;
    }
    return written;
}

int sk_smc_read_value(uint32_t conn, uint32_t key, uint32_t type, uint32_t size, uint8_t out[32]) {
    if (!conn || !out || size == 0 || size > 32) return 0;
    SMCParamStruct in, res;
    memset(&in, 0, sizeof(in));
    memset(&res, 0, sizeof(res));
    in.key = key;
    in.data8 = kSMCReadKey;
    in.keyInfo.dataSize = size;
    in.keyInfo.dataType = type;
    // AIDEV-NOTE: OS-SEN-SMC-READ; gate on KERN_SUCCESS only (matches the verified probe). We do NOT
    // gate on res.result — some valid flt keys return a non-zero status byte yet correct bytes; the
    // Swift plausibility filter (10..110 C) discards anything genuinely garbage.
    if (sk_smc_call(conn, &in, &res) != KERN_SUCCESS) return 0;
    memcpy(out, res.bytes, size);
    return (int)size;
}
