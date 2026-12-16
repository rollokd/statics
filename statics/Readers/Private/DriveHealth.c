#include "DriveHealth.h"
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/storage/nvme/NVMeSMARTLibExternal.h>

static int lifeUsed(io_service_t service) {
    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    if (IOCreatePlugInInterfaceForService(service, kIONVMeSMARTUserClientTypeID, kIOCFPlugInInterfaceID, &plugin, &score) || !plugin) return -1;
    int used = -1;
    IONVMeSMARTInterface **smart = NULL;
    (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIONVMeSMARTInterfaceID), (void *)&smart);
    if (smart) {
        NVMeSMARTData data = {0};
        // Byte 5 of the standard NVMe health log is "percentage used".
        if ((*smart)->SMARTReadData(smart, &data) == kIOReturnSuccess) used = ((unsigned char *)&data)[5];
        (*smart)->Release(smart);
    }
    IODestroyPlugInInterface(plugin);
    return used;
}

int StaticsDriveLifeUsed(void) {
    CFMutableDictionaryRef wanted = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFMutableDictionaryRef property = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(property, CFSTR(kIOPropertyNVMeSMARTCapableKey), kCFBooleanTrue);
    CFDictionarySetValue(wanted, CFSTR(kIOPropertyMatchKey), property);
    CFRelease(property);
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, wanted); // takes ownership of `wanted`
    if (!service) return -1;
    int used = lifeUsed(service);
    IOObjectRelease(service);
    return used;
}
