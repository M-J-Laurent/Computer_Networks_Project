#include <Timer.h>
#include "../../includes/packet.h"

module NeighborDiscoveryP{
    provides interface NeighborDiscovery;

    uses interface Timer<TMilli> as neighborTimer;
    uses interface Random;
    uses interface SimpleSend;
}

implementation{
    //Packet vars
    pack discoveryPack;

    uint8_t payloadSearch[3]={'N','D','S'};
    uint8_t payloadReply[3]={'N','D','R'};
    uint16_t sequenceNum=0;

    //Table vars
    int NeighborTable[100][5];//[neighborID, connects, responded, strength, status]
    int numOfNeighbors=0;
    
    //Statistical Variables
    //alpha = 1/5 = 0.2
    const int alphaNumerator=1;
    const int alphaDenomenator=5;

    const int strengthThreshold=70;

    int repliesSinceUpdate=0;
    int attemptedConnects=0;
    
    //functions
    void updateTable();
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);


    command void NeighborDiscovery.findNeighbors(){
        call neighborTimer.startPeriodic(100+ (call Random.rand16() %300));// forces a loop where the timer is fired every so often so search is called every so often
    }

    task void search(){
        sequenceNum++;
        //send to everyone
        makePack(&discoveryPack,TOS_NODE_ID, AM_BROADCAST_ADDR,0,0,sequenceNum, payloadSearch, 3);
        call SimpleSend.send(discoveryPack, AM_BROADCAST_ADDR);
        
    }

    event void neighborTimer.fired(){ //whenever the timer is called an event is called
        post search();//whenever the event gets called call the task search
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

        if (recieveType=='S'){ // if discovery packet from a neighbor send a reply packet
            makePack(&discoveryPack,TOS_NODE_ID, recieveSrc,0,1,recieveSeq, payloadReply, 3);
            call SimpleSend.send(discoveryPack, recieveSrc);
        }
        else if (recieveType=='R'){ // if a reply packet from a neighbor update table or add node to table
            neighborIndex=-1;
            for (i=0; i<numOfNeighbors;i++){ // search for the neighbor in table
                if(NeighborTable[i][0]==recieveSrc){
                    neighborIndex=i;
                    break;
                }
            }
            if(neighborIndex==-1){  //if not already in table add it
                if (numOfNeighbors==100){   //check if we will exceed our NeighborTable capacity
                    dbg(NEIGHBOR_CHANNEL,"Too many neighbors");
                    return;
                }
                NeighborTable[numOfNeighbors][0] = recieveSrc;
                NeighborTable[numOfNeighbors][1] = 1;                       //connects
                NeighborTable[numOfNeighbors][2] = 1;                       //responded 
                NeighborTable[numOfNeighbors][3] = 50;                      //nuetral guestimate of strength
                NeighborTable[numOfNeighbors][4] = (recieveSeq<5) ? 1 : 0;  //if not a reply from the first 5 probes it is automatically disabled
                numOfNeighbors++;
            }
            else{// if in table update values
                NeighborTable[neighborIndex][1]++;
                NeighborTable[neighborIndex][2]++;
            }
            repliesSinceUpdate++;
            if(repliesSinceUpdate==numOfNeighbors){ //if we have recieved as many replies as we have neighbors assume we either got all replies back or one nieghbor replied twice so one neighbor dropped a packet
                updateTable();
                repliesSinceUpdate=0;
                attemptedConnects+=1; //most categorically accurate representation of attempted connects: sequence number will be far ahead of this because of delay in responces 
            }
        }
        
    }

    command void NeighborDiscovery.printNeighbors(){
        int i;
        char* status;
        dbg(NEIGHBOR_CHANNEL, "| Neighbor List: %d\n", TOS_NODE_ID);
        dbg(NEIGHBOR_CHANNEL, "| Source | Attempted Connects  |  Connects | Strength |  Status  |\n");
        for (i=0; i<numOfNeighbors; i++){
            status=(NeighborTable[i][4]) ? " Active " : "Disabled";
            dbg(NEIGHBOR_CHANNEL, "|   %d    |          %d         |    %d     |    %d%%   | %s |\n",
                                NeighborTable[i][0], attemptedConnects, NeighborTable[i][1], NeighborTable[i][3], status);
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
        for (i=0;i<numOfNeighbors;i++){
            //integer algebra version of Exponentialy Weighted Moving Average
            //can be easily proven as equivalent to the normal equation if you represent alpha as n/d and use the distributive property
            NeighborTable[i][3]= (alphaNumerator*(NeighborTable[i][2]*100) + (alphaDenomenator-alphaNumerator)*NeighborTable[i][3])/alphaDenomenator; 
            NeighborTable[i][3]=(NeighborTable[i][3]>100) ? 100 : NeighborTable[i][3]; // account for the fact that it is possible that you got more than one responce with one round
            NeighborTable[i][4]=(NeighborTable[i][3]>strengthThreshold) ? 1 : 0; //determine status
            NeighborTable[i][2] = 0; // reset responded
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
