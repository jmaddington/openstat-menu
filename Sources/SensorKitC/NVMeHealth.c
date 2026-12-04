// NVMe SMART health log via the NVMeSMARTLib IOCFPlugIn. No root needed.
//
// AIDEV-NOTE: OS-NVME-C; the plug-in interface is undeclared in the public SDK. The UUIDs and the
// vtable layout (IUnknown, version, revision, SMARTReadData first) match smartmontools' os_darwin.
// Only SMARTReadData is called, so later vtable slots are deliberately not declared. Every IOKit /
// CF object is released here; Swift sees plain C structs. Decode of the 512-byte log is done here
// because the layout is fixed by the NVMe spec (log page 02h), little-endian like the host.
#include "SensorKitC.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <string.h>

#define kSKNVMeSMARTTypeID CFUUIDGetConstantUUIDWithBytes(NULL, \
    0xAA, 0x0F, 0xA6, 0xF9, 0xC2, 0xD6, 0x45, 0x7F, 0xB1, 0x0B, 0x59, 0xA1, 0x32, 0x53, 0x29, 0x2F)
#define kSKNVMeSMARTInterfaceID CFUUIDGetConstantUUIDWithBytes(NULL, \
    0xCC, 0xD1, 0xDB, 0x19, 0xFD, 0x9A, 0x4D, 0xAF, 0xBF, 0x95, 0x12, 0x45, 0x4B, 0x23, 0x0A, 0xB6)

typedef struct {
    IUNKNOWN_C_GUTS;
    UInt16 version;
    UInt16 revision;
    IOReturn (*SMARTReadData)(void *interface, void *smartLog512);
} SKNVMeSMARTInterface;

static uint64_t le64(const unsigned char *p) {
    uint64_t v;
    memcpy(&v, p, sizeof v);
    return v;
}

static void copy_name(io_service_t service, char *out, size_t cap) {
    out[0] = '\0';
    CFTypeRef chars = IORegistryEntryCreateCFProperty(service, CFSTR("Device Characteristics"), kCFAllocatorDefault, 0);
    if (!chars) return;
    if (CFGetTypeID(chars) == CFDictionaryGetTypeID()) {
        CFTypeRef name = CFDictionaryGetValue((CFDictionaryRef)chars, CFSTR("Product Name"));
        if (name && CFGetTypeID(name) == CFStringGetTypeID()) {
            if (!CFStringGetCString((CFStringRef)name, out, (CFIndex)cap, kCFStringEncodingUTF8)) out[0] = '\0';
        }
    }
    CFRelease(chars);
}

int sk_nvme_copy_health(SKNVMeHealth *out, int cap) {
    if (!out || cap <= 0) return 0;
    CFMutableDictionaryRef match = IOServiceMatching("IOService");
    if (!match) return -1;
    CFMutableDictionaryRef props = CFDictionaryCreateMutable(kCFAllocatorDefault, 1,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (!props) { CFRelease(match); return -1; }
    CFDictionarySetValue(props, CFSTR("NVMe SMART Capable"), kCFBooleanTrue);
    CFDictionarySetValue(match, CFSTR(kIOPropertyMatchKey), props);
    CFRelease(props);

    io_iterator_t it = 0;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, match, &it) != KERN_SUCCESS) return -1;  // consumes match

    int n = 0;
    io_service_t service;
    while (n < cap && (service = IOIteratorNext(it)) != 0) {
        IOCFPlugInInterface **plugin = NULL;
        SInt32 score = 0;
        if (IOCreatePlugInInterfaceForService(service, kSKNVMeSMARTTypeID, kIOCFPlugInInterfaceID,
                                              &plugin, &score) == KERN_SUCCESS && plugin) {
            SKNVMeSMARTInterface **smart = NULL;
            (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kSKNVMeSMARTInterfaceID), (LPVOID *)&smart);
            if (smart) {
                unsigned char log[512];
                memset(log, 0, sizeof log);
                if ((*smart)->SMARTReadData(smart, log) == kIOReturnSuccess) {
                    SKNVMeHealth *h = &out[n++];
                    memset(h, 0, sizeof *h);
                    copy_name(service, h->name, sizeof h->name);
                    h->critical_warning = log[0];
                    h->temperature_kelvin = (uint16_t)(log[1] | (log[2] << 8));
                    h->available_spare = log[3];
                    h->spare_threshold = log[4];
                    h->percent_used = log[5];
                    h->data_units_written = le64(log + 48);
                    h->power_cycles = le64(log + 112);
                    h->power_on_hours = le64(log + 128);
                    h->unsafe_shutdowns = le64(log + 144);
                    h->media_errors = le64(log + 160);
                }
                (*smart)->Release(smart);
            }
            IODestroyPlugInInterface(plugin);
        }
        IOObjectRelease(service);
    }
    IOObjectRelease(it);
    return n;
}
