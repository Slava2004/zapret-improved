// Single-threaded behavioral fixture. These are not WDK layouts. Production
// type checking is done separately with Microsoft's fwpsk.h in build.ps1.
#ifndef ZI_CALLBACK_TEST
#error Test only
#endif
#include <string.h>
#include <stdint.h>
#include <assert.h>

typedef int KIRQL;
#ifndef NT_SUCCESS
#define NT_SUCCESS(s) ((s)>=0)
#endif
#undef RtlCompareMemory
#define RtlCompareMemory(a,b,n) (memcmp(a,b,n)==0?(n):0)
#undef InterlockedIncrement64
#define KeInitializeSpinLock(p) (*(p)=0)
#define KeAcquireSpinLock(p,irql) do { assert(!*(p)); *(p)=1; *(irql)=0; } while(0)
#define KeReleaseSpinLock(p,irql) do { assert(*(p) && !(irql)); *(p)=0; } while(0)
#define InterlockedIncrement64(p) (++*(p))
#define FWPS_IS_METADATA_FIELD_PRESENT(m,k) (((m)->flags & (k))!=0)
enum { FWPS_LAYER_STREAM_V4=1, FWPS_LAYER_STREAM_V6, FWPS_LAYER_DATAGRAM_DATA_V4,
    FWPS_LAYER_DATAGRAM_DATA_V6, FWPS_LAYER_ALE_FLOW_ESTABLISHED_V4,
    FWPS_LAYER_ALE_FLOW_ESTABLISHED_V6, FWP_ACTION_CONTINUE };
enum { FWPS_FIELD_ALE_FLOW_ESTABLISHED_V4_ALE_APP_ID=0,
    FWPS_FIELD_ALE_FLOW_ESTABLISHED_V6_ALE_APP_ID=0,
    FWPS_FIELD_ALE_FLOW_ESTABLISHED_V4_IP_PROTOCOL=1,
    FWPS_FIELD_ALE_FLOW_ESTABLISHED_V6_IP_PROTOCOL=1,
    FWP_MATCH_EQUAL=0, FWP_BYTE_BLOB_TYPE=12, FWP_UINT8=1,
    FWPS_METADATA_FIELD_FLOW_HANDLE=1, FWPS_METADATA_FIELD_TRANSPORT_ENDPOINT_HANDLE=2,
    FWPS_FILTER_FLAG_OR_CONDITIONS=4, FWPS_RIGHT_ACTION_WRITE=1, FWPS_STREAM_ACTION_NONE=0 };
typedef struct { UINT32 size; unsigned char *data; } FWP_BYTE_BLOB;
typedef struct { int type; FWP_BYTE_BLOB *byteBlob; unsigned char uint8; } fixture_value;
typedef struct { UINT16 fieldId; int matchType; fixture_value conditionValue; } FWPS_FILTER_CONDITION0;
typedef struct { fixture_value value; } fixture_field;
typedef struct { UINT16 layerId; UINT32 valueCount; fixture_field *incomingValue; } FWPS_INCOMING_VALUES0;
typedef struct { int flags; UINT64 flowHandle,transportEndpointHandle; } FWPS_INCOMING_METADATA_VALUES0;
typedef struct { UINT32 numFilterConditions,flags; FWPS_FILTER_CONDITION0 *filterCondition;
    UINT64 context; struct { UINT32 calloutId; } action; } FWPS_FILTER0;
typedef struct { int rights,actionType; } FWPS_CLASSIFY_OUT0;
typedef struct { int streamAction,countBytesRequired,countBytesEnforced,missedBytes; } FWPS_STREAM_CALLOUT_IO_PACKET0;
typedef void (*FWPS_CALLOUT_CLASSIFY_FN0)(const FWPS_INCOMING_VALUES0*,
    const FWPS_INCOMING_METADATA_VALUES0*,void*,const FWPS_FILTER0*,UINT64,FWPS_CLASSIFY_OUT0*);
typedef void (*FWPS_CALLOUT_FLOW_DELETE_NOTIFY_FN0)(UINT16,UINT32,UINT64);
static UINT64 captured;
static UINT16 captureLayer;
static UINT32 captureId;
static int reject;
static int FwpsFlowAssociateContext0(UINT64 flow,UINT16 layer,UINT32 id,UINT64 generation)
{
    assert(flow && id && generation);
    captured=generation;captureLayer=layer;captureId=id;
    return reject ? -1 : 0;
}
