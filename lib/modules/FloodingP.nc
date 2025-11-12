#include <Timer.h>

#include "../../includes/packet.h"

module FloodingP{
    provides interface Flooding;

    uses interface NeighborDiscovery;
    uses interface LinkStateRouting;


    uses interface PhysicalInterface;
}

implementation{
    typedef struct FLDhdr{
        uint8_t from;
        uint8_t FLDpayload[0];
    }FLDhdr;

    
    enum FLDCacheIndex{
        ORIGIN,
        SEQUENCE,
        FROM
    };

    //packet variables
    pack floodProcessQueue[256];
    int lengthOfProcessQueue=0;
    uint16_t sequenceNum=0;
    FLDhdr* floodPayload;
    
    //Cache
    uint16_t floodCache[256][3];//[ORIGIN, SEQUENCE, FROM]
    int floodCacheSize=0;
    
    //funcs
    void setPackHeaders(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq);

    task void processFloodPackets(){
        pack currentPackToProcess;
        while(lengthOfProcessQueue>0){
            currentPackToProcess= call Flooding.removePackFromQueue();
            call Flooding.flood(currentPackToProcess);
        }
    }


    command void Flooding.send(uint8_t* payloadToFLD, uint16_t dest, uint16_t protocol){
        pack floodPack;

        //copy data
        memcpy(&(floodPack.payload[sizeof(FLDhdr)]),payloadToFLD,PACKET_MAX_PAYLOAD_SIZE-sizeof(FLDhdr));

        dbg(FLOODING_CHANNEL, "Flood send command received at origin %d\n",TOS_NODE_ID);

        //set header info
        setPackHeaders(&floodPack,TOS_NODE_ID,dest,256, protocol, sequenceNum);

        floodPayload=(FLDhdr*)floodPack.payload;

        floodCache[floodCacheSize][ORIGIN]=TOS_NODE_ID;
        floodCache[floodCacheSize][SEQUENCE]=sequenceNum;
        floodCache[floodCacheSize][FROM]=TOS_NODE_ID;
        floodCacheSize=(floodCacheSize+1)%256;             //directly prevents cache overflow and indirectly although not perfectly gets rid of old cache
        sequenceNum++;

        if (lengthOfProcessQueue==256) {
            dbg(FLOODING_CHANNEL, "To many flood packets to process dropping packets.");
            return;
        }
        floodProcessQueue[lengthOfProcessQueue]=floodPack;
        lengthOfProcessQueue++;
        if(lengthOfProcessQueue==1) post processFloodPackets();//if the queue was empty and we just added something start processing the queue
    }

    command void Flooding.receive(pack receivedFLDPack){
        int i;
        bool alreadySeen;
        uint8_t finishedPayload[PACKET_MAX_PAYLOAD_SIZE];
        //save copy of packet
        floodPayload=(FLDhdr*)receivedFLDPack.payload;

        dbg(FLOODING_CHANNEL, "Flood receive command received from Origin Node: %d\n", receivedFLDPack.src);
    
        //check if we have seen this already
        alreadySeen=0;
        for (i = 0; i < floodCacheSize; i++) {
            if (floodCache[i][ORIGIN] == receivedFLDPack.src && // only care about origin and seq because that tells us if we have seen the packet at all
                floodCache[i][SEQUENCE] == receivedFLDPack.seq) {
                alreadySeen = 1;
                break;
            }
        }
        if (alreadySeen) return; //stop if we have seen this already

        //add packet to cache
        floodCache[floodCacheSize][ORIGIN]=receivedFLDPack.src;
        floodCache[floodCacheSize][SEQUENCE]=receivedFLDPack.seq;
        floodCache[floodCacheSize][FROM]=floodPayload->from;
        floodCacheSize=(floodCacheSize+1)%256;                  //directly prevents cache overflow and indirectly although not perfectly gets rid of old cache


        if(receivedFLDPack.dest==TOS_NODE_ID || receivedFLDPack.dest==AM_BROADCAST_ADDR){ //if we are the intended destination stop flooding
            memcpy(finishedPayload,floodPayload->FLDpayload,PACKET_MAX_PAYLOAD_SIZE-sizeof(FLDhdr));
            if (receivedFLDPack.protocol==PROTOCOL_LINKSTATE){
                dbg(FLOODING_CHANNEL, "LS packet recieved from: %d\n", receivedFLDPack.src);
                // dbg(GENERAL_CHANNEL, "%d\n", finishedPayload[0]);
                call LinkStateRouting.receive(finishedPayload, receivedFLDPack.src);
            }
        }


        if(receivedFLDPack.TTL==1) return; // if the packet has finished its lifespan stop flooding
        if (lengthOfProcessQueue==256) {
            dbg(FLOODING_CHANNEL, "To many flood packets to process dropping packets.");
            return;
        }
        floodProcessQueue[lengthOfProcessQueue]=receivedFLDPack;
        lengthOfProcessQueue++;
        if(lengthOfProcessQueue==1) post processFloodPackets();//if the queue was empty and we just added something start processing the queue
    }
    

    command pack Flooding.removePackFromQueue(){
        int i;
        pack entryRemoved=floodProcessQueue[0];
        for (i=1; i<lengthOfProcessQueue; i++){
            floodProcessQueue[i-1]=floodProcessQueue[i];
        }
        lengthOfProcessQueue--;
        return entryRemoved;
    }


    command void Flooding.flood(pack packToFLD){
        FLDhdr* floodEntry;
        int i, j;
        uint32_t* neighborIDS;
        int numOfNeighbors;
        int neighborStatus;
        bool inCache;

        neighborIDS= call NeighborDiscovery.getNeighborTableKeys();
        numOfNeighbors= call NeighborDiscovery.getNeighborTableSize();

        floodEntry=(FLDhdr*)packToFLD.payload;
        floodEntry->from=TOS_NODE_ID;

        for (i=0;i<numOfNeighbors;i++){ //send to each neighbor
            neighborStatus = call NeighborDiscovery.isNeighborActive(neighborIDS[i]);
            if (!neighborStatus)continue;//only care about sending to active neighbors
            inCache=FALSE;
            for (j=0; j<floodCacheSize;j++){//check if neighbor in cache
                if (floodCache[j][ORIGIN]==packToFLD.src && 
                    floodCache[j][SEQUENCE]==packToFLD.seq &&
                    floodCache[j][FROM]==neighborIDS[i]){
                    inCache=TRUE;
                    break;
                }
            }
            if(inCache) continue;//if in cache dont flood
            
            //send
            call PhysicalInterface.send(packToFLD, neighborIDS[i], PI_PROTOCOL_FLD);
        }
    }

    event void NeighborDiscovery.destabilized() {}

    event void NeighborDiscovery.restabilized(bool isRemoveNeighbor, int neighborChanged) {}

    event void NeighborDiscovery.initialStabilization() {}

    void setPackHeaders(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
   }
}
