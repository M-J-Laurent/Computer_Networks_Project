#include <Timer.h>
#include "../includes/CommandMsg.h"
#include "../includes/packet.h"


configuration FloodingC{
   provides interface Flooding;
}

implementation{
    components FloodingP;
    Flooding = FloodingP;


    components NeighborDiscoveryC;
    FloodingP.NeighborDiscovery -> NeighborDiscoveryC;

    components new SimpleSendC(AM_PACK) as SimpleSend;
    FloodingP.SimpleSend -> SimpleSend;

    components LinkLayerC;
    FloodingP.LinkLayer -> LinkLayerC;
}
