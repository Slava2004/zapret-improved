#include "conntrack.c"
#include <assert.h>

void test_bridge(int version,int protocol);
static zi_table scopes;

static void test(int family, int protocol)
{
    struct ip v4 = {0};
    struct ip6_hdr v6 = {0};
    struct udphdr udp = {0};
    struct tcphdr tcp = {0};
    struct dissect packet = {0};
    zi_scope input = { 7, 0, 100, 200, family, protocol };
    t_conn a,b,reverse,swap,ordinary;
    t_conntrack_pool entry = {0}, *pool = NULL;
    if (family == 4) {
        v4.ip_src.s_addr=htonl(0x7f000001);
        v4.ip_dst.s_addr=htonl(0x7f000002);
        packet.ip=&v4;
    } else {
        v6.ip6_src.s6_addr[15]=1;
        v6.ip6_dst.s6_addr[15]=2;
        packet.ip6=&v6;
    }
    if (protocol==6) {
        tcp.th_sport=htons(49152); tcp.th_dport=htons(30001); packet.tcp=&tcp;
    } else {
        udp.uh_sport=htons(49152); udp.uh_dport=htons(30001); packet.udp=&udp;
    }
    assert(ConntrackExtractConn(&ordinary,false,&packet));
    uint64_t gen=zi_reserve(&scopes,input);
    const zi_scope *verified=zi_lookup(&scopes,gen);
    assert(ConntrackBindScope(&packet,verified,7,100,200));
    assert(ConntrackExtractConn(&a,false,&packet));
    assert(ConntrackExtractConn(&reverse,true,&packet));
    connswap(&a,&swap);
    assert(!memcmp(&swap,&reverse,sizeof(swap)));
    entry.conn=a;
    HASH_ADD(hh,pool,conn,sizeof(a),&entry);
    assert(ConntrackPoolSearch(pool,&a)==&entry);
    assert(!ConntrackPoolSearch(pool,&ordinary));
    assert(!ConntrackBindScope(&packet,verified,8,100,200));
    assert(!ConntrackBindScope(&packet,verified,7,100,201));
    assert(!ConntrackBindScope(&packet,verified,7,101,200));
    assert(!ConntrackBindScope(&packet,NULL,7,100,200));
    assert(ConntrackExtractConn(&b,false,&packet));
    assert(!memcmp(&b,&ordinary,sizeof(b)));
    // Two simultaneous sockets with the same tuple.
    input.endpoint++;
    uint64_t other=zi_reserve(&scopes,input);
    assert(ConntrackBindScope(&packet,zi_lookup(&scopes,other),7,100,201));
    assert(ConntrackExtractConn(&b,false,&packet));
    assert(!ConntrackPoolSearch(pool,&b));
    zi_release(&scopes,other);
    zi_release(&scopes,gen);
    assert(!zi_lookup(&scopes,gen));
    // Recycle both numeric handles, keeping the old cache entry alive.
    input.endpoint--;
    other=zi_reserve(&scopes,input);
    assert(ConntrackBindScope(&packet,zi_lookup(&scopes,other),7,100,200));
    assert(ConntrackExtractConn(&b,false,&packet));
    assert(!ConntrackPoolSearch(pool,&b));
    zi_release(&scopes,other);
    HASH_DEL(pool,&entry);
    printf("IPv%d protocol %d: forward, reverse, shared port, reuse, revocation OK\n",family,protocol);
}

int test_local_data(void);
int main(int argc,char **argv)
{
    if(argc==2 && !strcmp(argv[1],"--local-data")) return test_local_data();
    test_bridge(4,6);test_bridge(4,17);test_bridge(6,6);test_bridge(6,17);
    puts("Simulated WFP callbacks to native conntrack OK");
    test(4,6); test(4,17); test(6,6); test(6,17);
    zi_scope k={9,0,3,7,4,17};
    uint64_t ids[ZI_CAPACITY];
    for (unsigned i=0;i<ZI_CAPACITY;i++) {
        k.flow++;
        ids[i]=zi_reserve(&scopes,k);
        assert(ids[i]);
    }
    assert(!zi_reserve(&scopes,k));
    zi_release(&scopes,ids[0]);
    uint64_t fresh=zi_reserve(&scopes,k);
    assert(fresh && fresh!=ids[0]);
    zi_release(&scopes,ids[0]);
    assert(zi_lookup(&scopes,fresh));
    puts("Capacity limit and late deletion OK");
    return 0;
}
