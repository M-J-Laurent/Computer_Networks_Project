#ifndef FL_HELPERS_H
#define FL_HELPERS_H

#include "../../includes/packet.h" 


//constants
#define FLOOD_BUFFER_SIZE 256 //packets
const int TIME_BETWEEN_UPDATES_MS = 2000; //2 seconds
uint16_t RESENDTIMEMS = 5000; //5 seconds




//Flood packet hdr definitions
enum FLDFlags{
    FLD_ACK = 1,
    FLD_DATA = 2
};

typedef struct FLDhdr{
    uint8_t from;           //who sent the packet to us
    uint8_t flag;
    uint8_t FLDpayload[0];
}FLDhdr;

#define FLD_PACKET_PAYLOAD_MAX_SIZE (PACKET_MAX_PAYLOAD_SIZE - sizeof(FLDhdr) - 1)



//Flood cache structures
typedef struct FLD_Cache_Entry{
    uint16_t seqNum;                        //sequence number of the flood packet
    uint8_t originAddr;                     //original sender of the flood packet
    uint8_t fromAddrs[FLOOD_BUFFER_SIZE];
    uint8_t numFromAddrs;
    uint16_t mostRecentAccessSeq;
} FLD_Cache_Entry_t;
void initFLDCacheEntry(FLD_Cache_Entry_t* entry, uint16_t seqNum, uint8_t originAddr, uint16_t accessSeq);

typedef struct FLD_LRU_Cache{
    FLD_Cache_Entry_t entries[FLOOD_BUFFER_SIZE];
    uint16_t head;
    uint16_t tail;

}FLD_LRU_Cache_t;
void initFLDCache(FLD_LRU_Cache_t* cache);
error_t addToFLDCache(FLD_LRU_Cache_t* cache, pack* pkt, uint16_t accessSeq, uint16_t fromAddr);
bool isInFLDCache(FLD_LRU_Cache_t* cache, pack* pkt, uint16_t accessSeq);
bool hasBeenSentFrom(FLD_LRU_Cache_t* cache, uint16_t seqNum, uint8_t originAddr, uint8_t fromAddr);


void initFLDCacheEntry(FLD_Cache_Entry_t* entry, uint16_t seqNum, uint8_t originAddr, uint16_t accessSeq){
    entry->seqNum = seqNum;
    entry->originAddr = originAddr;
    entry->numFromAddrs = 0;
    entry->mostRecentAccessSeq = accessSeq;
}

void initFLDCache(FLD_LRU_Cache_t* cache){
    cache->head = 0;
    cache->tail = 0;
}
error_t addToFLDCache(FLD_LRU_Cache_t* cache, pack* pkt, uint16_t accessSeq, uint16_t fromAddr){
    uint16_t seqNum;
    uint8_t originAddr;
    FLD_Cache_Entry_t* entry;

    uint16_t indexB;
    uint8_t i;

    int indexToUse;
    uint16_t lruAccessSeq;

    seqNum = pkt->seq;
    originAddr = pkt->src;

    //check if already in cache
    indexB = cache->head;
    while (indexB != cache->tail){
        entry = &(cache->entries[indexB]);
        if (entry->seqNum == seqNum && entry->originAddr == originAddr){
            //found entry
            for (i = 0; i < entry->numFromAddrs; i++){
                if (entry->fromAddrs[i] == fromAddr){
                    return FAIL; //already recorded fromAddr
                }
            }
            //add fromAddr
            if (entry->numFromAddrs >= FLOOD_BUFFER_SIZE) return FAIL; //no space for more fromAddrs
            entry->fromAddrs[entry->numFromAddrs] = fromAddr;
            entry->numFromAddrs++;
            entry->mostRecentAccessSeq = accessSeq;
            return SUCCESS;
        }   
        indexB = (indexB + 1) % FLOOD_BUFFER_SIZE;
    }

    //not found, add new entry
    if (((cache->tail + 1) % FLOOD_BUFFER_SIZE) == cache->head){
        //cache full, evict LRU entry
        lruAccessSeq = cache->entries[cache->head].mostRecentAccessSeq;
        indexToUse = cache->head;
        indexB = (cache->head + 1) % FLOOD_BUFFER_SIZE;
        while (indexB != cache->tail){
            if (cache->entries[indexB].mostRecentAccessSeq < lruAccessSeq){
                lruAccessSeq = cache->entries[indexB].mostRecentAccessSeq;
                indexToUse = indexB;
            }
            indexB = (indexB + 1) % FLOOD_BUFFER_SIZE;
        }
    }
    else{
        //there is space, use tail and change tail
        indexToUse = cache->tail;
        cache->tail = (cache->tail + 1) % FLOOD_BUFFER_SIZE;
    }
    entry = &(cache->entries[indexToUse]);
    initFLDCacheEntry(entry, seqNum, originAddr, accessSeq);
    entry->fromAddrs[0] = fromAddr;
    entry->numFromAddrs = 1;
    return SUCCESS;
}
bool isInFLDCache(FLD_LRU_Cache_t* cache, pack* pkt, uint16_t accessSeq){
    FLD_Cache_Entry_t* entry;
    uint16_t indexB;


    indexB = cache->head;
    while (indexB != cache->tail){
        entry = &(cache->entries[indexB]);
        if (entry->seqNum == pkt->seq && entry->originAddr == pkt->src){
            entry->mostRecentAccessSeq = accessSeq; //update access seq
            return TRUE;
        }   
        indexB = (indexB + 1) % FLOOD_BUFFER_SIZE;
    }
    return FALSE; //not found
}
bool hasBeenSentFrom(FLD_LRU_Cache_t* cache, uint16_t seqNum, uint8_t originAddr, uint8_t fromAddr){
    FLD_Cache_Entry_t* entry;
    uint16_t indexB, i;

    indexB = cache->head;
    while (indexB != cache->tail){
        entry = &(cache->entries[indexB]);
        if (entry->seqNum == seqNum && entry->originAddr == originAddr){
            for (i = 0; i < entry->numFromAddrs; i++){
                if (entry->fromAddrs[i] == fromAddr){
                    return TRUE; //found fromAddr
                }
            }
            return FALSE; //fromAddr not found
        }   
        indexB = (indexB + 1) % FLOOD_BUFFER_SIZE;
    }
    return FALSE; //not found
}


