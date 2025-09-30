#include "../../includes/packet.h"

interface NeighborDiscovery{
   command void findNeighbors();
   command void receiveDiscovery(pack* recievedPack);
   command void printNeighbors();
   command int getNeighborField(int index, int field);
   command int getNeighborTableSize();
}
