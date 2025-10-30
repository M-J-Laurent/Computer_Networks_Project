/*
 * ANDES Lab - University of California, Merced
 * This class provides the basic functions of a network node.
 *
 * @author UCM ANDES Lab
 * @date   2013/09/03
 *
 */
#include <Timer.h>
#include "includes/command.h"
#include "includes/packet.h"
#include "includes/CommandMsg.h"
#include "includes/sendInfo.h"
#include "includes/channels.h"

#include "../../includes/LinkLayerProtocols.h"
#include <string.h>

module Node{
   uses interface Boot;

   uses interface SplitControl as AMControl;
   uses interface Receive;

   uses interface SimpleSend as Sender;

   uses interface CommandHandler;


   uses interface NeighborDiscovery;
   uses interface LinkStateRouting;
   uses interface LinkLayer;
}

implementation{
   pack sendPackage;

   // Prototypes
   void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);

   event void Boot.booted(){
      call AMControl.start();

      //start neighbor discovery at boot time
      call NeighborDiscovery.findNeighbors();


      dbg(GENERAL_CHANNEL, "Booted\n");
   }

   event void AMControl.startDone(error_t err){
      if(err == SUCCESS){
         dbg(GENERAL_CHANNEL, "Radio On\n");
      }else{
         //Retry until successful
         call AMControl.start();
      }
   }

   event void AMControl.stopDone(error_t err){}

   event message_t* Receive.receive(message_t* msg, void* payload, uint8_t len){
      pack* myMsg;
      if(len==sizeof(pack)){
         myMsg=(pack*) payload;
         // dbg(FLOODING_CHANNEL, "recieved packet protocol is %d\n", myMsg->payload[0]);
         call LinkLayer.receive(myMsg);
         return msg;
      }
      dbg(GENERAL_CHANNEL, "Unknown Packet Type %d\n", len);
      return msg;
   }


   event void CommandHandler.ping(uint16_t destination, uint8_t *payload){
      uint8_t buffer[PACKET_MAX_PAYLOAD_SIZE];
      dbg(GENERAL_CHANNEL, "PING EVENT \n");
      
      memcpy(buffer,payload,strlen((char*)payload)+1);
      makePack(&sendPackage, TOS_NODE_ID, destination, 20, 0, 0, buffer, PACKET_MAX_PAYLOAD_SIZE);
      call LinkLayer.send(LL_PROTOCOL_PING, &sendPackage, destination);
   }

   event void CommandHandler.printNeighbors(){
      call NeighborDiscovery.printNeighbors();
   }

   event void CommandHandler.printRouteTable(){
      call LinkStateRouting.printRoutingTable();
   }

   event void CommandHandler.printLinkState(){}

   event void CommandHandler.printDistanceVector(){}

   event void CommandHandler.setTestServer(){}

   event void CommandHandler.setTestClient(){}

   event void CommandHandler.setAppServer(){}

   event void CommandHandler.setAppClient(){}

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