//Flood ack helpers
typedef struct flood_timer{
    bool status;
    uint16_t* elapseTimeMS;
    uint16_t timeMSSinceElapse;
}flood_timer_t;
void initFloodTimer(flood_timer_t* t, uint16_t* elapseTime);
void startFloodTimer(flood_timer_t* t);
bool addFloodTimeIsElapsed(flood_timer_t *timer, uint16_t msElapsed);


typedef struct flood_sent_to_entry{
    uint8_t addr;
    bool acked;
} flood_sent_to_entry_t;
void initFloodSentToEntry(flood_sent_to_entry_t* entry, uint8_t addr);

typedef struct flood_send_entry{
    pack pkt;
    flood_sent_to_entry_t flood_sent_to[FLOOD_BUFFER_SIZE];
    uint8_t numSentTo;
    flood_timer_t resendTimer;
}flood_send_entry_t;
void initFloodSendEntry(flood_send_entry_t* entry, pack* pkt, uint8_t* addrList, uint8_t numAddrs);
bool isAllAckedInEntry(flood_send_entry_t* entries);

typedef struct FLD_UnAcked_Buffer{
    flood_send_entry_t buffer[FLOOD_BUFFER_SIZE];
    uint16_t head;
    uint16_t tail;
}FLD_UnAcked_Buffer_t;
void initFloodUnackedBuffer(FLD_UnAcked_Buffer_t* b);
bool addToFloodUnackedBuffer(FLD_UnAcked_Buffer_t* b, pack* pkt, uint8_t* addrList, uint8_t numAddrs);
bool markFloodPacketAcked(FLD_UnAcked_Buffer_t* b, pack* pkt);

//timer member funcs
void initFloodTimer(flood_timer_t* t, uint16_t* elapseTime){
    t->status=FALSE;
    t->elapseTimeMS=elapseTime;
    t->timeMSSinceElapse=0;
}
void startFloodTimer(flood_timer_t* t){
    t->status=TRUE;
    t->timeMSSinceElapse=0;
}
bool addFloodTimeIsElapsed(flood_timer_t *timer, uint16_t msElapsed){
    uint16_t old;
    if (*(timer->elapseTimeMS)==0)return FALSE; //avoid div by 0 errors

    old=timer->timeMSSinceElapse;
    timer->timeMSSinceElapse=(timer->timeMSSinceElapse+msElapsed)%(*(timer->elapseTimeMS));
    if (old+msElapsed >= *(timer->elapseTimeMS)) return TRUE;
    return FALSE;
}

//flood_sent_to_entry member funcs
void initFloodSentToEntry(flood_sent_to_entry_t* entry, uint8_t addr){
    entry->addr=addr;
    entry->acked=FALSE;
}

//flood_send_entry member funcs
void initFloodSendEntry(flood_send_entry_t* entry, pack* pkt, uint8_t* addrList, uint8_t numAddrs){
    uint8_t i;
    entry->pkt = *pkt;
    entry->numSentTo = numAddrs;
    for (i = 0; i < numAddrs; i++){
        initFloodSentToEntry(&(entry->flood_sent_to[i]), addrList[i]);
    }
    initFloodTimer(&(entry->resendTimer), &RESENDTIMEMS);
    startFloodTimer(&(entry->resendTimer));
}
bool isAllAckedInEntry(flood_send_entry_t* entry){
    uint8_t i;
    for (i = 0; i < entry->numSentTo; i++){
        if (entry->flood_sent_to[i].acked == FALSE){
            return FALSE;
        }
    }
    return TRUE;
}

