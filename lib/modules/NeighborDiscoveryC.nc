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

   components new HashmapC(NeighborEntry, 256) as neighborTable;
   NeighborDiscoveryP.neighborTable -> neighborTable;

   components PhysicalInterfaceC;
   NeighborDiscoveryP.PhysicalInterface -> PhysicalInterfaceC;
}
