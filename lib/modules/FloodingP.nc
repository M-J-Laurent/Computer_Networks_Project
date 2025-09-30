#include <Timer.h>
#include "../../includes/packet.h"
#include <string.h>



module FloodingP{
    provides interface Flooding;

    uses interface NeighborDiscovery;
    uses interface SimpleSend;
}

implementation{
    typedef struct hdr{
        uint16_t src;
        uint16_t dest;
        uint8_t data[0];
    }hdr;

    pack floodPack;
    uint16_t sequenceNum=0;
    
    hdr* floodPayload;
    uint8_t payloadSendBuff[PACKET_MAX_PAYLOAD_SIZE];
    
    uint16_t floodCache[100][3];//[origin, sequence, NeighborFrom]
    int floodCacheSize=0;
    
    
    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t Protocol, uint16_t seq, uint8_t *payload, uint8_t length);
    void flood();

    


    command void Flooding.send(uint16_t dest, uint8_t* dataToSend){
        int i;
        dbg(FLOODING_CHANNEL, "Flood send command recieved\n");
        //link layer data
        floodPayload=(hdr*)payloadSendBuff;
        floodPayload->src=TOS_NODE_ID;
        floodPayload->dest=dest;//doesnt matter as it will be overwritten in flood

        //header data
        floodPayload->data[0]='F';

        //data
        for (i=0; i<strlen((char*)dataToSend);i++){
            (floodPayload->data)[i+1]=dataToSend[i];//copy data to send to payload after the header
        }
        (floodPayload->data)[i+1]='\0';
        makePack(&floodPack, TOS_NODE_ID, dest, 20,0, sequenceNum, (uint8_t*)floodPayload, PACKET_MAX_PAYLOAD_SIZE);
        flood();
        sequenceNum++;
    }
    command void Flooding.recieve(pack* recievedPack){
        int i;
        bool alreadySeen;
        dbg(FLOODING_CHANNEL, "Flood recieve command recieved\n");
        if(recievedPack->dest==TOS_NODE_ID){ //if we are the intended destination stop flooding
            dbg(FLOODING_CHANNEL,"Recieved %s from node %d at node %d\n",(char*)((recievedPack->payload)+5), recievedPack->src, recievedPack->dest );

            return;
        }
        if(recievedPack->TTL==1) return; // if the packet has finished its lifespan stop flooding

        alreadySeen=FALSE;
        for (i = 0; i < floodCacheSize; i++) {
            if (floodCache[i][0] == recievedPack->src && // only care about origin and seq because that tells us if we have seen the packet at all
                floodCache[i][1] == recievedPack->src) {
                alreadySeen = TRUE;
                break;
            }
        }
        if (alreadySeen) return; //stop flooding if we have flooded this already

        floodCache[0][0]=recievedPack->src;                         //origin
        floodCache[0][1]=recievedPack->seq;                         //sequence
        floodCache[0][2]=((hdr*)(recievedPack->payload))->src;      //neighborFrom
        floodCacheSize++;
        makePack(&floodPack, recievedPack->src, recievedPack->dest, recievedPack->TTL-1,0,recievedPack->seq, (uint8_t*)recievedPack->payload, PACKET_MAX_PAYLOAD_SIZE);
        flood();
    }


    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
      memcpy(Package->payload, payload, length);
   }

   void flood(){
        int i, j;
        int numOfNeighbors;
        int neighborID, neighborStatus;
        bool inCache;

        numOfNeighbors = call NeighborDiscovery.getNeighborTableSize();

        for (i=0;i<numOfNeighbors;i++){ //send to each neighbor
            inCache=0;
            neighborID = call NeighborDiscovery.getNeighborField(i,0);
            neighborStatus = call NeighborDiscovery.getNeighborField(i,3);

            for (j=0; j<floodCacheSize;j++){//check if neighbor in cache
                if (floodCache[j][0]==floodPack.src && 
                    floodCache[j][1]==floodPack.seq && 
                    floodCache[j][2]==neighborID){
                    inCache=1;
                    break;
                }
            }
           
            if(neighborStatus && !inCache){//if active neighbor and is not in cache send
                //change link layer info
                floodPayload=(hdr*)floodPack.payload;
                floodPayload->src=TOS_NODE_ID;
                floodPayload->dest=neighborID;
                
                //update cache
                floodCache[floodCacheSize][0]=floodPack.src;
                floodCache[floodCacheSize][1]=floodPack.seq;
                floodCache[floodCacheSize][2]=neighborID;
                floodCacheSize++;

                //send
                call SimpleSend.send(floodPack, neighborID);
            }
        }
    }

}
