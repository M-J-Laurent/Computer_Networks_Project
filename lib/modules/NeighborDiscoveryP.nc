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

    int NeighborTable[100][7];//[neighborID, attempts, connects, strength, expectedReplySeq, replyStrength, status]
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
    
        sequenceNum++;
        makePack(&discoveryPack,TOS_NODE_ID, AM_BROADCAST_ADDR,0,0,sequenceNum, payloadSearch, 3);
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
        if(neighborIndex!=-1){//if not already in table add it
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
        int neighborIndex;
        if ((char)recievedPack->payload[2]=='S'){
            makePack(&discoveryPack,TOS_NODE_ID, recievedPack->src,0,1,recievedPack->seq, payloadReply, 3);
            call SimpleSend.send(discoveryPack, recievedPack->src);
        }
        else if ((char)recievedPack->payload[2]=='R'){
            recievedDiscoveryPack=recievedPack;
            neighborIndex=-1;
            for (i=0; i<numOfNeighbors;i++){ // search for the neighbor in table
                if(NeighborTable[i][0]==recievedDiscoveryPack->src){
                    neighborIndex=i;
                    break;
            }
            }
            if(neighborIndex!=-1){//if not already in table add it
                if (numOfNeighbors==100){//check if we will exceed our NeighborTable capacity
                    dbg(NEIGHBOR_CHANNEL,"Too many neighbors");
                    return;
                }
                NeighborTable[numOfNeighbors][0] = recievedDiscoveryPack->src;
                NeighborTable[numOfNeighbors][1] = 0;   //incremented by probes
                NeighborTable[numOfNeighbors][2] = 0;   //incremented by probes
                NeighborTable[numOfNeighbors][3] = 50;  //nuetral guestimate
                NeighborTable[numOfNeighbors][4] = recievedPack->seq; //expected a reply from this exact reply and we will increment when probing
                NeighborTable[numOfNeighbors][5] = 100; //we did get a reply
                NeighborTable[numOfNeighbors][6] = (recievedPack->seq<5) ? 1 : 0; //if not a reply from the first 5 probes it is automatically disabled
                numOfNeighbors++;
            }
            else{// if in table update values
                if(recievedPack->seq == NeighborTable[numOfNeighbors][4]){ //reply on time
                    NeighborTable[numOfNeighbors][5] = 100;
                }
                else if(recievedPack->seq >= NeighborTable[numOfNeighbors][4]){
                    NeighborTable[numOfNeighbors][5] = (1.0/(recievedPack->seq-NeighborTable[numOfNeighbors][4]))*100;
                }
            }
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
