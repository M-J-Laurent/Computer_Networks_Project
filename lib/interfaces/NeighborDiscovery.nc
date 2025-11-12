#include "../../includes/packet.h"

interface NeighborDiscovery{
   command void findNeighbors();
   command void receive(pack receivedNDPack);
   command void printNeighbors();

   command int getNeighborField(int neighborTableIndex, int field);
   command int getNeighborTableSize();
   command uint32_t* getNeighborTableKeys();
   command bool isNeighborActive(int neighborTableIndex);


   event void initialStabilization();
   event void destabilized();
   event void restabilized(bool isRemoveNeighbor, int neighborChanged);
   
}
