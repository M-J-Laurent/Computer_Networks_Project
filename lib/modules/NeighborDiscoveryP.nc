#include <Timer.h>
#include "../../includes/packet.h"
#include "../../includes/protocol.h"


typedef struct {
    uint8_t Entries[4];
} NeighborEntry;

enum NeighborVals{
    NT_CONNECTS,
    NT_RESPONDED,
    NT_STRENGTH,
    NT_STATUS
};

module NeighborDiscoveryP{
    provides interface NeighborDiscovery;

    uses interface Timer<TMilli> as neighborTimer;
    uses interface Random;
    uses interface Hashmap<NeighborEntry> as neighborTable;

    uses interface LinkLayer;
}

implementation{
    //Packet vars
    pack discoveryPack;
    uint16_t sequenceNum=0;
    uint8_t neighborPayload[0];
    
    //Statistical Variables
    //alpha = 1/10 = 0.1
    const int alphaNumerator=1;
    const int alphaDenomenator=10;

    const int strengthThreshold=70;

    int repliesSinceUpdate=0;
    int attemptedConnects=0;

    // signals
    bool isInitialyStabalized=0;
    int updatesSinceDestabilization=-1;
    const int updatesToStabilization=15;
    
    //functions
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);


    command void NeighborDiscovery.findNeighbors(){
        call neighborTimer.startPeriodic(10000+ (call Random.rand16() %300));// forces a loop where the timer is fired every so often so search is called every so often
    }

    task void search(){
        sequenceNum++;
        //send to everyone
        makePack(&discoveryPack,TOS_NODE_ID, AM_BROADCAST_ADDR,1,PROTOCOL_PING,sequenceNum, (uint8_t*)neighborPayload, 0);
        call LinkLayer.send(LL_PROTOCOL_ND, &discoveryPack, AM_BROADCAST_ADDR);
        
    }

    event void neighborTimer.fired(){ //whenever the timer is called an event is called
        post search();//whenever the event gets called call the task search
    }

    task void updateTable(){
        int i;
        uint32_t* neighborIDS;
        int numOfNeighbors;
        NeighborEntry currentEntry;
        int status;

        neighborIDS=call neighborTable.getKeys();
        numOfNeighbors=call neighborTable.size();
        for (i=0;i<numOfNeighbors;i++){
            currentEntry=call neighborTable.get(neighborIDS[i]);
            //integer algebra version of Exponentialy Weighted Moving Average
            //can be easily proven as equivalent to the normal equation if you represent alpha as n/d and use the distributive property
            currentEntry.Entries[NT_STRENGTH]= (alphaNumerator*(currentEntry.Entries[NT_RESPONDED]*100) + (alphaDenomenator-alphaNumerator)*currentEntry.Entries[NT_STRENGTH])/alphaDenomenator; 
            // account for the fact that it is possible that you got more than one responce with one round
            currentEntry.Entries[NT_STRENGTH]=(currentEntry.Entries[NT_STRENGTH]>100) ? 100 : currentEntry.Entries[NT_STRENGTH];
            status = (currentEntry.Entries[NT_STRENGTH]>strengthThreshold) ? 1 : 0; //determine status
            if (currentEntry.Entries[NT_STATUS]==!status){
                signal NeighborDiscovery.destabilized();
                updatesSinceDestabilization=0;
            }
            currentEntry.Entries[NT_STATUS]= status;
            currentEntry.Entries[NT_RESPONDED] = 0; // reset responded
            call neighborTable.insert(neighborIDS[i], currentEntry);
        }
        if(updatesSinceDestabilization>-1){
            updatesSinceDestabilization++;
            if (updatesSinceDestabilization>updatesToStabilization){
                updatesSinceDestabilization=-1;
                signal NeighborDiscovery.restabilized();
            }
        }
    }
    command void NeighborDiscovery.receiveDiscovery(pack* recievedPack){
        uint16_t recieveType;
        uint16_t recieveSrc, recieveSeq;
        NeighborEntry currentEntry;

        //save values from packet
        recieveType=recievedPack->protocol;
        recieveSrc=recievedPack->src;
        recieveSeq=recievedPack->seq;

        if (recieveType==PROTOCOL_PING){ // if discovery packet from a neighbor send a reply packet
            makePack(&discoveryPack,TOS_NODE_ID, recieveSrc,0,PROTOCOL_PINGREPLY, recieveSeq, neighborPayload, 0);
            call LinkLayer.send(LL_PROTOCOL_ND, &discoveryPack, recieveSrc);
        }
        else if(recieveType==PROTOCOL_PINGREPLY){ // if a reply packet from a neighbor update table or add node to table
            if (call neighborTable.contains(recieveSrc)){ // if in table update values
                currentEntry = call neighborTable.get(recieveSrc);
                currentEntry.Entries[NT_CONNECTS]++;
                currentEntry.Entries[NT_RESPONDED]++;
                call neighborTable.insert(recieveSrc, currentEntry);
            }
            else{
                if (call neighborTable.size()==100){   //check if we will exceed our call neighborTable capacity
                    dbg(NEIGHBOR_CHANNEL,"Too many neighbors");
                    return;
                }
                currentEntry.Entries[NT_CONNECTS] = 1;                       //connects
                currentEntry.Entries[NT_RESPONDED] = 1;                      //responded 
                currentEntry.Entries[NT_STRENGTH] = 50;                      //nuetral guestimate of strength
                currentEntry.Entries[NT_STATUS] = (attemptedConnects==1) ? 1 : 0;    //if not a reply from the first 5 probes it is automatically disabled
                call neighborTable.insert(recieveSrc, currentEntry);
            }
            repliesSinceUpdate++;
            if(repliesSinceUpdate==call neighborTable.size()){ //if we have recieved as many replies as we have neighbors assume we either got all replies back or one nieghbor replied twice so one neighbor dropped a packet
                post updateTable();
                repliesSinceUpdate=0;
                attemptedConnects++; //most categorically accurate representation of attempted connects: sequence number will be far ahead of this because of delay in responces 
            }
            if (!isInitialyStabalized && attemptedConnects>5){
                signal NeighborDiscovery.initialStabilization();
                isInitialyStabalized=1;
            }
        }
        
    }

    command void NeighborDiscovery.printNeighbors(){
        int i;
        char* status;
        uint32_t* neighborIDS;
        int numOfNeighbors;
        NeighborEntry currentEntry;

        neighborIDS=call neighborTable.getKeys();
        numOfNeighbors=call neighborTable.size();

        dbg(NEIGHBOR_CHANNEL, "| Neighbor List: %d\n", TOS_NODE_ID);
        dbg(NEIGHBOR_CHANNEL, "| Source | Attempted Connects  |  Connects | Strength |  Status  |\n");
        for (i=0; i<numOfNeighbors; i++){
            currentEntry=call neighborTable.get(neighborIDS[i]);
            status=(currentEntry.Entries[NT_STATUS]) ? " Active " : "Disabled";
            dbg(NEIGHBOR_CHANNEL, "|   %d    |          %d         |    %d     |    %d%%   | %s |\n",
                            neighborIDS[i], attemptedConnects, currentEntry.Entries[NT_CONNECTS], currentEntry.Entries[NT_STRENGTH], status);
        }
    }


    //commands for retrieving neighbor information
    command int NeighborDiscovery.getNeighborField(int neighborTableIndex, int field){
        return (call neighborTable.get(neighborTableIndex)).Entries[field];
    }
    command int NeighborDiscovery.getNeighborTableSize(){
        return call neighborTable.size();
    }
    command uint32_t* NeighborDiscovery.getNeighborTableKeys(){
        return call neighborTable.getKeys();
    }
    command bool NeighborDiscovery.isNeighborActive(int neighborTableIndex){
        return ((call neighborTable.get(neighborTableIndex)).Entries[NT_STATUS]==1) ? 1 : 0;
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
