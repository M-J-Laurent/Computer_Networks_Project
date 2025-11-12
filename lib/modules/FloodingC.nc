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

    components LinkStateRoutingC;
    FloodingP.LinkStateRouting -> LinkStateRoutingC;

    components PhysicalInterfaceC;
    FloodingP.PhysicalInterface -> PhysicalInterfaceC;
}
