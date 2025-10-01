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
        dbg(FLOODING_CHANNEL, "Flood send command recieved\n");
        //link layer data trick
        floodPayload=(hdr*)payloadSendBuff;
        floodPayload->src=TOS_NODE_ID;
        floodPayload->dest=dest;//doesnt matter as it will be overwritten in flood

        //header data
        floodPayload->data[0]='F';

        //data
        for (i=0; i<strlen((char*)dataToSend);i++){
            (floodPayload->data)[i+1]=dataToSend[i];//copy data to send to payload after the header
        }
        (floodPayload->data)[i+1]='\0';//add nullptr
        makePack(&floodPack, TOS_NODE_ID, dest, 20,0, sequenceNum, (uint8_t*)floodPayload, PACKET_MAX_PAYLOAD_SIZE);
        flood();
        sequenceNum++;
    }

    command void Flooding.recieve(pack* recievedPack){
        int i;
        bool alreadySeen;
        dbg(FLOODING_CHANNEL, "Flood recieve command recieved from Origin Node: %d\n", recievedPack->src);

        //save copy of packet
        makePack(&floodPack, recievedPack->src, recievedPack->dest, recievedPack->TTL-1,0,recievedPack->seq, (uint8_t*)recievedPack->payload, PACKET_MAX_PAYLOAD_SIZE);

        //check if we have seen this already
        alreadySeen=FALSE;
        for (i = 0; i < floodCacheSize; i++) {
            if (floodCache[i][0] == floodPack.src && // only care about origin and seq because that tells us if we have seen the packet at all
                floodCache[i][1] == floodPack.seq) {
                alreadySeen = TRUE;
                break;
            }
        }
        if (alreadySeen) return; //stop if we have seen this already

        if(floodPack.dest==TOS_NODE_ID){ //if we are the intended destination stop flooding
            dbg(FLOODING_CHANNEL,"Recieved %s from Node: %d at Node: %d\n",(char*)((floodPack.payload)+5), floodPack.src, floodPack.dest );

            return;
        }
        if(floodPack.TTL==1) return; // if the packet has finished its lifespan stop flooding

        //add packet to cache
        floodCache[0][0]=floodPack.src;                         //origin
        floodCache[0][1]=floodPack.seq;                         //sequence
        floodCache[0][2]=((hdr*)(floodPack.payload))->src;      //neighborFrom
        floodCacheSize=(floodCacheSize+1)%100;                  //directly prevents cache overflow and indirectly although not perfectly gets rid of old cache

        flood();
    }


    void flood(){
        int i, j;
        int numOfNeighbors;
        int neighborID, neighborStatus;
        bool inCache;

        numOfNeighbors = call NeighborDiscovery.getNeighborTableSize();

        for (i=0;i<numOfNeighbors;i++){ //send to each neighbor
            inCache=FALSE;
            neighborID = call NeighborDiscovery.getNeighborField(i,0);
            neighborStatus = call NeighborDiscovery.getNeighborField(i,3);

            for (j=0; j<floodCacheSize;j++){//check if neighbor in cache
                if (floodCache[j][0]==floodPack.src && 
                    floodCache[j][1]==floodPack.seq && 
                    floodCache[j][2]==neighborID){
                    inCache=TRUE;
                    break;
                }
            }
           
            if(neighborStatus && !inCache){//if active neighbor and is not in cache send
                //change link layer info
                floodPayload=(hdr*)floodPack.payload;
                floodPayload->src=TOS_NODE_ID;
                floodPayload->dest=neighborID;
                
                //update cache
                floodCache[floodCacheSize][0]=floodPack.src;        //origin
                floodCache[floodCacheSize][1]=floodPack.seq;        //sequence
                floodCache[floodCacheSize][2]=neighborID;           //neighborFrom
                floodCacheSize=(floodCacheSize+1)%100;              //directly prevents cache overflow and indirectly although not perfectly gets rid of old cache

                //send
                call SimpleSend.send(floodPack, neighborID);
            }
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
