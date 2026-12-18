#ifndef TCP_HELPERS_H
#define TCP_HELPERS_H

#define NUM_TCP_SOCKETS 32
#define GBN_WINDOW_SIZE 4 // in segments
#define TCP_BUFFER_SIZE 128 // in bytes


enum TCPFlags{//bitwise shifts allows for each flag to be masked in one byte such that in the 8 bit arrangement each bit represents one flag allows for both a syn and ack at the same time
    SYN = 1 << 0,// 0000 000x == 1
    ACK = 1 << 1,// 0000 00x0 == 2
    FIN = 1 << 2,// 0000 0x00 == 4
    DAT = 1 << 3 // 0000 x000 == 8
};
typedef struct ConnectionTuple{
    uint8_t srcPort;
    uint8_t destPort;
    uint8_t srcAddr;
    uint8_t destAddr;
}ConTup_t;
void initConnection(ConTup_t* connection, uint8_t srcPort, uint8_t destPort, uint8_t srcAddr, uint8_t destAddr);
ConTup_t reverseConnection(ConTup_t* connection);

typedef struct TCP_hdr{
    ConTup_t connection;        //Tupple: src port, dest port, src addr, dest addr | 4 bytes
    uint8_t flag;               //TCP Flags: SYN, ACK, FIN, DAT | 1 byte
    uint16_t seqNum;            //Sequence Number | 2 bytes
    uint16_t ackNum;            //Acknowledgment Number | 2 bytes
    uint16_t advertisedWindow;  //Advertised Window Size | 2 bytes
    uint8_t len;                //Length of data | 1 byte
    uint8_t data[0];            //Data payload | variable length
}TCP_hdr;


typedef enum socketStates{
    SOCKET_CLOSED,
    SOCKET_LISTEN,
    SOCKET_SYN_SENT,
    SOCKET_SYN_RCVD,
    SOCKET_ESTABLISHED,
    SOCKET_FIN_WAIT_1,
    SOCKET_FIN_WAIT_2,
    SOCKET_CLOSE_WAIT,
    SOCKET_LAST_ACK,
    SOCKET_CLOSE_TIMER
    
}socket_state_e;
typedef enum socketType{
    CLIENT,
    SERVER
}socket_type_e;
typedef struct socket_timer{
    bool status;
    uint16_t elapseTimeMS;
    uint16_t timeMSSinceElapse;
}socket_timer_t;
bool addTimeIsElapsed(socket_timer_t *timer, uint16_t msElapsed);
void initTimer(socket_timer_t* t, uint16_t elapseTime);
typedef struct socket{
    socket_type_e role;
    socket_state_e state;
    ConTup_t connection;

    uint8_t sendBuffer[TCP_BUFFER_SIZE];
    uint16_t sndBuffHead; //Circular: start of buffer / unacked data
    uint16_t sndBuffTail; //Circular: end of data / write position

    uint16_t sendSeqNum;        //Absolute: next sequence number to send
    uint16_t expectedSeqNum;    //Absolute: next expected sequence number to receive
    uint16_t unAckedSeq;        //Absolute: seq number of start of unacked data
    uint16_t remoteWindow;         // Non-local size of receiver window

    uint8_t receiveBuffer[TCP_BUFFER_SIZE];
    uint16_t rcvBuffHead; //start of data in buffer
    uint16_t rcvBuffTail; //end of data in buffer

    

    uint16_t RTTms;                     //Estimated Round Trip Time in milliseconds
    socket_timer_t ackTimer;            //timer for delayed or lost acks/packets
    socket_timer_t closeTimer;          //timer for closing connection after FIN
    socket_timer_t stopWatch;           //stopwatch for measuring RTT
}socket_t;
void initSocket(socket_t* s);
void advanceSendSequence(socket_t* s, TCP_hdr* pktTCP);
void advanceExpectedSeqNum(socket_t* s, TCP_hdr* pktTCP);


void initConnection(ConTup_t* connection, uint8_t srcPort, uint8_t destPort, uint8_t srcAddr, uint8_t destAddr){
    connection->srcPort=srcPort;
    connection->destPort=destPort;
    connection->srcAddr=srcAddr;
    connection->destAddr=destAddr;
}
ConTup_t reverseConnection(ConTup_t* connection){
    ConTup_t rev;
    rev.srcPort=connection->destPort;
    rev.destPort=connection->srcPort;
    rev.srcAddr=connection->destAddr;
    rev.destAddr=connection->srcAddr;
    return rev;
}


void initTimer(socket_timer_t* t, uint16_t elapseTime){
    t->status=FALSE;
    t->elapseTimeMS=elapseTime;
    t->timeMSSinceElapse=0;
}
bool addTimeIsElapsed(socket_timer_t *timer, uint16_t msElapsed){
    uint16_t old;
    if (timer->elapseTimeMS==0)return FALSE; //avoid div by 0 errors

    old=timer->timeMSSinceElapse;
    timer->timeMSSinceElapse=(timer->timeMSSinceElapse+msElapsed)%(timer->elapseTimeMS);
    if (old+msElapsed >= timer->elapseTimeMS) return TRUE;
    return FALSE;
}


void initSocket(socket_t* s){
    s->state=SOCKET_CLOSED;
    s->role=SERVER;//default to server
    s->sndBuffHead=0;
    s->sndBuffTail=0;
    s->unAckedSeq=0;

    s->sendSeqNum=0;
    s->expectedSeqNum=0;
    s->remoteWindow=TCP_BUFFER_SIZE;

    s->rcvBuffHead=0;
    s->rcvBuffTail=0;

    s->RTTms=10000; //default RTT 10 seconds
    initTimer(&(s->ackTimer), s->RTTms);
    initTimer(&(s->closeTimer), 60000);
    initTimer(&(s->stopWatch), 60000);
}

