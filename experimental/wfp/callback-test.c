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

#include <fcntl.h>
#include <io.h>
static int read_app(FWP_BYTE_BLOB *app)
{
    return fread(&app->size,4,1,stdin)==1 && app->size && !(app->size&1)
        && app->size<=65536 && fread(app->data,1,app->size,stdin)==app->size;
}

// Replay fixture observations. Flow handle and filter metadata are synthetic.
int test_local_data(void)
{
    static unsigned char a[65536],b[65536];
    uint32_t h[4];
    uint64_t endpoints[2];
    FWP_BYTE_BLOB selected={0,a},actual={0,b};
    if (setmode(fileno(stdin),O_BINARY)<0 || fread(h,sizeof(h),1,stdin)!=1
        || fread(endpoints,sizeof(endpoints),1,stdin)!=1 || !endpoints[0] || !endpoints[1]
        || (h[0]!=4 && h[0]!=6) || (h[1]!=6 && h[1]!=17)
        || !h[2] || h[2]>65535 || !h[3] || h[3]>65535
        || !read_app(&selected) || !read_app(&actual)) return 2;

    fixture_field fields[]={{{FWP_BYTE_BLOB_TYPE,&actual,0}},{{FWP_UINT8,NULL,h[1]}}};
    FWPS_FILTER_CONDITION0 condition={0,FWP_MATCH_EQUAL,{FWP_BYTE_BLOB_TYPE,&selected,0}};
    FWPS_FILTER0 filter={1,0,&condition,7,{0}};
    FWPS_CLASSIFY_OUT0 out={FWPS_RIGHT_ACTION_WRITE,0};
    FWPS_INCOMING_VALUES0 flow={h[0]==4?FWPS_LAYER_ALE_FLOW_ESTABLISHED_V4:
                                FWPS_LAYER_ALE_FLOW_ESTABLISHED_V6,2,fields};
    FWPS_INCOMING_METADATA_VALUES0 meta={3,1,endpoints[0]};
    const UINT32 ids[]={11,12,13,14};
    ZiInitialize(ids);
    captured=0;
    ZiEstablished(&flow,&meta,NULL,&filter,0,&out);
    if (!captured) { puts("unselected"); return 0; }

    FWPS_INCOMING_VALUES0 data={captureLayer,0,NULL};
    filter.action.calloutId=captureId;
    meta.transportEndpointHandle=endpoints[1];
    zi_scope stamp;
    struct dissect packet={0};
    struct ip v4={0}; struct ip6_hdr v6={0};
    struct udphdr udp={0}; struct tcphdr tcp={0};
    if (h[0]==4) {
        v4.ip_src.s_addr=v4.ip_dst.s_addr=htonl(0x7f000001);
        packet.ip=&v4;
    } else {
        v6.ip6_src.s6_addr[15]=v6.ip6_dst.s6_addr[15]=1;
        packet.ip6=&v6;
    }
    if (h[1]==6) {
        tcp.th_sport=htons(h[2]); tcp.th_dport=htons(h[3]); packet.tcp=&tcp;
    } else {
        udp.uh_sport=htons(h[2]); udp.uh_dport=htons(h[3]); packet.udp=&udp;
    }
    t_conn key;
    int pass=ZiReadScope(&data,&meta,&filter,captured,&stamp)
        && ConntrackBindScope(&packet,&stamp,filter.context,meta.flowHandle,meta.transportEndpointHandle)
        && ConntrackExtractConn(&key,false,&packet) && key.sport==h[2] && key.dport==h[3]
        && key.scope.generation==captured;
    ZiDelete(captureLayer,captureId,captured);
    puts(pass?"selected":"unselected");
    return 0;
}
