// Private IOKit calls that carry DDC/CI (monitor control) on Apple silicon
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
CFTypeRef _Nullable IOAVServiceCreateWithService(CFAllocatorRef _Nullable allocator, io_service_t service) CF_RETURNS_RETAINED;
IOReturn IOAVServiceReadI2C(CFTypeRef _Nonnull service, uint32_t chip, uint32_t offset, void *_Nonnull buffer, uint32_t size);
IOReturn IOAVServiceWriteI2C(CFTypeRef _Nonnull service, uint32_t chip, uint32_t offset, void *_Nonnull buffer, uint32_t size);
