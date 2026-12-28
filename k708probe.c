#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/hid/IOHIDLib.h>
#include <IOKit/IOReturn.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdbool.h>

static long propnum(IOHIDDeviceRef dev, CFStringRef key) {
    CFTypeRef v = IOHIDDeviceGetProperty(dev, key);
    long n = -1;
    if (v && CFGetTypeID(v) == CFNumberGetTypeID()) CFNumberGetValue(v, kCFNumberLongType, &n);
    return n;
}
static void hex(const uint8_t *p, size_t n) {
    for (size_t i=0; i<n; i++) printf("%02x%s",p[i], i+1==n?"":" ");
    puts("");
}
static void show(IOHIDDeviceRef dev) {
    printf("VID=%04lx PID=%04lx usagePage=%04lx usage=%04lx input=%ld output=%ld feature=%ld\n",
           propnum(dev,CFSTR(kIOHIDVendorIDKey)),propnum(dev,CFSTR(kIOHIDProductIDKey)),
           propnum(dev,CFSTR(kIOHIDPrimaryUsagePageKey)),propnum(dev,CFSTR(kIOHIDPrimaryUsageKey)),
           propnum(dev,CFSTR(kIOHIDMaxInputReportSizeKey)),propnum(dev,CFSTR(kIOHIDMaxOutputReportSizeKey)),
           propnum(dev,CFSTR(kIOHIDMaxFeatureReportSizeKey)));
    CFTypeRef d = IOHIDDeviceGetProperty(dev,CFSTR(kIOHIDReportDescriptorKey));
    if (d && CFGetTypeID(d)==CFDataGetTypeID()) {
        printf("descriptor: ");
        hex(CFDataGetBytePtr(d),(size_t)CFDataGetLength(d));
    }
}
// macOS groups this vendor collection with the keyboard collection on the
// wired device. Match the verified report-4 descriptor, not primary usage.
static bool has_vendor_report4(IOHIDDeviceRef d) {
    const uint8_t pattern[]={0x06,0x1c,0xff,0x09,0x92,0xa1,0x01,0x85,0x04,
        0x19,0x00,0x2a,0xff,0x00,0x15,0x00,0x26,0xff,0x00,0x75,0x08,
        0x95,0x3f,0x91,0x00,0x19,0x00,0x2a,0xff,0x00,0x81,0x00,0xc0};
    if (propnum(d,CFSTR(kIOHIDMaxInputReportSizeKey))!=64 ||
        propnum(d,CFSTR(kIOHIDMaxOutputReportSizeKey))!=64) return false;
    CFTypeRef v=IOHIDDeviceGetProperty(d,CFSTR(kIOHIDReportDescriptorKey));
    if(!v || CFGetTypeID(v)!=CFDataGetTypeID())return false;
    CFDataRef data=(CFDataRef)v;
    const uint8_t *bytes=CFDataGetBytePtr(data);
    size_t n=(size_t)CFDataGetLength(data);
    for(size_t i=0;i+sizeof(pattern)<=n;i++)
        if(!memcmp(bytes+i,pattern,sizeof(pattern)))return true;
    return false;
}

