#include "../../includes/packet.h"
#include "../../includes/LinkLayerProtocols.h"
#include <string.h>

module LinkLayerP{
    provides interface LinkLayer;
    
    uses interface NeighborDiscovery;
    uses interface LinkStateRouting;

    uses interface Flooding;
    uses interface SimpleSend;
    uses interface IP;
}

implementation{
    pack localreceiveLLPack;
    uint8_t sendLLPayload[PACKET_MAX_PAYLOAD_SIZE];



    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length);

    command void LinkLayer.send(uint8_t LLprotocol, pack *sendPack,  uint16_t dest){
        int i;
        pack sendLLPack;
        // if (dataLength>PACKET_MAX_PAYLOAD_SIZE-1;){
        //     dbg(GENERAL_CHANNEL, "%d tried to send a pack of link layer protocol %d that was too large.", TOS_NODE_ID, LLprotocol);
        //     return;
        // }
        
        sendLLPayload[0]=LLprotocol;
        for (i=0; i<PACKET_MAX_PAYLOAD_SIZE-1;i++){
            sendLLPayload[i+1]=sendPack->payload[i];
        }
        makePack(&sendLLPack, sendPack->src, sendPack->dest, sendPack->TTL, sendPack->protocol, sendPack->seq, sendLLPayload, PACKET_MAX_PAYLOAD_SIZE);

        if (LLprotocol==LL_PROTOCOL_PING){
            call IP.send(dest, sendLLPack);
        }
        else if (LLprotocol==LL_PROTOCOL_ND){
            call SimpleSend.send(sendLLPack, dest);
        }
        else if (LLprotocol==LL_PROTOCOL_FLD){
            error_t err = call SimpleSend.send(sendLLPack, dest);

            if (err != SUCCESS) {
                dbg(FLOODING_CHANNEL, "SimpleSend.send failed with error %d\n", err);
            }
        }
        else if (LLprotocol==LL_PROTOCOL_LS){
            call Flooding.send(dest, sendLLPack);
        }
        else if(LLprotocol==LL_PROTOCOL_IP){
            call SimpleSend.send(sendLLPack, dest);
        }
    }
    command void LinkLayer.receive(pack *receivedLLPack){
        pack recievedPack;
        uint8_t receivedPackProtocol;
        uint8_t receivedPayload[PACKET_MAX_PAYLOAD_SIZE];
        int i;

        makePack(&recievedPack, receivedLLPack->src, receivedLLPack->dest, receivedLLPack->TTL, receivedLLPack->protocol, receivedLLPack->seq, (uint8_t*)receivedLLPack->payload, PACKET_MAX_PAYLOAD_SIZE);
        receivedPackProtocol=recievedPack.payload[0];
        for (i=1; i<PACKET_MAX_PAYLOAD_SIZE;i++){
            receivedPayload[i-1]=recievedPack.payload[i];
        }
        makePack(&recievedPack, recievedPack.src, recievedPack.dest, recievedPack.TTL, recievedPack.protocol, recievedPack.seq, receivedPayload, PACKET_MAX_PAYLOAD_SIZE);

        if (receivedPackProtocol==LL_PROTOCOL_PING){
            dbg(GENERAL_CHANNEL, "From: %d received: %s.\n", recievedPack.src, (char*)recievedPack.payload);
        }
        else if (receivedPackProtocol==LL_PROTOCOL_ND){
            call NeighborDiscovery.receiveDiscovery(&recievedPack);
        }
        else if (receivedPackProtocol==LL_PROTOCOL_FLD){
            call Flooding.receive(&recievedPack);
        }
        else if (receivedPackProtocol==LL_PROTOCOL_LS){
            call LinkStateRouting.receive(recievedPack);
        }
        else if (receivedPackProtocol==LL_PROTOCOL_IP){
            call IP.receive(recievedPack);
        }
    }

    event void NeighborDiscovery.destabilized() {}

    event void NeighborDiscovery.restabilized() {}

    event void NeighborDiscovery.initialStabilization() {}


    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
      memcpy(Package->payload, payload, length);
   }
}