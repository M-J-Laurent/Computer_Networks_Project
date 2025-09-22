#include <Timer.h>
#include "../../includes/packet.h"

module FloodingP{
    provides interface Flooding;

    uses interface NeighborDiscovery;
    uses interface SimpleSend;
}

implementation{
    pack floodPack;
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);
    pack* ping;


    command void Flooding.send(){
        dbg(FLOODING_CHANNEL, "Flood send command recieved\n");
    }
    command void Flooding.recieve(){
        dbg(FLOODING_CHANNEL, "Flood recieve command recieved\n");
    }


    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
      memcpy(Package->payload, payload, length);
   }

}
