// WDK x64 inspection component. No packet writes, pend, reinjection or IOCTLs.
// Host supplies the callout IDs for the corresponding data layers after registration.
#ifndef ZI_CALLBACK_TEST
#include <ntddk.h>
#include <fwpsk.h>
#else
#include "callback-fixture.h"
#endif
#include "scope.h"

static KSPIN_LOCK lock;
static zi_table active;
static UINT32 data_ids[4]; // stream v4, stream v6, datagram v4, datagram v6
static volatile LONG64 matched[4];

void ZiInitialize(const UINT32 ids[4])
{
    KeInitializeSpinLock(&lock);
    RtlCopyMemory(data_ids,ids,sizeof(data_ids));
}

static int data_index(UINT16 layer)
{
    switch(layer) {
    case FWPS_LAYER_STREAM_V4: return 0;
    case FWPS_LAYER_STREAM_V6: return 1;
    case FWPS_LAYER_DATAGRAM_DATA_V4: return 2;
    case FWPS_LAYER_DATAGRAM_DATA_V6: return 3;
    default: return -1;
    }
}

static int exact_app(const FWPS_INCOMING_VALUES0 *v, const FWPS_FILTER0 *f, UINT16 index)
{
    UINT32 i;
    const FWP_BYTE_BLOB *app;
    if (v->valueCount <= index || !v->incomingValue || !f->filterCondition ||
        (f->flags & FWPS_FILTER_FLAG_OR_CONDITIONS) ||
        v->incomingValue[index].value.type != FWP_BYTE_BLOB_TYPE) return 0;
    app = v->incomingValue[index].value.byteBlob;
    if (!app || !app->data || app->size < 4 || app->size > 65536 || (app->size & 1)) return 0;
    for (i=0;i<f->numFilterConditions;i++) {
        const FWPS_FILTER_CONDITION0 *c = &f->filterCondition[i];
        const FWP_BYTE_BLOB *expected;
        if (c->fieldId != index || c->matchType != FWP_MATCH_EQUAL ||
            c->conditionValue.type != FWP_BYTE_BLOB_TYPE) continue;
        expected = c->conditionValue.byteBlob;
        return expected && expected->data && expected->size == app->size &&
               RtlCompareMemory(expected->data,app->data,app->size)==app->size;
    }
    return 0;
}

static int has_ids(const FWPS_INCOMING_METADATA_VALUES0 *m)
{
    return FWPS_IS_METADATA_FIELD_PRESENT(m,FWPS_METADATA_FIELD_FLOW_HANDLE) &&
        FWPS_IS_METADATA_FIELD_PRESENT(m,FWPS_METADATA_FIELD_TRANSPORT_ENDPOINT_HANDLE) &&
        m->flowHandle && m->transportEndpointHandle;
}

void NTAPI ZiDelete(UINT16 layer, UINT32 id, UINT64 generation)
{
    KIRQL irql;
    int i = data_index(layer);
    if (i<0 || data_ids[i]!=id) return;
    KeAcquireSpinLock(&lock,&irql);
    zi_release(&active,generation);
    KeReleaseSpinLock(&lock,irql);
}

void NTAPI ZiEstablished(const FWPS_INCOMING_VALUES0 *v,
    const FWPS_INCOMING_METADATA_VALUES0 *m, void *data, const FWPS_FILTER0 *f,
    UINT64 previous, FWPS_CLASSIFY_OUT0 *out)
{
    zi_scope key = {0};
    KIRQL irql;
    UINT64 generation;
    UINT16 app, proto, layer;
    UINT32 id;
    NTSTATUS status;
    UNREFERENCED_PARAMETER(data);
    if (out->rights & FWPS_RIGHT_ACTION_WRITE) out->actionType=FWP_ACTION_CONTINUE;
    if (previous || !f->context || !has_ids(m)) return;
    if (v->layerId==FWPS_LAYER_ALE_FLOW_ESTABLISHED_V4) {
        app=FWPS_FIELD_ALE_FLOW_ESTABLISHED_V4_ALE_APP_ID;
        proto=FWPS_FIELD_ALE_FLOW_ESTABLISHED_V4_IP_PROTOCOL;
        key.version=4;
    } else if (v->layerId==FWPS_LAYER_ALE_FLOW_ESTABLISHED_V6) {
        app=FWPS_FIELD_ALE_FLOW_ESTABLISHED_V6_ALE_APP_ID;
        proto=FWPS_FIELD_ALE_FLOW_ESTABLISHED_V6_IP_PROTOCOL;
        key.version=6;
    } else return;
    if (!exact_app(v,f,app) || v->valueCount<=proto ||
        v->incomingValue[proto].value.type!=FWP_UINT8) return;
    key.protocol=v->incomingValue[proto].value.uint8;
    if (key.protocol==6) layer=key.version==4?FWPS_LAYER_STREAM_V4:FWPS_LAYER_STREAM_V6;
    else if (key.protocol==17) layer=key.version==4?FWPS_LAYER_DATAGRAM_DATA_V4:FWPS_LAYER_DATAGRAM_DATA_V6;
    else return;
    id=data_ids[data_index(layer)];
    if (!id) return;
    key.epoch=f->context;
    key.flow=m->flowHandle;
    key.endpoint=m->transportEndpointHandle;
    KeAcquireSpinLock(&lock,&irql);
    generation=zi_reserve(&active,key);
    KeReleaseSpinLock(&lock,irql);
    if (!generation) return;
    status=FwpsFlowAssociateContext0(key.flow,layer,id,generation);
    if (!NT_SUCCESS(status)) ZiDelete(layer,id,generation);
}

