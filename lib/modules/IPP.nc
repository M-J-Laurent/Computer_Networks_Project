#include "../../includes/packet.h"
#include "../../includes/LinkLayerProtocols.h"
#include "../../includes/protocol.h"


module IPP{
    provides interface IP;

   uses interface Flooding;
   uses interface LinkStateRouting;
   
   uses interface LinkLayer;
    
}


implementation{
    int sequenceNum=0;
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length);
    
    command void IP.send(int dest, pack dataPack){
        pack sendPack;
        int nextHop;
        bool routingState;

        makePack(&sendPack, TOS_NODE_ID, dest, 20, PROTOCOL_PING, sequenceNum,(uint8_t*)dataPack.payload, PACKET_MAX_PAYLOAD_SIZE);
        
        nextHop=call LinkStateRouting.getNextHopFor(dest);
        routingState=call LinkStateRouting.isRoutingTableValid();

        

        
        if (nextHop==-1 || !routingState){
            dbg(ROUTING_CHANNEL, "%s Reverting to Flood send.\n", ((nextHop==-1) ? "Route not found:" : "Routing Table is unstable:"));
            call Flooding.send(dest, sendPack);
            return;
        }
        call LinkLayer.send(LL_PROTOCOL_IP, &sendPack, nextHop);
    }

    void command IP.receive(pack receivedIPPack){
        pack sendPack;
        int nextHop;
        bool routingState;
        
        if(receivedIPPack.dest==TOS_NODE_ID){
            call LinkLayer.receive(&receivedIPPack);
            return;
        }
        makePack(&sendPack, receivedIPPack.src, receivedIPPack.dest, 100, PROTOCOL_PING, sequenceNum, (uint8_t*)receivedIPPack.payload, PACKET_MAX_PAYLOAD_SIZE);
        // call LinkStateRouting.printRoutingTable();
        nextHop=call LinkStateRouting.getNextHopFor(receivedIPPack.dest);
        routingState=call LinkStateRouting.isRoutingTableValid();
        
        if (nextHop==-1 || !routingState){
            dbg(ROUTING_CHANNEL, "%s Reverting to Flood send.\n", ((nextHop==-1) ? "Route not found:" : "Routing Table is unstable:"));
            call LinkLayer.send(LL_PROTOCOL_FLD, &sendPack, receivedIPPack.dest);
            return;
        }
        dbg(ROUTING_CHANNEL, "Valid Routing send from %d to %d\n",TOS_NODE_ID, nextHop);
        // call LinkStateRouting.printRoutingTable();
        sendPack.TTL=20;
        call LinkLayer.send(LL_PROTOCOL_IP, &sendPack, nextHop);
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