typedef struct { uint8_t cmd; uint8_t count; uint16_t offset; uint16_t checksum; bool done; bool valid; } ReadState;
static void receive(void *ctx, IOReturn result, void *sender, IOHIDReportType type, uint32_t id, uint8_t *r, CFIndex n) {
    (void)sender; (void)type;
    ReadState *s=ctx;
    if (result!=kIOReturnSuccess || id!=4 || n!=64 || r[0]!=4) return;
    if(r[3]!=s->cmd || r[5]!=(s->offset&255) || r[6]!=(s->offset>>8) ||
       r[1]!=(s->checksum&255) || r[2]!=(s->checksum>>8)) return;
    printf("response: ");hex(r,(size_t)n);
    s->done=true;
    s->valid=(r[7]==0 && r[4]==s->count);
    if(s->valid){printf("payload: ");hex(r+8,r[4]);}
    CFRunLoopStop(CFRunLoopGetCurrent());
}
static bool request(IOHIDDeviceRef dev,uint8_t cmd,uint8_t count,uint16_t offset) {
    // Only allow documented read operations. No firmware/configuration writes.
    if (!((cmd==3 && count==7 && offset==0) ||
          (cmd==5 && count==49 && offset==0) ||
          (cmd==0x1a && count==6 && offset==0))) return false;
    uint8_t tx[64]={4,0,0,cmd,count,offset&255,offset>>8};
    uint16_t sum=0;for(int i=3;i<64;i++)sum+=tx[i];
    tx[1]=sum&255;tx[2]=sum>>8;
    uint8_t rx[64]={0};
    ReadState state={cmd,count,offset,sum,false,false};
    IOHIDDeviceRegisterInputReportCallback(dev,rx,sizeof(rx),receive,&state);
    IOHIDDeviceScheduleWithRunLoop(dev,CFRunLoopGetCurrent(),kCFRunLoopDefaultMode);
    printf("request: ");hex(tx,sizeof(tx));
    IOReturn rc=IOHIDDeviceSetReport(dev,kIOHIDReportTypeOutput,4,tx,sizeof(tx));
    if(rc!=kIOReturnSuccess)printf("IOHIDDeviceSetReport failed: 0x%08x\n",rc);
    else CFRunLoopRunInMode(kCFRunLoopDefaultMode,2.0,false);
    IOHIDDeviceUnscheduleFromRunLoop(dev,CFRunLoopGetCurrent(),kCFRunLoopDefaultMode);
    IOHIDDeviceRegisterInputReportCallback(dev,rx,sizeof(rx),NULL,NULL);
    if(!state.done) puts("No matching reply within 2 seconds.");
    return state.valid;
}
int main(int argc,char **argv) {
    bool list=argc==2 && strcmp(argv[1],"list")==0;
    bool read=argc==2 && strcmp(argv[1],"read")==0;
    if(!list&&!read){fprintf(stderr,"Usage: %s list|read\n",argv[0]);return 2;}
    IOHIDManagerRef mgr=IOHIDManagerCreate(kCFAllocatorDefault,kIOHIDOptionsTypeNone);
    int vid=0x320f;
    CFNumberRef number=CFNumberCreate(NULL,kCFNumberIntType,&vid);
    const void *keys[]={CFSTR(kIOHIDVendorIDKey)},*values[]={number};
    CFDictionaryRef matching=CFDictionaryCreate(NULL,keys,values,1,&kCFTypeDictionaryKeyCallBacks,&kCFTypeDictionaryValueCallBacks);
    IOHIDManagerSetDeviceMatching(mgr,matching);
    CFRelease(number);CFRelease(matching);
    CFSetRef devices=IOHIDManagerCopyDevices(mgr);
    if(!devices){puts("No Redragon HID devices found.");CFRelease(mgr);return 1;}
    CFIndex n=CFSetGetCount(devices);
    const void *items[n>0?n:1];CFSetGetValues(devices,items);
    IOHIDDeviceRef candidate=NULL;int candidates=0;
    for(CFIndex i=0;i<n;i++){
        IOHIDDeviceRef d=(IOHIDDeviceRef)items[i];
        long pid=propnum(d,CFSTR(kIOHIDProductIDKey));
        if(pid!=0x511b && pid!=0x511c)continue;
        show(d);
        if(pid==0x511b && has_vendor_report4(d)){candidate=d;candidates++;}
    }
    int exitcode=0;
    if(read){
        if(candidates!=1){puts("Refusing request: expected exactly one wired device with the verified FF1C report-4 descriptor.");exitcode=1;}
        else {
            IOReturn rc=IOHIDDeviceOpen(candidate,kIOHIDOptionsTypeNone);
            if(rc!=kIOReturnSuccess){printf("Non-exclusive open failed: 0x%08x\n",rc);exitcode=1;}
            else {
                // Abort on first failed or unexpected reply.
                if(!request(candidate,3,7,0)||!request(candidate,5,49,0)||!request(candidate,0x1a,6,0))exitcode=1;
                IOHIDDeviceClose(candidate,kIOHIDOptionsTypeNone);
            }
        }
    }
    CFRelease(devices);CFRelease(mgr);return exitcode;
}