socket_t* findSocketByConnection(ConTup_t* connection, socket_t* socketList){
    socket_t* foundSocket;
    int i;
    foundSocket = NULL;
    for(i=0; i<NUM_TCP_SOCKETS; i++){
        if (socketList[i].state == SOCKET_CLOSED) continue;
        if ((socketList[i].connection.srcAddr == connection->srcAddr) &&
            (socketList[i].connection.srcPort == connection->srcPort) &&
            (socketList[i].connection.destAddr == connection->destAddr) &&
            (socketList[i].connection.destPort == connection->destPort)){
                foundSocket = &socketList[i];
        }
    }
    return foundSocket;
}
socket_t* findListeningSocket(uint8_t port, socket_t* socketList){
    socket_t* foundSocket;
    int i;
    foundSocket = NULL;
    for(i=0; i<NUM_TCP_SOCKETS; i++){
        if (socketList[i].state == SOCKET_CLOSED) continue;
        if (socketList[i].connection.srcPort == port && socketList[i].state == SOCKET_LISTEN){
                foundSocket = &socketList[i];
        }
    }
    return foundSocket;
}

socket_t* allocateSocket(ConTup_t* connection, socket_t* socketList){
    socket_t* foundSocket;
    int i;
    foundSocket = NULL;
    for(i=0; i<NUM_TCP_SOCKETS; i++){
        if (socketList[i].state == SOCKET_CLOSED){
            foundSocket = &socketList[i];
            foundSocket->connection = *connection;
            break;
        }
    }
    return foundSocket;
}

void advanceSendSequence(socket_t* s, TCP_hdr* pktTCP){
    if ((pktTCP->flag & SYN) || (pktTCP->flag & FIN)) s->sendSeqNum++;
    else if (pktTCP->flag & DAT) s->sendSeqNum+=pktTCP->len;

}
void advanceExpectedSeqNum(socket_t* s, TCP_hdr* pktTCP){
    uint16_t inc = 0;

    if (pktTCP->flag & SYN) inc++;
    if (pktTCP->flag & FIN) inc++;
    if (pktTCP->flag & DAT) inc += pktTCP->len;

    s->expectedSeqNum += inc;
}
int calcBuffFreeSpace(socket_t* s, bool isRCVBuffer){
    int bufferTail;
    int bufferHead;

    if (isRCVBuffer){
        bufferTail = s->rcvBuffTail;
        bufferHead = s->rcvBuffHead;
    }
    else{
        bufferTail = s->sndBuffTail;
        bufferHead = s->sndBuffHead;
    }
    if (bufferTail >= bufferHead){
        return TCP_BUFFER_SIZE - (bufferTail - bufferHead) - 1;
    }
    else{
        return (bufferHead - bufferTail) - 1;
    }
}


void logTCPPacketInfo(TCP_hdr* pktTCP){
    dbg(TRANSPORT_CHANNEL, "TCP Packet Log --\n| SrcAddr: %d | SrcPort: %d | DestAddr: %d | DestPort: %d |\n| SeqNum: %d | AckNum: %d | Flags: %d | ADVWindowSize: %d | Len: %d\n",
        pktTCP->connection.srcAddr,
        pktTCP->connection.srcPort,
        pktTCP->connection.destAddr,
        pktTCP->connection.destPort,
        pktTCP->seqNum,
        pktTCP->ackNum,
        pktTCP->flag,
        pktTCP->advertisedWindow,
        pktTCP->len);
}

void logTCPSocketState(socket_t* s){
    dbg(TRANSPORT_CHANNEL, 
    "TCP Socket Log --\n| Role: %s | State: %d | SrcAddr: %d | SrcPort: %d | DestAddr: %d | DestPort: %d |\n| SendSeqNum: %d | ExpectedSeqNum: %d | UnAckedSeq: %d | remoteWindow: %d | RTTms: %d |\n| sendBuffer Head: %d | sendBuffer Tail: %d | receiveBuffer Head: %d | receiveBuffer Tail: %d |\n",
        (s->role == SERVER) ? "SERVER" : "CLIENT",
        s->state,
        s->connection.srcAddr,
        s->connection.srcPort,
        s->connection.destAddr,
        s->connection.destPort,
        s->sendSeqNum,
        s->expectedSeqNum,
        s->unAckedSeq,
        s->remoteWindow,
        s->RTTms,
        s->sndBuffHead,
        s->sndBuffTail,
        s->rcvBuffHead,
        s->rcvBuffTail);
}

void updateRTTms(socket_t* s, uint16_t sampleRTT){
    uint16_t ALPHA_NUMERATOR;
    uint16_t ALPHA_DENOMINATOR;

    ALPHA_NUMERATOR = 1;
    ALPHA_DENOMINATOR = 10;

    //exponential weighted moving average
    s->RTTms=(ALPHA_NUMERATOR*(sampleRTT) + (ALPHA_DENOMINATOR-ALPHA_NUMERATOR)*s->RTTms)/ALPHA_DENOMINATOR;
    if (s->RTTms < 100) s->RTTms = 100; //minimum RTT of 100ms
    else if (s->RTTms > 60000) s->RTTms = 60000; //maximum RTT of 60s

    //Update ack timer elapse time
    s->ackTimer.elapseTimeMS = s->RTTms;
}


#endif