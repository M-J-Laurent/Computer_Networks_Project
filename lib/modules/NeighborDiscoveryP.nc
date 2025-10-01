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

    uint8_t payloadSearch[3]={'N','D','S'};
    uint8_t payloadReply[3]={'N','D','R'};
    uint16_t sequenceNum=0;

    int NeighborTable[100][7];//[neighborID, attempts, connects, strength, expectedReplySeq, replyStrength, status]
    int numOfNeighbors=0;

    

    
    void updateTable();
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);

    //Statistical Variables
    //alpha = 1/4 = 0.25
    const int alphaNumerator=1;
    const int alphaDenomenator=10;

    const int strengthThreshold=20;
    
    
    


    command void NeighborDiscovery.findNeighbors(){
        call neighborTimer.startOneShot(100+ (call Random.rand16() %300)); //calls the timer immediatley and only once
    }
    task void search(){
        int i;
        //logic: send the msg, if somebody responds, save its id inside table(use simple send)
        call neighborTimer.startPeriodic(100+ (call Random.rand16() %300));// forces a loop where the timer is fired 
        // periodically so it calls the event that calls the task that calls search again
    

        updateTable();

        sequenceNum++;
        for (i=0; i<numOfNeighbors;i++){
            NeighborTable[i][4]=sequenceNum;
            NeighborTable[i][5]=0;
        }

        makePack(&discoveryPack,TOS_NODE_ID, AM_BROADCAST_ADDR,0,0,sequenceNum, payloadSearch, 3);
        call SimpleSend.send(discoveryPack, AM_BROADCAST_ADDR);
        
    }

    event void neighborTimer.fired(){ //whenever the timer is called an event is called
        post search();//whenever the event gets called call the task serach
    }
    

    
    command void NeighborDiscovery.receiveDiscovery(pack* recievedPack){
        char recieveType;
        uint16_t recieveSrc, recieveSeq;
        int i;
        int neighborIndex;

        //save values from packet
        recieveType=(char)recievedPack->payload[2];
        recieveSrc=recievedPack->src;
        recieveSeq=recievedPack->seq;


        if (recieveType=='S'){
            makePack(&discoveryPack,TOS_NODE_ID, recieveSrc,0,1,recieveSeq, payloadReply, 3);
            call SimpleSend.send(discoveryPack, recieveSrc);
        }
        else if (recieveType=='R'){
            neighborIndex=-1;
            for (i=0; i<numOfNeighbors;i++){ // search for the neighbor in table
                if(NeighborTable[i][0]==recieveSrc){
                    neighborIndex=i;
                    break;
                }
            }
            if(neighborIndex==-1){//if not already in table add it
                if (numOfNeighbors==100){//check if we will exceed our NeighborTable capacity
                    dbg(NEIGHBOR_CHANNEL,"Too many neighbors");
                    return;
                }
                NeighborTable[numOfNeighbors][0] = recieveSrc;
                NeighborTable[numOfNeighbors][1] = 0;   //incremented by probes
                NeighborTable[numOfNeighbors][2] = 0;   //incremented by probes
                NeighborTable[numOfNeighbors][3] = 50;  //nuetral guestimate of strength
                NeighborTable[numOfNeighbors][4] = recieveSeq; //expected a reply from this exact reply and we will increment when probing
                NeighborTable[numOfNeighbors][5] = 100; //we did get a reply
                NeighborTable[numOfNeighbors][6] = (recieveSeq<5) ? 1 : 0; //if not a reply from the first 5 probes it is automatically disabled
                numOfNeighbors++;
            }
            else{// if in table update values
                if(recieveSeq == NeighborTable[neighborIndex][4]){ //reply to correct sequence
                    NeighborTable[neighborIndex][5] = 100;
                }
                else if(recieveSeq < NeighborTable[neighborIndex][4]){ //reply from a later sequence than expected
                    NeighborTable[neighborIndex][5] = (100/(NeighborTable[neighborIndex][4]-recieveSeq+1));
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
            status=(NeighborTable[i][6]) ? " Active " : "Disabled";
            dbg(NEIGHBOR_CHANNEL, "|   %d    |          %d         |    %d     |    %d%%   | %s |\n",
                                NeighborTable[i][0], NeighborTable[i][1], NeighborTable[i][2], NeighborTable[i][3], status);
        }
    }

    command int NeighborDiscovery.getNeighborField(int index, int field){
        return NeighborTable[index][field];
    }

    command int NeighborDiscovery.getNeighborTableSize(){
        return numOfNeighbors;
    }

    void updateTable(){
        int i;
        bool responded;
        for (i=0;i<numOfNeighbors;i++){
            
            NeighborTable[i][1]++;// increase attempts
            if (NeighborTable[i][5] > 0) NeighborTable[i][2]++;//if a responce was detected increase connections

            //integer algebra version of Exponentialy Weighted Moving Average
            NeighborTable[i][3]= (alphaNumerator*NeighborTable[i][5] + (alphaDenomenator-alphaNumerator)*NeighborTable[i][3])/alphaDenomenator;
            NeighborTable[i][6]=(NeighborTable[i][3]>strengthThreshold) ? 1 : 0;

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
