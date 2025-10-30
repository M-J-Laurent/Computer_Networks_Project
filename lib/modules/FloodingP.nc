#include <Timer.h>
#include "../../includes/packet.h"
#include <string.h>



module FloodingP{
    provides interface Flooding;

    uses interface NeighborDiscovery;
    uses interface SimpleSend;

    uses interface LinkLayer;
}

implementation{
    typedef struct hdr{
        uint16_t src;
        uint16_t dest;
        uint8_t data[0];
    }hdr;
    //packet variables
    pack floodPacksToProcess[256];
    int lengthOfProcessQueue=0;
    uint16_t sequenceNum=0;

    hdr* floodPayload;
    

    //Cache
    uint16_t floodCache[256][3];//[origin, sequence, NeighborFrom]
    int floodCacheSize=0;
    
    //functions
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);

    task void processFloodPackets(){
        pack currentPackToProcess;
        while(lengthOfProcessQueue>0){
            currentPackToProcess=call Flooding.removePackFromQueue();
            call Flooding.flood(currentPackToProcess);
        }
    }


    command void Flooding.send(uint16_t dest, pack dataPack){
        int i;
        uint8_t payloadSendBuff[PACKET_MAX_PAYLOAD_SIZE];

        dbg(FLOODING_CHANNEL, "Flood send command received at origin %d\n",TOS_NODE_ID);
        // if (length+4+1>PACKET_MAX_PAYLOAD_SIZE){//+4 for data trick +1 for link layer
        //     dbg(FLOODING_CHANNEL, "Flood Message is to large to send\n");
        //     return;
        // }

        //header
        //data trick
        floodPayload=(hdr*)payloadSendBuff;
        floodPayload->src=TOS_NODE_ID;
        floodPayload->dest=dest;//doesnt matter as it will be overwritten in flood

        //data
        for (i=0; i<PACKET_MAX_PAYLOAD_SIZE-4;i++){
            floodPayload->data[i]=(uint8_t)dataPack.payload[i];//copy data to send to payload after the header
        }

        makePack(&dataPack, TOS_NODE_ID, dest, 20, dataPack.protocol, sequenceNum, (uint8_t*)floodPayload, PACKET_MAX_PAYLOAD_SIZE);
        if (lengthOfProcessQueue==256) {
            dbg(FLOODING_CHANNEL, "To many flood packets to process dropping packets.");
            return;
        }
        floodPacksToProcess[lengthOfProcessQueue]=dataPack;
        lengthOfProcessQueue++;
        if(lengthOfProcessQueue==1) post processFloodPackets();//if the queue was empty and we just added something start processing the queue
        sequenceNum++;
    }

    command void Flooding.receive(pack* receivedPack){
        int i;
        bool alreadySeen;
        pack receivePack;
        pack receiveFLDPack;
        dbg(FLOODING_CHANNEL, "Flood receive command received from Origin Node: %d\n", receivedPack->src);

        //save copy of packet
        makePack(&receiveFLDPack, receivedPack->src, receivedPack->dest, receivedPack->TTL-1,receivedPack->protocol,receivedPack->seq, (uint8_t*)receivedPack->payload, PACKET_MAX_PAYLOAD_SIZE);
        makePack(&receivePack, receiveFLDPack.src, receiveFLDPack.dest, receiveFLDPack.TTL-1,receiveFLDPack.protocol,receiveFLDPack.seq, (uint8_t*)receiveFLDPack.payload, PACKET_MAX_PAYLOAD_SIZE);

        //check if we have seen this already
        // if (receiveFLDPack.protocol==PROTOCOL_LINKSTATE && receiveFLDPack.src==6) dbg(FLOODING_CHANNEL, "receive link state flooding from origin 6\n");
        alreadySeen=0;
        for (i = 0; i < floodCacheSize; i++) {
            if (floodCache[i][0] == receiveFLDPack.src && // only care about origin and seq because that tells us if we have seen the packet at all
                floodCache[i][1] == receiveFLDPack.seq) {
                alreadySeen = 1;
                break;
            }
        }
        if (alreadySeen) return; //stop if we have seen this already
        if (receiveFLDPack.protocol==PROTOCOL_LINKSTATE && receiveFLDPack.src==6) dbg(FLOODING_CHANNEL, "got here\n");
        if(receivePack.dest==TOS_NODE_ID || receivePack.dest==AM_BROADCAST_ADDR){ //if we are the intended destination stop flooding
            for (i=0; i< PACKET_MAX_PAYLOAD_SIZE-4; i++){//get rid of flood header
                receivePack.payload[i]=receivePack.payload[i+4];
            }
            for (i=PACKET_MAX_PAYLOAD_SIZE-4; i< PACKET_MAX_PAYLOAD_SIZE; i++){
                receivePack.payload[i]=0;
            }
            call LinkLayer.receive(&receivePack);
            if (receivePack.dest==TOS_NODE_ID)return;
        }
        if (receiveFLDPack.protocol==PROTOCOL_LINKSTATE && receiveFLDPack.src==6) dbg(FLOODING_CHANNEL, "got here2\n");
        if(receiveFLDPack.TTL==1) return; // if the packet has finished its lifespan stop flooding


        //add packet to cache
        floodCache[floodCacheSize][0]=receiveFLDPack.src;                         //origin
        floodCache[floodCacheSize][1]=receiveFLDPack.seq;                         //sequence
        floodCache[floodCacheSize][2]=((hdr*)(receiveFLDPack.payload))->src;      //neighborFrom
        floodCacheSize=(floodCacheSize+1)%256;                  //directly prevents cache overflow and indirectly although not perfectly gets rid of old cache
        if (receiveFLDPack.protocol==PROTOCOL_LINKSTATE && receiveFLDPack.src==6) dbg(FLOODING_CHANNEL, "got here 3\n");
        if (lengthOfProcessQueue==256) dbg(FLOODING_CHANNEL, "To many flood packets to process dropping packets.");
        floodPacksToProcess[lengthOfProcessQueue]=receiveFLDPack;
        lengthOfProcessQueue++;
        if(lengthOfProcessQueue==1) post processFloodPackets();//if the queue was empty and we just added something start processing the queue
    }
    

    command pack Flooding.removePackFromQueue(){
        int i;
        pack packToRemove=floodPacksToProcess[0];
        for (i=1; i<lengthOfProcessQueue; i++){
            floodPacksToProcess[i-1]=floodPacksToProcess[i];
        }
        lengthOfProcessQueue--;
        return packToRemove;
    }


    command void Flooding.flood(pack packToProcess){
        int i, j;
        uint32_t* neighborIDS;
        int numOfNeighbors;
        int neighborStatus;
        bool inCache;

        neighborIDS= call NeighborDiscovery.getNeighborTableKeys();
        numOfNeighbors= call NeighborDiscovery.getNeighborTableSize();


        for (i=0;i<numOfNeighbors;i++){ //send to each neighbor
            neighborStatus = call NeighborDiscovery.isNeighborActive(neighborIDS[i]);
            if (!neighborStatus)continue;//only care about sending to active neighbors
            if (packToProcess.protocol==PROTOCOL_LINKSTATE && packToProcess.src==4) dbg(FLOODING_CHANNEL, "attempting link state flooding from origin 4 to %d\n", neighborIDS[i]);
            inCache=FALSE;
            for (j=0; j<floodCacheSize;j++){//check if neighbor in cache
                if (floodCache[j][0]==packToProcess.src && 
                    floodCache[j][1]==packToProcess.seq && 
                    floodCache[j][2]==neighborIDS[i]){
                    inCache=TRUE;
                    break;
                }
            }
    
            if(!inCache){//if not in cache send
                //change link layer info
                floodPayload=(hdr*)packToProcess.payload;
                floodPayload->src=TOS_NODE_ID;
                floodPayload->dest=neighborIDS[i];
                
                //update cache
                floodCache[floodCacheSize][0]=packToProcess.src;        //origin
                floodCache[floodCacheSize][1]=packToProcess.seq;        //sequence
                floodCache[floodCacheSize][2]=neighborIDS[i];           //neighborFrom
                floodCacheSize=(floodCacheSize+1)%256;              //directly prevents cache overflow and indirectly although not perfectly gets rid of old cache

                //send
                // dbg(FLOODING_CHANNEL, "Flood packet being sent onto link layer has protocol %d\n", floodPack.payload[4]);
                if (packToProcess.protocol==PROTOCOL_LINKSTATE && packToProcess.src==4) dbg(FLOODING_CHANNEL, "doing link state flooding from origin 4 to %d\n", floodPayload->dest);
                call LinkLayer.send(LL_PROTOCOL_FLD,&packToProcess,floodPayload->dest);
            }
        }
    }

    event void NeighborDiscovery.destabilized() {}

    event void NeighborDiscovery.restabilized() {}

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