//FLD_UnAcked_Buffer member funcs
void initFloodUnackedBuffer(FLD_UnAcked_Buffer_t* b){
    b->head=0;
    b->tail=0;
}
bool addToFloodUnackedBuffer(FLD_UnAcked_Buffer_t* b, pack* pkt, uint8_t* addrList, uint8_t numAddrs){
    flood_send_entry_t* entry;
    if (((b->tail + 1) % FLOOD_BUFFER_SIZE) == b->head){
        //buffer full
        return FALSE;
    }
    if (numAddrs > FLOOD_BUFFER_SIZE){
        //too many addresses
        return FALSE;
    }
    entry = &(b->buffer[b->tail]);
    initFloodSendEntry(entry, pkt, addrList, numAddrs);
    b->tail = (b->tail + 1) % FLOOD_BUFFER_SIZE;
    return TRUE;
}
error_t removeEntryFromFloodUnackedBuffer(FLD_UnAcked_Buffer_t* b, uint16_t seqNum, uint8_t destAddr){
    flood_send_entry_t* entry;
    uint16_t indexB;
    uint16_t nextIndex;

    indexB = b->head;
    while (indexB != b->tail){
        entry = &(b->buffer[indexB]);
        if (entry->pkt.seq == seqNum && entry->pkt.dest == destAddr){
            //found the packet, remove it by shifting entries
            nextIndex = (indexB + 1) % FLOOD_BUFFER_SIZE;
            while (nextIndex != b->tail){
                b->buffer[indexB] = b->buffer[nextIndex];
                indexB = nextIndex;
                nextIndex = (nextIndex + 1) % FLOOD_BUFFER_SIZE;
            }
            //update tail
            b->tail = (b->tail + FLOOD_BUFFER_SIZE - 1) % FLOOD_BUFFER_SIZE;
            return SUCCESS; //successfully removed
        }
        indexB = (indexB + 1) % FLOOD_BUFFER_SIZE;
    }
    return FAIL; //not found
}
bool markFloodPacketAcked(FLD_UnAcked_Buffer_t* b, pack* pkt){
    flood_send_entry_t* entry;
    flood_sent_to_entry_t* sentToEntry;
    FLDhdr* fldPkt;
    uint16_t ackNum;
    uint16_t indexB;
    uint8_t i;

    fldPkt = (FLDhdr*)pkt->payload;
    if (!(fldPkt->flag & FLD_ACK)) return FALSE; //not an ack packet
    ackNum = fldPkt->FLDpayload[0] + (fldPkt->FLDpayload[1] << 8);
    
    indexB = b->head;
    while (indexB != b->tail){
        entry = &(b->buffer[indexB]);
        if (entry->pkt.seq == ackNum  && entry->pkt.dest == pkt->dest && entry->pkt.src == pkt->src){
            //found the packet
            for (i = 0; i < entry->numSentTo; i++){
                sentToEntry = &(entry->flood_sent_to[i]);
                if (sentToEntry->addr == fldPkt->from){
                    sentToEntry->acked = TRUE;
                    if (isAllAckedInEntry(entry)){
                        //all acked, remove entry
                        removeEntryFromFloodUnackedBuffer(b, ackNum, pkt->dest);
                    }
                    return TRUE; //successfully marked acked
                }
            }
            return FALSE; //fromAddr not found in sentTo list
        }
        indexB = (indexB + 1) % FLOOD_BUFFER_SIZE;
    }
    return FALSE;
}



//Flood packet processing helpers
typedef struct FLD_Proccess_Queue{
    pack packets[FLOOD_BUFFER_SIZE];
    uint16_t head;
    uint16_t tail;
}FLD_Proccess_Queue_t;
void initFLDProccessQueue(FLD_Proccess_Queue_t* queue);
error_t enqueueFLDProccessQueue(FLD_Proccess_Queue_t* queue, pack* pkt);
error_t dequeueFLDProccessQueue(FLD_Proccess_Queue_t* queue, pack* pktToCopyTo);
bool isFLDProccessQueueEmpty(FLD_Proccess_Queue_t* queue);

void initFLDProccessQueue(FLD_Proccess_Queue_t* queue){
    queue->head = 0;
    queue->tail = 0;
}
error_t enqueueFLDProccessQueue(FLD_Proccess_Queue_t* queue, pack* pkt){
    if (((queue->tail + 1) % FLOOD_BUFFER_SIZE) == queue->head){
        //queue full, drop packet
        return FAIL;
    }
    queue->packets[queue->tail] = *pkt;
    queue->tail = (queue->tail + 1) % FLOOD_BUFFER_SIZE;
    return SUCCESS;
}
error_t dequeueFLDProccessQueue(FLD_Proccess_Queue_t* queue, pack* pktToCopyTo){
    pack pkt;
    if (queue->head == queue->tail){
        //queue empty
        return FAIL;
    }
    pkt = queue->packets[queue->head];
    queue->head = (queue->head + 1) % FLOOD_BUFFER_SIZE;
    *pktToCopyTo = pkt;
    return SUCCESS;
}
bool isFLDProccessQueueEmpty(FLD_Proccess_Queue_t* queue){
    return (queue->head == queue->tail);
}


#endif