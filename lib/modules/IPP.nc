#include "../../includes/packet.h"
#include "../../includes/PI_protocols.h"
#include "../../includes/protocol.h"


module IPP{
    provides interface IP;

   uses interface TCP;
   uses interface LinkStateRouting;
   
   uses interface PhysicalInterface;
}


implementation{
    int sequenceNum=0;
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length);
    
    command void IP.send(uint8_t* dataPack, uint8_t dest, uint8_t protocol){
        pack sendPack;
        int nextHop;
        bool routingState;

        makePack(&sendPack, TOS_NODE_ID, dest, 20, protocol, sequenceNum, dataPack, PACKET_MAX_PAYLOAD_SIZE);
        
        nextHop=call LinkStateRouting.getNextHopFor(dest);
        routingState=call LinkStateRouting.isRoutingTableValid();

    
        if (nextHop==-1 || !routingState){
            dbg(ROUTING_CHANNEL, "%s destination: %d dropping packet.\n", ((nextHop==-1) ? "route not found for" : "routing Table is unstable for"), dest);
            return;
        }
        dbg(ROUTING_CHANNEL, "Valid Routing send from %d to %d\n",TOS_NODE_ID, nextHop);
        call PhysicalInterface.send(sendPack, nextHop, PI_PROTOCOL_IP);
    }

    void command IP.receive(pack receivedIPPack){
        pack sendPack;
        int nextHop;
        bool routingState;
        
        if(receivedIPPack.dest==TOS_NODE_ID){
            call IP.process(receivedIPPack);
            return;
        }
        if (receivedIPPack.TTL<1){
            dbg(ROUTING_CHANNEL, "Dropping packet from %d to %d due to TTL\n", receivedIPPack.src, receivedIPPack.dest);
            return;
        }

        makePack(&sendPack, receivedIPPack.src, receivedIPPack.dest, receivedIPPack.TTL-1, receivedIPPack.protocol, sequenceNum, (uint8_t*)receivedIPPack.payload, PACKET_MAX_PAYLOAD_SIZE);
        nextHop=call LinkStateRouting.getNextHopFor(receivedIPPack.dest);
        routingState=call LinkStateRouting.isRoutingTableValid();
        
        if (nextHop==-1 || !routingState){
            dbg(ROUTING_CHANNEL, "%d-%s dropping packet.\n", sendPack.dest,((nextHop==-1) ? "route not found:" : "routing Table is unstable:"));\
            return;
        }
        dbg(ROUTING_CHANNEL, "Valid Routing foward from %d to %d\n",TOS_NODE_ID, nextHop);
        call PhysicalInterface.send(sendPack, nextHop, PI_PROTOCOL_IP);
    }
    void command IP.process(pack packToProcess){
        if (packToProcess.protocol==PROTOCOL_PING){
            dbg(GENERAL_CHANNEL, "PING packet received from %d\n", packToProcess.src);
            logPack(&packToProcess);
        }
        if (packToProcess.protocol==PROTOCOL_TCP){
            call TCP.receive((uint8_t*)(packToProcess.payload));
        }
    }

    event void TCP.connected(ConTup_t connection){}
    event void TCP.dataReceived(ConTup_t connection, int length){}
    event void TCP.closed(ConTup_t connection){}




    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
      memcpy(Package->payload, payload, length);
   }
}