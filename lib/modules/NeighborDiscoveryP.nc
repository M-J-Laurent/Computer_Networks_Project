#include <Timer.h>
#include "../../includes/packet.h"
#include "../../includes/protocol.h"
#include "../../includes/PI_protocols.h"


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

    uses interface PhysicalInterface;
}

implementation{
    //Packet vars
    pack discoveryPack;
    uint16_t sequenceNum=0;
    
    //Statistical Variables
    //alpha = 1/5 = 0.2
    const int alphaNumerator=1;
    const int alphaDenominator=8;

    const int strengthThreshold=70;

    int repliesSinceUpdate=0;
    int attemptedConnects=0;

    // signals
    bool isInitiallyStabilized=FALSE;
    int updatesSinceDestabilization=-1;
    int UPDATES_TO_STABILIZATION=20;
    bool isNeighborRemoved;
    int changedNeighbor;
    
    //functions
    void setPackHeaders(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq);


    command void NeighborDiscovery.findNeighbors(){
        call neighborTimer.startPeriodic(10000+ (call Random.rand16() %300));// forces a loop where the timer is fired every so often so search is called every so often
    }

    task void search(){
        // dbg(NEIGHBOR_CHANNEL, "searching\n");
        sequenceNum++;
        //send to everyone
        setPackHeaders(&discoveryPack,TOS_NODE_ID, AM_BROADCAST_ADDR,1,PROTOCOL_PING,sequenceNum);
        call PhysicalInterface.send(discoveryPack, AM_BROADCAST_ADDR, PI_PROTOCOL_ND);
        
    }

    event void neighborTimer.fired(){ //whenever the timer is called an event is called
        // dbg(NEIGHBOR_CHANNEL, "Neighbor timer fired\n");
        post search();//whenever the event gets called call the task search
    }

    task void updateTable(){
        int i;
        uint32_t* neighborIDS;
        int numOfNeighbors;
        NeighborEntry currentEntry;
        int status;

        int UPDATES_TO_RESTABILIZATION = (int)(UPDATES_TO_STABILIZATION/5);

        neighborIDS=call neighborTable.getKeys();
        numOfNeighbors=call neighborTable.size();
        for (i=0;i<numOfNeighbors;i++){
            currentEntry=call neighborTable.get(neighborIDS[i]);
            //integer algebra version of Exponentialy Weighted Moving Average
            //can be easily proven as equivalent to the normal equation if you represent alpha as n/d and use the distributive property
            currentEntry.Entries[NT_STRENGTH]= (alphaNumerator*(currentEntry.Entries[NT_RESPONDED]*100) + (alphaDenominator-alphaNumerator)*currentEntry.Entries[NT_STRENGTH])/alphaDenominator; 
            // account for the fact that it is possible that you got more than one responce with one round
            currentEntry.Entries[NT_STRENGTH]=(currentEntry.Entries[NT_STRENGTH]>100) ? 100 : currentEntry.Entries[NT_STRENGTH];
            status = (currentEntry.Entries[NT_STRENGTH]>strengthThreshold) ? 1 : 0; //determine status
            if (currentEntry.Entries[NT_STATUS]!=status && isInitiallyStabilized){
                signal NeighborDiscovery.destabilized();
                isNeighborRemoved=(currentEntry.Entries[NT_STATUS]==1);//if it was once 1 and it changed it means we removed it
                changedNeighbor=neighborIDS[i];
                updatesSinceDestabilization=0;
            }
            currentEntry.Entries[NT_STATUS]= status;
            currentEntry.Entries[NT_RESPONDED] = 0; // reset responded
            call neighborTable.insert(neighborIDS[i], currentEntry);
        }
        if(updatesSinceDestabilization>-1 && isInitiallyStabilized){
            updatesSinceDestabilization++;
            if (updatesSinceDestabilization>UPDATES_TO_RESTABILIZATION){
                updatesSinceDestabilization=-1;
                signal NeighborDiscovery.restabilized(isNeighborRemoved,changedNeighbor);
            }
        }
    }
    command void NeighborDiscovery.receive(pack receivedNDPack){
        NeighborEntry currentEntry;
        if (receivedNDPack.protocol==PROTOCOL_PING){ // if discovery packet from a neighbor send a reply packet
            setPackHeaders(&discoveryPack,TOS_NODE_ID, receivedNDPack.src,0,PROTOCOL_PINGREPLY, receivedNDPack.seq);
            call PhysicalInterface.send(discoveryPack, discoveryPack.dest, PI_PROTOCOL_ND);
        }
        else if(receivedNDPack.protocol==PROTOCOL_PINGREPLY){ // if a reply packet from a neighbor update table or add node to table
            if (call neighborTable.contains(receivedNDPack.src)){ // if in table update values
                currentEntry = call neighborTable.get(receivedNDPack.src);
                currentEntry.Entries[NT_CONNECTS]++;
                currentEntry.Entries[NT_RESPONDED]++;
                call neighborTable.insert(receivedNDPack.src, currentEntry);
            }
            else{
                if (call neighborTable.size()==256){   //check if we will exceed our call neighborTable capacity
                    dbg(NEIGHBOR_CHANNEL,"Too many neighbors");
                    return;
                }
                currentEntry.Entries[NT_CONNECTS] = 1;                       //connects
                currentEntry.Entries[NT_RESPONDED] = 1;                      //responded 
                currentEntry.Entries[NT_STRENGTH] = 50;                      //nuetral guestimate of strength
                currentEntry.Entries[NT_STATUS] = (attemptedConnects==1) ? 1 : 0;    //if not a reply from the first 5 probes it is automatically disabled
                call neighborTable.insert(receivedNDPack.src, currentEntry);
            }
            repliesSinceUpdate++;
            if(repliesSinceUpdate==call neighborTable.size()){ //if we have recieved as many replies as we have neighbors assume we either got all replies back or one nieghbor replied twice so one neighbor dropped a packet
                post updateTable();
                repliesSinceUpdate=0;
                attemptedConnects++; //most categorically accurate representation of attempted connects: sequence number will be far ahead of this because of delay in responces 
            }
            if (!isInitiallyStabilized && attemptedConnects>UPDATES_TO_STABILIZATION){
                // call NeighborDiscovery.printNeighbors();
                signal NeighborDiscovery.initialStabilization();
                isInitiallyStabilized=TRUE;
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

        dbg(GENERAL_CHANNEL, "| Neighbor List: %d\n", TOS_NODE_ID);
        dbg(GENERAL_CHANNEL, "| Source | Attempted Connects  |  Connects | Strength |  Status  |\n");
        for (i=0; i<numOfNeighbors; i++){
            currentEntry=call neighborTable.get(neighborIDS[i]);
            status=(currentEntry.Entries[NT_STATUS]) ? " Active " : "Disabled";
            dbg(GENERAL_CHANNEL, "|   %d    |          %d         |    %d     |    %d%%   | %s |\n",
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
    

    


   void setPackHeaders(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
   }
}
