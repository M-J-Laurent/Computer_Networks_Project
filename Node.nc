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

#include "../../includes/PI_protocols.h"
#include <string.h>

module Node{
   uses interface Boot;

   uses interface SplitControl as AMControl;
   uses interface Receive;

   uses interface SimpleSend as Sender;

   uses interface CommandHandler;


   uses interface NeighborDiscovery;
   uses interface Flooding;
   uses interface LinkStateRouting;
   uses interface TCP;
   uses interface SocketApplication;

   uses interface PhysicalInterface;
}

implementation{
   pack sendPackage;

   // Prototypes
   void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);

   event void Boot.booted(){
      call AMControl.start();

      //start neighbor discovery at boot time
      call NeighborDiscovery.findNeighbors();
      call TCP.boot();
      call Flooding.boot();
      call SocketApplication.boot();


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
         call PhysicalInterface.receive(*myMsg);
         return msg;
      }
      dbg(GENERAL_CHANNEL, "Unknown Packet Type %d\n", len);
      return msg;
   }


   event void CommandHandler.ping(uint16_t destination, uint8_t *payload){
      uint8_t buffer[PACKET_MAX_PAYLOAD_SIZE];

      dbg(GENERAL_CHANNEL, "PING EVENT \n");

      memcpy(buffer,payload,strlen((char*)payload)+1);
      call PhysicalInterface.ping((char*)buffer, destination);
   }

   event void CommandHandler.printNeighbors(){
      call NeighborDiscovery.printNeighbors();
   }

   event void CommandHandler.printRouteTable(){
      call LinkStateRouting.printRoutingTable();
   }

   event void CommandHandler.printLinkState(){}

   event void CommandHandler.printDistanceVector(){}

   event void CommandHandler.setTestServer(uint16_t srcPort){
      call TCP.establishSocketServer(srcPort);
   }

   event void CommandHandler.setTestClient(uint16_t destAddr, uint16_t srcPort, uint16_t destPort, uint16_t transfer){
      uint16_t payload[511]; //allows for a transfer of up to 511 uint16_t values for a total of 1022 bytes
      uint16_t i;
      //need to change this where we establish the client and put the payload in the send buffer
      if (transfer > 511){
         dbg(GENERAL_CHANNEL, "Transfer number too large, max is 511\n");
         return;
      }
      for (i=0; i<transfer; i++){
         payload[i]=i;
      }
      call TCP.establishSocketClientAndBuffer(destAddr, srcPort, destPort, payload, transfer*2);
   }

   event void CommandHandler.closeTestClient(uint16_t destAddr, uint16_t srcPort, uint16_t destPort){
      call TCP.closeConnection(srcPort, destAddr, destPort);
      call TCP.printBufferAsINT(srcPort, destAddr, destPort, TRUE);
   }

   event void CommandHandler.setAppServer(){}

   event void CommandHandler.setAppClient(){}

   event void TCP.connected(ConTup_t connection){}
   event void TCP.dataReceived(ConTup_t connection, int length){}
   event void TCP.closed(ConTup_t connection){}

   event void CommandHandler.startServerApp(){
      call SocketApplication.startServerApp();
   }

   event void CommandHandler.login(uint8_t port, char* username){
      call SocketApplication.hello(port, username);
   }
   event void CommandHandler.msg(char* message){
      call SocketApplication.BroadCast(message);
   }
   event void CommandHandler.whisper(char* destUsr, char* message){
      call SocketApplication.Whisper(destUsr, message);
   }
   event void CommandHandler.listUsers(){
      call SocketApplication.ListUsers();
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
