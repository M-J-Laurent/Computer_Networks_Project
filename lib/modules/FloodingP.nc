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
    pack floodPack;
    uint16_t sequenceNum=0;

    hdr* floodPayload;
    uint8_t payloadSendBuff[PACKET_MAX_PAYLOAD_SIZE];
    

    //Cache
    uint16_t floodCache[100][3];//[origin, sequence, NeighborFrom]
    int floodCacheSize=0;
    
    //functions
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);
    void flood();

    


    command void Flooding.send(uint16_t dest, uint8_t* dataToSend){
        int i;
        dbg(FLOODING_CHANNEL, "Flood send command received\nFlood packet protocol is %d\n", dataToSend[0]);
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
            floodPayload->data[i]=dataToSend[i];//copy data to send to payload after the header
        }
        makePack(&floodPack, TOS_NODE_ID, dest, 20,0, sequenceNum, (uint8_t*)floodPayload, PACKET_MAX_PAYLOAD_SIZE);
        // dbg(FLOODING_CHANNEL, "Flood packet protocol is %d\n", floodPack.payload[4]);
        flood();
        sequenceNum++;
    }

    command void Flooding.receive(pack* receivedPack){
        int i;
        bool alreadySeen;
        dbg(FLOODING_CHANNEL, "Flood receive command received from Origin Node: %d\n", receivedPack->src);

        //save copy of packet
        makePack(&floodPack, receivedPack->src, receivedPack->dest, receivedPack->TTL-1,0,receivedPack->seq, (uint8_t*)receivedPack->payload, PACKET_MAX_PAYLOAD_SIZE);

        //check if we have seen this already
        alreadySeen=0;
        for (i = 0; i < floodCacheSize; i++) {
            if (floodCache[i][0] == floodPack.src && // only care about origin and seq because that tells us if we have seen the packet at all
                floodCache[i][1] == floodPack.seq) {
                alreadySeen = 1;
                break;
            }
        }
        if (alreadySeen) return; //stop if we have seen this already

        if(floodPack.dest==TOS_NODE_ID){ //if we are the intended destination stop flooding
            // dbg(FLOODING_CHANNEL,"received %s from Node: %d at Node: %d\n",(char*)((floodPack.payload)+5), floodPack.src, floodPack.dest );
            for (i=0; i< PACKET_MAX_PAYLOAD_SIZE-4; i++){
                floodPack.payload[i]=floodPack.payload[i+4];
            }
            for (i=PACKET_MAX_PAYLOAD_SIZE-4; i< PACKET_MAX_PAYLOAD_SIZE; i++){
                floodPack.payload[i]=0;
            }
            call LinkLayer.receive(&floodPack);
            return;
        }
        if(floodPack.TTL==1) return; // if the packet has finished its lifespan stop flooding


        //add packet to cache
        floodCache[floodCacheSize][0]=floodPack.src;                         //origin
        floodCache[floodCacheSize][1]=floodPack.seq;                         //sequence
        floodCache[floodCacheSize][2]=((hdr*)(floodPack.payload))->src;      //neighborFrom
        floodCacheSize=(floodCacheSize+1)%100;                  //directly prevents cache overflow and indirectly although not perfectly gets rid of old cache

        flood();
    }


    void flood(){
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
            
            inCache=FALSE;
            for (j=0; j<floodCacheSize;j++){//check if neighbor in cache
                if (floodCache[j][0]==floodPack.src && 
                    floodCache[j][1]==floodPack.seq && 
                    floodCache[j][2]==neighborIDS[i]){
                    inCache=TRUE;
                    break;
                }
            }
    
            if(!inCache){//if not in cache send
                //change link layer info
                floodPayload=(hdr*)floodPack.payload;
                floodPayload->src=TOS_NODE_ID;
                floodPayload->dest=neighborIDS[i];
                
                //update cache
                floodCache[floodCacheSize][0]=floodPack.src;        //origin
                floodCache[floodCacheSize][1]=floodPack.seq;        //sequence
                floodCache[floodCacheSize][2]=neighborIDS[i];           //neighborFrom
                floodCacheSize=(floodCacheSize+1)%100;              //directly prevents cache overflow and indirectly although not perfectly gets rid of old cache

                //send
                // dbg(FLOODING_CHANNEL, "Flood packet being sent onto link layer has protocol %d\n", floodPack.payload[4]);
                call LinkLayer.send(LL_PROTOCOL_FLD,&floodPack,floodPayload->dest);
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
