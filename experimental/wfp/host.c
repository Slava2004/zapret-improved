// Build-only x64 inspection host. It does not create BFE filters, change
// verdicts, open a user-mode device path, or accept user requests.
#include <ntddk.h>
#include <fwpsk.h>
#include "scope.h"

extern const FWPS_CALLOUT_CLASSIFY_FN0 ZiFlowHandler, ZiDataHandler;
extern const FWPS_CALLOUT_FLOW_DELETE_NOTIFY_FN0 ZiDeleteHandler;
void ZiInitialize(const UINT32 ids[4]);
void ZiDrain(void);

DRIVER_INITIALIZE DriverEntry;
static DRIVER_UNLOAD ZiUnload;
static UINT32 registered[6];
static PDEVICE_OBJECT device;

// The last octet identifies stream4, stream6, datagram4, datagram6, ALE4, ALE6.
static const GUID base_key = {0xda338a8e,0x195d,0x4d09,{0x90,0xa7,0x07,0xf6,0xc0,0x46,0x36,0x00}};

static NTSTATUS NTAPI ZiNotify(FWPS_CALLOUT_NOTIFY_TYPE type,const GUID *key,FWPS_FILTER0 *filter)
{
    UNREFERENCED_PARAMETER(key);
    if (type==FWPS_CALLOUT_NOTIFY_ADD_FILTER &&
        (!filter || !filter->context || filter->action.type!=FWP_ACTION_CALLOUT_INSPECTION))
        return STATUS_INVALID_PARAMETER;
    return STATUS_SUCCESS;
}

static void Unregister(unsigned i)
{
    if (!registered[i]) return;
    for (;;) {
        NTSTATUS status=FwpsCalloutUnregisterById0(registered[i]);
        if (NT_SUCCESS(status) || status==STATUS_FWP_CALLOUT_NOT_FOUND) break;
        // Never unload callback code while WFP still owns a reference.
        if (status==STATUS_DEVICE_BUSY && i<4) ZiDrain();
        LARGE_INTEGER delay;
        delay.QuadPart=-100000;
        KeDelayExecutionThread(KernelMode,FALSE,&delay);
    }
    registered[i]=0;
}

static void ZiUnload(PDRIVER_OBJECT driver)
{
    UNREFERENCED_PARAMETER(driver);
    // Stop creating contexts before removing the existing associations.
    Unregister(5);
    Unregister(4);
    if (registered[3]) ZiDrain();
    for (unsigned i=0;i<4;i++) Unregister(i);
    IoDeleteDevice(device);
}

NTSTATUS DriverEntry(PDRIVER_OBJECT driver,PUNICODE_STRING registry)
{
    UNREFERENCED_PARAMETER(registry);
    NTSTATUS status=IoCreateDevice(driver,0,NULL,FILE_DEVICE_UNKNOWN,
                                   FILE_DEVICE_SECURE_OPEN,FALSE,&device);
    if (!NT_SUCCESS(status)) return status;
    for (unsigned i=0;i<6;i++) {
        FWPS_CALLOUT0 callout={0};
        callout.calloutKey=base_key;
        callout.calloutKey.Data4[7]=(UCHAR)(i+1);
        callout.notifyFn=ZiNotify;
        if (i<4) {
            callout.classifyFn=ZiDataHandler;
            callout.flowDeleteFn=ZiDeleteHandler;
            callout.flags=FWP_CALLOUT_FLAG_CONDITIONAL_ON_FLOW;
        } else {
            if (i==4) ZiInitialize(registered);
            callout.classifyFn=ZiFlowHandler;
        }
        status=FwpsCalloutRegister0(device,&callout,&registered[i]);
        if (!NT_SUCCESS(status)) {
            ZiUnload(driver);
            return status;
        }
    }
    driver->DriverUnload=ZiUnload;
    device->Flags &= ~DO_DEVICE_INITIALIZING;
    return STATUS_SUCCESS;
}
