#include <Timer.h>
#include "../includes/CommandMsg.h"
#include "../includes/packet.h"


configuration NeighborDiscoveryC{
   provides interface NeighborDiscovery;
}

implementation{
    components NeighborDiscoveryP;
    NeighborDiscovery = NeighborDiscoveryP;

   components new TimerMilliC() as neighborTimer;
   NeighborDiscoveryP.neighborTimer -> neighborTimer;

   components RandomC as Random;
   NeighborDiscoveryP.Random -> Random;

   components new SimpleSendC(AM_PACK) as SimpleSend;
   NeighborDiscoveryP.SimpleSend -> SimpleSend;

   components new AMReceiverC(AM_PACK) as NeighborDiscoveryReceive;
   NeighborDiscoveryP.Receive -> NeighborDiscoveryReceive;

}
