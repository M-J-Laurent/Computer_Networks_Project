#include <Timer.h>
#include "../../includes/packet.h"

module NeighborDiscoveryP{
    provides interface NeighborDiscovery;

    uses interface Timer<TMilli> as neighborTimer;
    uses interface Random;
    uses interface SimpleSend;
    uses interface Receive;
}

implementation{
    pack discoveryPack;
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);
    uint8_t Payload[2]={'N','D'};
    int NeighborTable[100][4];
    int numOfNeighbors=0;
    uint16_t sequenceNum=0;


    pack* ping;

    command void NeighborDiscovery.findNeighbors(){
        call neighborTimer.startOneShot(100+ (call Random.rand16() %300)); //calls the timer immediatley and only once
    }
    task void search(){
        //logic: send the msg, if somebody responds, save its id inside table(use simple send)
        call neighborTimer.startPeriodic(100+ (call Random.rand16() %300));// forces a loop where the timer is fired 
        // periodically so it calls the event that calls the task that calls search again
    
        sequenceNum+=1;
        makePack(&discoveryPack,TOS_NODE_ID, AM_BROADCAST_ADDR,0,4,sequenceNum, Payload, 2);
        call SimpleSend.send(discoveryPack, AM_BROADCAST_ADDR);
        
    }
    event void neighborTimer.fired(){ //whenever the timer is called an event is called
        post search();//whenever the event gets called call the task serach
    }
    task void updateTable(){
        bool contains=FALSE;
        int neighborIndex;
        int i=0;
        for (i=0; i<numOfNeighbors;i++){ // search for the neighbor in table
            if(NeighborTable[i][0]==ping->src){
                contains=TRUE;
                neighborIndex=i;
                break;
            }
        }
        if(!contains){//if not already in table add it
            NeighborTable[numOfNeighbors][0] = ping->src;
            NeighborTable[numOfNeighbors][1] = ping->seq;
            NeighborTable[numOfNeighbors][2] = 1;
            NeighborTable[numOfNeighbors][3] = (int)((1.0 / ping->seq) * 100);
            numOfNeighbors++;

        }
        else{// if in table update values
            NeighborTable[neighborIndex][1]=ping->seq;
            NeighborTable[neighborIndex][2]+=1;
            NeighborTable[neighborIndex][3]=(NeighborTable[neighborIndex][2]/((float)NeighborTable[neighborIndex][1]))*100;
        }
        call NeighborDiscovery.printNeighbors();
    }

    event message_t* Receive.receive(message_t* msg, void* payload, uint8_t len){
      if(len==sizeof(pack)){
        pack* myMsg=(pack*) payload;
        if ((char)myMsg->payload[0]=='N' && (char)myMsg->payload[1]=='D'){//comfirm that the packet is a responce to our search
            // dbg(NEIGHBOR_CHANNEL, "Neighbor Packet Received\n");
            ping=myMsg;
            post updateTable();
        }
        return msg;
      }
      dbg(NEIGHBOR_CHANNEL, "Unknown Packet Type %d\n", len);
      return msg;
   }
    

    command void NeighborDiscovery.printNeighbors(){
        int i=0;
        dbg(NEIGHBOR_CHANNEL, " Neighbor List: %d\n", TOS_NODE_ID);
        dbg(NEIGHBOR_CHANNEL, "| Source | Attempted Connects | Connects | Strength |\n");
        for (i; i<numOfNeighbors; i++){
            dbg(NEIGHBOR_CHANNEL, "|   %d    |          %d         |    %d    |    %d    |\n",
                                NeighborTable[i][0], NeighborTable[i][1], NeighborTable[i][2], NeighborTable[i][3]);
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
