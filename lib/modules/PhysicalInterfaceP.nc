#include "../../includes/packet.h"
#include "../../includes/PI_protocols.h"
#include <string.h>

module PhysicalInterfaceP{
    provides interface PhysicalInterface;
    
    uses interface NeighborDiscovery;
    uses interface Flooding;
    uses interface IP;

    uses interface SimpleSend;
}

implementation{
    uint8_t sendPIPayload[PACKET_MAX_PAYLOAD_SIZE];
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length);

    command void PhysicalInterface.send(pack sendPIPack,  uint16_t dest, uint8_t sendPIProtocol){
        int i;
        
        //set up PhysicalInterface header
        for (i=PACKET_MAX_PAYLOAD_SIZE-2; i>=0;i--){
            sendPIPack.payload[i+1]=sendPIPack.payload[i];//move payload to the right one except last byte which gets overwritten
        }
        sendPIPack.payload[0]=sendPIProtocol;

        if (sendPIProtocol==PI_PROTOCOL_ND){
            call SimpleSend.send(sendPIPack, dest);
        }
        else if (sendPIProtocol==PI_PROTOCOL_FLD){
            call SimpleSend.send(sendPIPack, dest);
        }
        else if(sendPIProtocol==PI_PROTOCOL_IP){
            call SimpleSend.send(sendPIPack, dest);
        }
    }
    command void PhysicalInterface.receive(pack receivedPIPack){
        uint8_t receivedPIProtocol;
        int i;

        receivedPIProtocol=receivedPIPack.payload[0];
        // dbg(GENERAL_CHANNEL, "receiving a pack of type: %d\n", receivedPIProtocol);
        for (i=1; i<PACKET_MAX_PAYLOAD_SIZE;i++){
            receivedPIPack.payload[i-1]=receivedPIPack.payload[i];
        }

        if (receivedPIProtocol==PI_PROTOCOL_ND){
            // dbg(GENERAL_CHANNEL, "receiving a neighbor pack\n");
            call NeighborDiscovery.receive(receivedPIPack);
        }
        else if (receivedPIProtocol==PI_PROTOCOL_FLD){
            call Flooding.receive(receivedPIPack);
        }
        else if (receivedPIProtocol==PI_PROTOCOL_IP){
            call IP.receive(receivedPIPack);
        }
    }
    command void PhysicalInterface.ping(char* pingString, uint8_t dest){
        if (strlen(pingString)>PACKET_MAX_PAYLOAD_SIZE){
            dbg(GENERAL_CHANNEL, "Ping is to large to send");
            return;
        }
        call IP.send((uint8_t*)pingString, dest, PROTOCOL_PING);
    }

    event void NeighborDiscovery.destabilized() {}

    event void NeighborDiscovery.restabilized(bool isRemoveNeighbor, int neighborChanged) {}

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