#include <Timer.h>
#include "../../includes/packet.h"
#include <string>

module NeighborDiscoveryP(){
    provides interface NeighborDiscovery;

    uses interface Timer<TMili> as neighborTimer;
    uses interfaces Random;
    uses interface SimpleSend;
    uses interface Receive;
    uses interface Hashmap<uint16_t[3]>;
    uses interface List<uint32_t>;
}
struct hdr {
    int src;
    int dst;
    uint8_t data[0];
};
implementation{
    pack discoverPack;
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);
    uint8_t* payload;
    
    uint16_t sequenceNum=0;

    command void findNeighbors.findNeighbors{
        call neighborTimer.startOneShot(100+ (call Random.rand16() %300)); //calls the timer immediatley and only once
    }
    task void search(){
        //logic: send the msg, if somebody responds, save its id inside table(use simple send)
        call neighborTimer.startPeriodic(100+ (call Random.rand16() %300));// forces a loop where the timer is fired 
        // periodically so it calls the event that calls the task that calls search again
        dbg(NEIGHBOR_CHANNEL, "packet sent at: ");
        sequenceNum+=1;
        makePack(&discoverPack,TOS_NODE_ID, AM_BROADCAST_ADDR,0,4,sequenceNum, payload, 0)
        call SimpleSend.send(&discoverPack, AM_BROADCAST_ADDR)
        
    }
    event void neighborTimer.fired(){ //whenever the timer is called an event is called
        post search();//whenever the event gets called call the task serach
    }
    task void updateTable(pack* ping){
        //hashtable is structured as follows src:{numAttempts, numConnections, connectionStrength}
        if(!(call Hashmap.contains((uint32_t)ping->src))){
            uint16_t data[3]={sequenceNum,1,(uint16_t)((1/sequenceNum)*100)};
            call Hashmap.insert((uint32_t)ping->src, data);
        }
        else{
            uint16_t data[3]=call Hashmap.get((uint32_t)ping->src);
            data[2]+=1;
            data[3]=(((data[3]/100)*data[1])+1)/(ping->seq);
            data[1]=ping->seq;
        }
    }

    event message_t* Receive.receive(message_t* msg, void* payload, uint8_t len){
    dbg(NEIGHBOR_CHANNEL, "Packet Received\n");
      if(len==sizeof(pack)){
        pack* myMsg=(pack*) payload;
        if (myMsg->payload[0]==78 && myMsg->payload[1]==82){//comfirm that the packet is a responce to our search
            post updateTable(myMsg);
            return msg;
        }
      }
      dbg(NEIGHBOR_CHANNEL, "Unknown Packet Type %d\n", len);
      return msg;
   }

    

    command void findNeighbors.printNeighbors(){
        //implement something that takes the table from search and prints it
        dbg(NEIGHBOR_CHANNEL, "Neighbor List")
        dbg(NEIGHBOR_CHANNEL, "Key | Attempted Connects | Connects | Strength |")
        int numKeys=(int)call Hashmap.size();
        uint32_t keys=call Hashmap.getKeys();
        for (int i=0; i<numKeys; i+=1){
            int* data[3]= (int)call Hashmap.get(keys[i])
            int CurrentKey=(int)keys[i];
            dbg(NEIGHBOR_CHANNEL, "%d: |         %d         |    %d    |    %d    |", CurrentKey, data[0], data[1], data[2]);
        }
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
