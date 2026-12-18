#include "conntrack.h"
#define ZI_CALLBACK_TEST
#include "inspect.c"


void test_bridge(int version, int protocol)
{
    // Same filename, distinct full identity blobs. Windows AppId is also
    // exercised in tests/wfp, independently of these synthetic inputs.
    unsigned char a[]={'A',0,92,0,'G',0,0,0},b[]={'B',0,92,0,'G',0,0,0};
    FWP_BYTE_BLOB selected={sizeof(a),a},other={sizeof(b),b};
    fixture_field fields[]={{{FWP_BYTE_BLOB_TYPE,&other,0}},{{FWP_UINT8,NULL,protocol}}};
    FWPS_FILTER_CONDITION0 condition={0,FWP_MATCH_EQUAL,{FWP_BYTE_BLOB_TYPE,&selected,0}};
    FWPS_FILTER0 filter={1,0,&condition,7,{0}};
    FWPS_CLASSIFY_OUT0 out={FWPS_RIGHT_ACTION_WRITE,0};
    FWPS_INCOMING_VALUES0 flow={version==4?FWPS_LAYER_ALE_FLOW_ESTABLISHED_V4:
                                FWPS_LAYER_ALE_FLOW_ESTABLISHED_V6,2,fields};
    FWPS_INCOMING_METADATA_VALUES0 meta={3,200,300};
    const UINT32 ids[]={11,12,13,14};
    ZiInitialize(ids);
    captured=0;
    ZiEstablished(&flow,&meta,NULL,&filter,0,&out);
    assert(!captured && out.actionType==FWP_ACTION_CONTINUE);
    fields[0].value.byteBlob=&selected;
    meta.flags=1;
    ZiEstablished(&flow,&meta,NULL,&filter,0,&out);
    assert(!captured);
    meta.flags=3;
    reject=1;
    ZiEstablished(&flow,&meta,NULL,&filter,0,&out);
    assert(captured && !zi_lookup(&active,captured));
    reject=0;
    ZiEstablished(&flow,&meta,NULL,&filter,0,&out);
    const UINT64 generation=captured;
    FWPS_INCOMING_VALUES0 data={captureLayer,0,NULL};
    filter.action.calloutId=captureId;
    zi_scope stamp;
    assert(ZiReadScope(&data,&meta,&filter,generation,&stamp));
    FWPS_STREAM_CALLOUT_IO_PACKET0 payload={0};
    int i=data_index(data.layerId);
    LONG64 before=matched[i];
    ZiInspect(&data,&meta,&payload,&filter,generation,&out);
    assert(out.actionType==FWP_ACTION_CONTINUE && matched[i]==before+1);

    struct dissect packet={0};
    struct ip v4={0}; struct ip6_hdr v6={0};
    struct udphdr udp={0}; struct tcphdr tcp={0};
    if (version==4) packet.ip=&v4; else packet.ip6=&v6;
    if (protocol==6) packet.tcp=&tcp; else packet.udp=&udp;
    assert(ConntrackBindScope(&packet,&stamp,filter.context,meta.flowHandle,meta.transportEndpointHandle));
    t_conn key;
    assert(ConntrackExtractConn(&key,false,&packet) && key.scope.generation==generation);
    filter.context++;
    assert(!ZiReadScope(&data,&meta,&filter,generation,&stamp) && !stamp.generation);
    filter.context--;
    meta.transportEndpointHandle++;
    assert(!ZiReadScope(&data,&meta,&filter,generation,&stamp));
    meta.transportEndpointHandle--;
    ZiDelete(captureLayer,captureId,generation);
    assert(!ZiReadScope(&data,&meta,&filter,generation,&stamp));
    ZiEstablished(&flow,&meta,NULL,&filter,0,&out);
    assert(captured!=generation && ZiReadScope(&data,&meta,&filter,captured,&stamp));
    ZiDelete(captureLayer,captureId,generation);
    assert(ZiReadScope(&data,&meta,&filter,captured,&stamp));
    ZiDelete(captureLayer,captureId,captured);
}
