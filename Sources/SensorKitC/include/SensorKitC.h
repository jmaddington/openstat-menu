// SensorKitC — thin C bridge over private Apple-Silicon temperature APIs.
//
// AIDEV-NOTE: OS-SEN-C; this header is the clean C seam Swift imports. It exposes ONLY plain C
// types (no CoreFoundation / IOKit in the public surface) so Swift sees a leak-free, testable API.
// All CF/IOKit object lifetimes live in SensorKitC.c and are released there. Two sources:
//   * IOHID event-system client (usage page 0xff00 / usage 5) — private, no root. See sensors-gpu.md §1b.
//   * AppleSMC IOKit user client (IOConnectCallStructMethod) — no root. See sensors-gpu.md §1a.
// Byte DECODE of SMC values is deliberately NOT done here — the raw bytes cross to Swift so the
// (sp78 / flt) decode is a pure, unit-tested Swift seam.
#ifndef SENSORKITC_H
#define SENSORKITC_H

#include <stdint.h>

/// One IOHID temperature reading: sensor "Product" name + already-decoded degrees Celsius.
typedef struct {
    char   name[64];
    double celsius;
} SKHIDReading;

/// Descriptor for one AppleSMC key: 4-char key + 4-char data-type, both packed FourCharCode
/// (MSB-first), plus the payload byte size learned from kSMCGetKeyInfo.
typedef struct {
    uint32_t key;
    uint32_t type;
    uint32_t size;
} SKSMCKeyDesc;

#ifdef __cplusplus
extern "C" {
#endif

// --- IOHID sensor hub (self-contained per call: creates + releases the client each time) ---

/// Enumerate IOHID temperature sensors into out[0..cap). Returns the number written (>= 0), or
/// -1 if the event-system client could not be created. Values are raw floats from the hub; the
/// caller applies the plausibility filter.
int sk_hid_copy_temperatures(SKHIDReading *out, int cap);

// --- AppleSMC (long-lived connection handle owned by the caller) ---

/// Open an AppleSMC user-client connection. Returns an io_connect_t handle (0 on failure).
uint32_t sk_smc_open(void);

/// Close a connection returned by sk_smc_open. Safe to call with 0 (no-op).
void sk_smc_close(uint32_t conn);

/// Enumerate every 'T'-prefixed (temperature) SMC key into out[0..cap), learning each key's
/// data-type and size. Returns count written (>= 0) or -1 on failure. Call once and cache;
/// the key set is stable for a boot.
int sk_smc_copy_temp_keys(uint32_t conn, SKSMCKeyDesc *out, int cap);

/// Read the raw payload bytes for one known key (type/size from sk_smc_copy_temp_keys) into
/// out[0..32). Returns the number of bytes written (>= 0) or 0 on failure. Decode is done in Swift.
int sk_smc_read_value(uint32_t conn, uint32_t key, uint32_t type, uint32_t size, uint8_t out[32]);

#ifdef __cplusplus
}
#endif

// --- NVMe drive health (SMART log page 02h; self-contained per call, no root) ---

/// One NVMe drive's SMART health log, low 64 bits of each counter. Raw spec values.
typedef struct {
    char     name[64];            // product name, may be empty
    uint8_t  critical_warning;    // bit field; 0 = no warning
    uint16_t temperature_kelvin;
    uint8_t  available_spare;     // percent
    uint8_t  spare_threshold;     // percent
    uint8_t  percent_used;        // rated endurance consumed; may exceed 100
    uint64_t data_units_written;  // units of 1000 * 512 bytes
    uint64_t power_cycles;
    uint64_t power_on_hours;
    uint64_t unsafe_shutdowns;
    uint64_t media_errors;
} SKNVMeHealth;

#ifdef __cplusplus
extern "C" {
#endif
/// Read the health log of every SMART-capable NVMe drive into out[0..cap). Returns the number
/// written (>= 0), or -1 if IOKit could not be queried.
int sk_nvme_copy_health(SKNVMeHealth *out, int cap);
#ifdef __cplusplus
}
#endif

#endif /* SENSORKITC_H */
