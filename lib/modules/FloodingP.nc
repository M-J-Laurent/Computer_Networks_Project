#include <Timer.h>

#include "../../includes/packet.h"
#include "../../includes/FL_helpers.h"

module FloodingP{
    provides interface Flooding;

    uses interface NeighborDiscovery;
    uses interface LinkStateRouting;

    uses interface Timer<TMilli> as FloodTimer;


    uses interface PhysicalInterface;
}

implementation{
    FLD_Proccess_Queue_t floodSendProcessQueue;
    FLD_Proccess_Queue_t floodRCVProcessQueue;
    FLD_LRU_Cache_t FLDCache;
    FLD_UnAcked_Buffer_t UnAckedBuffer;
    uint16_t sequenceNum=0;
    
    //funcs
    void setPackHeaders(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq);
    void flood(pack* packToFLD);
    void processReceive(pack receivedFLDPack);
    void sendAck(pack* receivedFLDPack);

    task void processFloodPackets(){
        pack currentPackToProcess;
        if (dequeueFLDProccessQueue(&floodSendProcessQueue, &currentPackToProcess)==FAIL) return;
        flood(&currentPackToProcess);
        if (!isFLDProccessQueueEmpty(&floodSendProcessQueue)){
            post processFloodPackets();
        }
    }

    command void Flooding.boot(){
        initFLDProccessQueue(&floodSendProcessQueue);
        initFLDProccessQueue(&floodRCVProcessQueue);
        initFLDCache(&FLDCache);
        initFloodUnackedBuffer(&UnAckedBuffer);
        call FloodTimer.startPeriodic(TIME_BETWEEN_UPDATES_MS);
        // dbg(FLOODING_CHANNEL, "Flooding module booted.\n");
    }


    command void Flooding.send(uint8_t* payloadToFLD, uint16_t dest, uint16_t protocol){
        pack pkt;
        FLDhdr* floodPkt;

        dbg(FLOODING_CHANNEL, "Flood send command received at origin %d\n",TOS_NODE_ID);

        //set header info
        setPackHeaders(&pkt,TOS_NODE_ID,dest,256, protocol, sequenceNum);
        floodPkt=(FLDhdr*)pkt.payload;
        floodPkt->from=TOS_NODE_ID;//as a default set from self
        //copy payload
        memcpy(&(floodPkt->FLDpayload),payloadToFLD, FLD_PACKET_PAYLOAD_MAX_SIZE);
        sequenceNum++;

    
        if (enqueueFLDProccessQueue(&floodSendProcessQueue, &pkt)==FAIL){
            dbg(FLOODING_CHANNEL, "To many flood packets to process dropping packets.\n");
            return;
        }
        post processFloodPackets();//if the queue was empty and we just added something start processing the queue
        
    }

    task void processReceivedFloodPackets(){
        pack currentPackToProcess;
        if (dequeueFLDProccessQueue(&floodRCVProcessQueue, &currentPackToProcess)==FAIL) return;
        processReceive(currentPackToProcess);
        if (!isFLDProccessQueueEmpty(&floodRCVProcessQueue)){
            post processReceivedFloodPackets();
        }
    }
    void processReceive(pack receivedFLDPack){
        uint8_t finishedPayload[PACKET_MAX_PAYLOAD_SIZE];
        //save copy of packet
        FLDhdr* floodPkt=(FLDhdr*)receivedFLDPack.payload;

        // dbg(FLOODING_CHANNEL, "Flood receive command received from Origin Node: %d\n", receivedFLDPack.src);
    
        //check if we have seen this already
        if(floodPkt->flag==FLD_ACK){ //if we are the originator of this packet ignore it
            markFloodPacketAcked(&UnAckedBuffer, &receivedFLDPack);
            return;
        }
        if (isInFLDCache(&FLDCache, &receivedFLDPack, sequenceNum)){
            dbg(FLOODING_CHANNEL, "Packet already in cache; dropping packet.\n");
            // logPack(&receivedFLDPack);
            dbg(FLOODING_CHANNEL, "\n");
            //add to cache
            if (addToFLDCache(&FLDCache, &receivedFLDPack, sequenceNum, floodPkt->from)==FAIL){
                dbg(FLOODING_CHANNEL, "to many sources sending the same packet or already in cache; not adding to cache.\n");
            }
            return;
        }else{
            //add to cache
            if (addToFLDCache(&FLDCache, &receivedFLDPack, sequenceNum, floodPkt->from)==FAIL){
                dbg(FLOODING_CHANNEL, "to many sources sending the same packet or already in cache; not adding to cache.\n");
            }
        }


        if(receivedFLDPack.dest==TOS_NODE_ID || receivedFLDPack.dest==AM_BROADCAST_ADDR){ //if we are the intended destination stop flooding if broadcast process and coninue
            memcpy(finishedPayload,floodPkt->FLDpayload,FLD_PACKET_PAYLOAD_MAX_SIZE);
            if (receivedFLDPack.protocol==PROTOCOL_LINKSTATE){
                dbg(FLOODING_CHANNEL, "LS packet recieved from: %d\n", receivedFLDPack.src);
                call LinkStateRouting.receive(finishedPayload, receivedFLDPack.src);
            }
        }


        
        if (enqueueFLDProccessQueue(&floodSendProcessQueue, &receivedFLDPack)==FAIL){
            dbg(FLOODING_CHANNEL, "To many flood packets to process dropping packets.\n");
            return;
        }
        post processFloodPackets();//if the queue was empty and we just added something start processing the queue
    }

    command void Flooding.receive(pack receivedFLDPack){
        if (enqueueFLDProccessQueue(&floodRCVProcessQueue, &receivedFLDPack)==FAIL){
            dbg(FLOODING_CHANNEL, "To many flood packets to process dropping packets.\n");
            return;
        }
        post processReceivedFloodPackets();//if the queue was empty and we just added something start processing the queue
    }
    void sendAck(pack* receivedFLDPack){
        pack ackPack;
        FLDhdr* ackHdr;

        //set header info
        setPackHeaders(&ackPack,TOS_NODE_ID,receivedFLDPack->src,256, PI_PROTOCOL_FLD, receivedFLDPack->seq);
        ackHdr=(FLDhdr*)ackPack.payload;
        ackHdr->flag=FLD_ACK;
        ackHdr->FLDpayload[0]=receivedFLDPack->seq;
        ackHdr->FLDpayload[1]=receivedFLDPack->seq>>8;

        //send ack
        call PhysicalInterface.send(ackPack, receivedFLDPack->src, PI_PROTOCOL_FLD);

    }


    void flood(pack* packToFLD){
        pack localPack;
        FLDhdr* floodEntry;
        int i;
        uint32_t* neighborIDS;
        int numOfNeighbors;
        int neighborStatus;

        memcpy(&localPack, packToFLD, sizeof(pack));

        neighborIDS= call NeighborDiscovery.getNeighborTableKeys();
        numOfNeighbors= call NeighborDiscovery.getNeighborTableSize();

        floodEntry=(FLDhdr*)localPack.payload;
        floodEntry->from=TOS_NODE_ID;

        for (i=0;i<numOfNeighbors;i++){ //send to each neighbor
            neighborStatus = call NeighborDiscovery.isNeighborActive(neighborIDS[i]);
            if (!neighborStatus)continue;//only care about sending to active neighbors
            if (hasBeenSentFrom(&FLDCache, localPack.seq, localPack.src, neighborIDS[i])){
                //already sent to this neighbor
                continue;
            }
            
            //send
            call PhysicalInterface.send(localPack, neighborIDS[i], PI_PROTOCOL_FLD);
        }
    }


    void addTime(int dt){
        int i,j;
        i=UnAckedBuffer.head;
        //check unacked buffer for timeouts
        while (i!=UnAckedBuffer.tail){
            if (addFloodTimeIsElapsed(&(UnAckedBuffer.buffer[i].resendTimer), dt)){
                //timeout resend packet to unacked destinations
                flood_send_entry_t* entry=&UnAckedBuffer.buffer[i];
                for (j=0;j<entry->numSentTo;j++){
                    if (!(entry->flood_sent_to[j].acked))continue;//already acked
                    dbg(FLOODING_CHANNEL, "Resending flood packet seq %d to node %d due to ack timeout.\n", entry->pkt.seq, entry->flood_sent_to[j].addr);
                    call PhysicalInterface.send(entry->pkt, entry->flood_sent_to[j].addr, PI_PROTOCOL_FLD);
                }
                startFloodTimer(&(UnAckedBuffer.buffer[i].resendTimer));
            }
            i=(i+1)%FLOOD_BUFFER_SIZE;
        }
    }
    event void FloodTimer.fired(){
        addTime(TIME_BETWEEN_UPDATES_MS);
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