// Copy the identity while the lifetime is protected. Missing metadata never
// falls back to matching a port or the last process that owned it.
int ZiReadScope(const FWPS_INCOMING_VALUES0 *v,const FWPS_INCOMING_METADATA_VALUES0 *m,
                const FWPS_FILTER0 *f,UINT64 generation,zi_scope *result)
{
    const int i=data_index(v->layerId);
    zi_scope *s;
    int ok;
    KIRQL irql;
    RtlZeroMemory(result,sizeof(*result));
    if (i<0 || !generation || !has_ids(m) || !data_ids[i] || f->action.calloutId!=data_ids[i]) return 0;
    KeAcquireSpinLock(&lock,&irql);
    s=zi_lookup(&active,generation);
    ok=zi_selected(s,f->context,m->flowHandle,m->transportEndpointHandle,
                   (i&1)?6:4,i<2?6:17);
    if (ok) *result=*s;
    KeReleaseSpinLock(&lock,irql);
    return ok;
}

void NTAPI ZiInspect(const FWPS_INCOMING_VALUES0 *v,const FWPS_INCOMING_METADATA_VALUES0 *m,
    void *data,const FWPS_FILTER0 *f,UINT64 generation,FWPS_CLASSIFY_OUT0 *out)
{
    zi_scope scope;
    const int i=data_index(v->layerId);
    if (out->rights & FWPS_RIGHT_ACTION_WRITE) out->actionType=FWP_ACTION_CONTINUE;
    if (i<0 || !data) return;
    if (i<2) {
        FWPS_STREAM_CALLOUT_IO_PACKET0 *io=(FWPS_STREAM_CALLOUT_IO_PACKET0*)data;
        io->streamAction=FWPS_STREAM_ACTION_NONE;
        io->countBytesRequired=0;
        io->countBytesEnforced=0;
        if (io->missedBytes) return;
    }
    if (ZiReadScope(v,m,f,generation,&scope)) InterlockedIncrement64(&matched[i]);
}

// Type-check against the selected WFP ABI at build time.
const FWPS_CALLOUT_CLASSIFY_FN0 ZiFlowHandler=ZiEstablished;
const FWPS_CALLOUT_CLASSIFY_FN0 ZiDataHandler=ZiInspect;
const FWPS_CALLOUT_FLOW_DELETE_NOTIFY_FN0 ZiDeleteHandler=ZiDelete;

#ifndef ZI_CALLBACK_TEST
// Called at PASSIVE_LEVEL after both ALE callouts have been unregistered.
// Never hold the slot lock across WFP calls: a deletion can be synchronous.
void ZiDrain(void)
{
    for (unsigned i=0;i<ZI_CAPACITY;i++) {
        KIRQL irql;
        zi_scope s;
        UINT16 layer;
        KeAcquireSpinLock(&lock,&irql);
        s=active.slots[i];
        KeReleaseSpinLock(&lock,irql);
        if (!s.generation) continue;
        if (s.protocol==6)
            layer=s.version==4?FWPS_LAYER_STREAM_V4:FWPS_LAYER_STREAM_V6;
        else
            layer=s.version==4?FWPS_LAYER_DATAGRAM_DATA_V4:FWPS_LAYER_DATAGRAM_DATA_V6;
        FwpsFlowRemoveContext0(s.flow,layer,data_ids[data_index(layer)]);
    }
}
#endif
