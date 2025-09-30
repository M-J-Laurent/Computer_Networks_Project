#include <Timer.h>
#include "../../includes/packet.h"

module NeighborDiscoveryP{
    provides interface NeighborDiscovery;

    uses interface Timer<TMilli> as neighborTimer;
    uses interface Random;
    uses interface SimpleSend;
}

implementation{
    pack discoveryPack;
    pack* recievedDiscoveryPack;

    uint8_t payloadSearch[3]={'N','D','S'};
    uint8_t payloadReply[3]={'N','D','R'};
    uint16_t sequenceNum=0;
    uint16_t lastprint=0;

    int NeighborTable[100][4];//[neighborID, connects, strength, status]
    int numOfNeighbors=0;

    int strengthThreshold=20;

    

    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);
    
    
    


    command void NeighborDiscovery.findNeighbors(){
        call neighborTimer.startOneShot(100+ (call Random.rand16() %300)); //calls the timer immediatley and only once
    }
    task void search(){
        //logic: send the msg, if somebody responds, save its id inside table(use simple send)
        call neighborTimer.startPeriodic(100+ (call Random.rand16() %300));// forces a loop where the timer is fired 
        // periodically so it calls the event that calls the task that calls search again
    
        sequenceNum+=1;
        makePack(&discoveryPack,TOS_NODE_ID, AM_BROADCAST_ADDR,0,0,0, payloadSearch, 3);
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
            if(NeighborTable[i][0]==recievedDiscoveryPack->src){
                contains=TRUE;
                neighborIndex=i;
                break;
            }
            NeighborTable[i][2]=(NeighborTable[i][1]/((float)sequenceNum))*100;
            NeighborTable[i][3]=(NeighborTable[i][2]>strengthThreshold) ? 1 : 0;
        }
        if(!contains){//if not already in table add it
            NeighborTable[numOfNeighbors][0] = recievedDiscoveryPack->src;
            NeighborTable[numOfNeighbors][1] = 1;
            NeighborTable[numOfNeighbors][2] = (int)((1.0 / sequenceNum) * 100);
            NeighborTable[numOfNeighbors][3] = (sequenceNum==1) ? 1 : 0;
            numOfNeighbors++;

        }
        else{// if in table update values
            NeighborTable[neighborIndex][1]+=1;
            NeighborTable[neighborIndex][2]=(NeighborTable[neighborIndex][1]/((float)sequenceNum))*100;
            NeighborTable[neighborIndex][3]=(NeighborTable[neighborIndex][2]>strengthThreshold) ? 1 : 0;
        }
    }

    
    command void NeighborDiscovery.receiveDiscovery(pack* recievedPack){
        if ((char)recievedPack->payload[2]=='S'){
            makePack(&discoveryPack,TOS_NODE_ID, recievedPack->src,0,1,0, payloadReply, 3);
            call SimpleSend.send(discoveryPack, recievedPack->src);
        }
        else if ((char)recievedPack->payload[2]=='R'){
            recievedDiscoveryPack=recievedPack;
            post updateTable();
        }
        if (sequenceNum-lastprint>10){
            // call NeighborDiscovery.printNeighbors();
            lastprint=sequenceNum;
        }
    }

    command void NeighborDiscovery.printNeighbors(){
        int i;
        char* status;
        dbg(NEIGHBOR_CHANNEL, "| Neighbor List: %d\n", TOS_NODE_ID);
        dbg(NEIGHBOR_CHANNEL, "| Source | Attempted Connects  |  Connects | Strength |  Status  |\n");
        for (i=0; i<numOfNeighbors; i++){
            status=(NeighborTable[i][3]) ? "Active  " : "Disabled";
            dbg(NEIGHBOR_CHANNEL, "|   %d    |          %d         |    %d     |    %d%%   | %s |\n",
                                NeighborTable[i][0], sequenceNum, NeighborTable[i][1], NeighborTable[i][2], status);
        }
    }

    command int NeighborDiscovery.getNeighborField(int index, int field){
        return NeighborTable[index][field];
    }

    command int NeighborDiscovery.getNeighborTableSize(){
        return numOfNeighbors;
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
