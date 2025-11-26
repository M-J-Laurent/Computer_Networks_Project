#include <Timer.h>

#include "../../includes/packet.h"

#define NUM_TCP_SOCKETS 32

module TCPP{
    provides interface TCP;

    uses interface Timer<TMilli> as TCPTimer;

    uses interface IP;
}

implementation{
    
    typedef struct ConnectionTuple{
        uint8_t srcPort;
        uint8_t destPort;
        uint8_t srcAddr;
        uint8_t destAddr;
    }ConTup_t;
    void initConnection(ConTup_t* connection, uint8_t srcPort, uint8_t destPort, uint8_t srcAddr, uint8_t destAddr){
        connection->srcPort=srcPort;
        connection->destPort=destPort;
        connection->srcAddr=srcAddr;
        connection->destAddr=destAddr;
    }
    enum TCPFlags{//bitwise shifts allows for each flag to be masked in one byte such that in the 8 bit arrangement each bit represents one flag allows for both a syn and ack at the same time
        SYN = 1 << 0,// 0000 000x == 1
        ACK = 1 << 1,// 0000 00x0 == 2
        FIN = 1 << 2,// 0000 0x00 == 4
        DAT = 1 << 3 // 0000 x000 == 8
    };
    typedef struct TCP_hdr{
        ConTup_t connection;
        uint8_t flag;
        uint16_t seqNum;
        uint16_t ackNum;
        uint8_t len;
        uint8_t data[0];
    }TCP_hdr;
    typedef struct TCP_Pack{
        ConTup_t connection;
        uint8_t flag;
        uint16_t seqNum;
        uint16_t ackNum;
        uint8_t len;
        uint8_t data[PACKET_MAX_PAYLOAD_SIZE];
    }TCP_Pack;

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
    bool addTimeIsElapsed(socket_timer_t *timer, uint16_t msElapsed){
        if (timer->elapseTimeMS==0)return FALSE; //avoid div by 0 errors

        uint16_t old =timer->timeMSSinceElapse;
        timer->timeMSSinceElapse=(timer->timeMSSinceElapse+msElapsed)%(timer->elapseTimeMS);
        if (old+msElapsed >= timer->elapseTimeMS) return TRUE;
        return FALSE;
    }
    void bootClock(){
        call TCPTimer.startPeriodic(1);//1 ms clock
    }

    typedef struct socket{
        socket_type_e role;
        socket_state_e state;
        ConTup_t connection;
    
        uint8_t sendBuffer[1024];
        uint16_t sndBuffHead;
        uint16_t sndBuffTail;

        uint16_t sendSeqNum;
        uint16_t expectedSeqNum;

        TCP_Pack receiveBuffer[256];

        uint16_t RTTms;
        socket_timer_t ackTimer;
        socket_timer_t closeTimer;
    }socket_t;

    void initTimer(socket_timer_t* t, elapseTime){
        t->status=FALSE;
        t->elapseTimeMS=elapseTime;
        t->timeMSSinceElapse=0;
    }

    void initSocket(socket_t* s){
        s->state=SOCKET_CLOSED;
        s->role=SERVER;//default to server
        s->sndBuffHead=0;
        s->sndBuffTail=0;
        s->sendSeqNum=0;
        s->expectedSeqNum=0;
        s->RTTms=10;
        initTimer(&(s->ackTimer), s->RTTms);
        initTimer(&(s->closeTimer), 60000);
    }

    void advanceSendSequence(socket_t* s, uint8_t flag, uint8_t dataLen){
        if ((flag & SYN) || (flag & FIN)) (s->sendSeqNum)++;
        else if (flag & DAT) s->sendSeqNum+=dataLen;

    }
    void advanceExpectedSeqNum(socket_t* s, TCP_hdr* pktTCP){
        uint16_t inc = 0;

        if (pktTCP->flag & SYN) inc++;
        if (pktTCP->flag & FIN) inc++;
        if (pktTCP->flag & DAT) inc += pktTCP->len;

        s->expectedSeqNum += inc;
    }

    
    socket_t ports[NUM_TCP_SOCKETS];

    command void TCP.boot(){
        int i;
        for (i=0;i<NUM_TCP_SOCKETS; i++){
            initSocket(&ports[i]);
        }
        bootClock();
    }

    command error_t TCP.establishSocketClient(uint8_t destAddr, uint8_t srcPort, uint8_t destPort){
        socket_t* currentSocket;
        TCP_Pack synPkt;

        if (srcPort >= NUM_TCP_SOCKETS){
            return FAIL;
        }
        currentSocket=&ports[srcPort];
        if (currentSocket->state != SOCKET_CLOSED) return FAIL;

        currentSocket->role = CLIENT;
        currentSocket->state = SOCKET_SYN_SENT;
        initConnection(&currentSocket->connection, srcPort, destPort, TOS_NODE_ID, destAddr);

        //send SYN TCP Pack
        synPkt.flag=SYN;
        synPkt.seqNum=currentSocket->sendSeqNum;
        synPkt.ackNum=0;
        synPkt.len=0;
        synPkt.connection = currentSocket->connection;

        call IP.send((uint8_t*)&synPkt, destAddr,  PROTOCOL_TCP);
        advanceSendSequence(currentSocket, synPkt.flag, 0);
        dbg(TRANSPORT_CHANNEL, "| Client Node: %d | port: %d | starting handshake with | Server addr: %d | dest port: %d | SYN is sent\n", 
                                            TOS_NODE_ID, srcPort,                                   destAddr, destPort);

        return SUCCESS;
    }
    command error_t TCP.establishSocketServer(uint8_t srcPort){
        socket_t* currentSocket;
        if (srcPort >= NUM_TCP_SOCKETS){
            return FAIL;
        }
        currentSocket=&ports[srcPort];
        if (currentSocket->state != SOCKET_CLOSED) return FAIL;
        currentSocket->state=SOCKET_LISTEN;

        dbg(TRANSPORT_CHANNEL, "Listening on Node: %d, for a connection on port: %d\n", TOS_NODE_ID, srcPort);

        return SUCCESS;
    }

    error_t receiveSetUpTearDown(socket_t* currentSocket, TCP_hdr* pktTCP){
        TCP_Pack replyPkt;

        initConnection(&replyPkt.connection,       //reversed dest and src ports/addrs
                        pktTCP->connection.destPort, 
                        pktTCP->connection.srcPort, 
                        TOS_NODE_ID, 
                        pktTCP->connection.srcAddr);
        replyPkt.seqNum = currentSocket->sendSeqNum;
        replyPkt.ackNum = currentSocket->expectedSeqNum;
        replyPkt.len = 0;

        //setup a connection   
        if(currentSocket->state==SOCKET_LISTEN && (pktTCP->flag & SYN)){//server is listening and recieves a SYN send a SYN
            currentSocket->state=SOCKET_SYN_RCVD;
            dbg(TRANSPORT_CHANNEL, "Server: %d | port: %d, recieved SYN from Client: %d | port: %d\n", 
                                    TOS_NODE_ID, replyPkt.connection.srcPort, replyPkt.connection.destAddr, replyPkt.connection.destPort);

            replyPkt.flag = SYN | ACK; // gives us both a syn and ack at the same time
            call IP.send((uint8_t*)&replyPkt, replyPkt.connection.destAddr,  PROTOCOL_TCP);
            advanceSendSequence(currentSocket, replyPkt.flag, 0);
            
        }
        else if(currentSocket->state==SOCKET_SYN_SENT && (pktTCP->flag & (SYN | ACK))){ //client recieves a SYN+ACK while having sent a SYN
            if (pktTCP->ackNum != currentSocket->sendSeqNum) return FAIL;
            dbg(TRANSPORT_CHANNEL, "Client: %d, recieved SYN ACK from Server: %d\n", TOS_NODE_ID, replyPkt.connection.destAddr);
            currentSocket->state=SOCKET_ESTABLISHED;
            replyPkt.flag = ACK;

            call IP.send((uint8_t*)&replyPkt, replyPkt.connection.destAddr,  PROTOCOL_TCP);
        }
        else if(currentSocket->state==SOCKET_SYN_RCVD && (pktTCP->flag & ACK)){//server recieved ACK from client
            if(pktTCP->ackNum != currentSocket->sendSeqNum) return FAIL;
            currentSocket->state = SOCKET_ESTABLISHED;

            dbg(TRANSPORT_CHANNEL, "Server: %d, recieved ACK from Client: %d\n", TOS_NODE_ID, replyPkt.connection.destAddr);
        }

        //Tear Down a connection
        else if(currentSocket->state==SOCKET_ESTABLISHED && (pktTCP->flag == FIN)){//client/server in established state that recieves a FIN
            currentSocket->state=SOCKET_CLOSE_WAIT;
            dbg(TRANSPORT_CHANNEL, "%s: %d | port: %d recieved FIN from Initiator %s: %d | port: %d,  sending ACK\n", 
                            (currentSocket->role==CLIENT)? "CLIENT":"SERVER",TOS_NODE_ID, replyPkt.connection.srcPort, 
                            (currentSocket->role==CLIENT)? "SERVER":"CLIENT" ,replyPkt.connection.destAddr, replyPkt.connection.destPort);

            //send an ACK for the FIN
            replyPkt.flag = ACK;
            call IP.send((uint8_t*)&replyPkt, replyPkt.connection.destAddr,  PROTOCOL_TCP);

            //temporary as we dont have timer or buffer set up
            currentSocket->state=SOCKET_LAST_ACK;
            replyPkt.flag = FIN;
            
            call IP.send((uint8_t*)&replyPkt, replyPkt.connection.destAddr,  PROTOCOL_TCP);
            advanceSendSequence(currentSocket, replyPkt.flag, 0);
        }
        else if(currentSocket->state==SOCKET_FIN_WAIT_1 && (pktTCP->flag == ACK)){
            currentSocket->state=SOCKET_FIN_WAIT_2;
            dbg(TRANSPORT_CHANNEL, "Initiator %s: %d | port: %d recieved ACK to the FIN from %s: %d | port: %d,  sending ACK\n", 
                            (currentSocket->role==CLIENT)? "CLIENT":"SERVER",TOS_NODE_ID, replyPkt.connection.srcPort, 
                            (currentSocket->role==CLIENT)? "SERVER":"CLIENT" ,replyPkt.connection.destAddr, replyPkt.connection.destPort);
            //start timer to shut down do not send ack

        }
        //if the fin timer is not out by the time the other side sends its fin close the connection and send the last ack
        else if(currentSocket->state==SOCKET_FIN_WAIT_2 && (pktTCP->flag & FIN)){
            currentSocket->state=SOCKET_CLOSE_TIMER;
            currentSocket->closeTimer.status=TRUE;
    
            dbg(TRANSPORT_CHANNEL, "Initiator %s: %d | port: %d recieved final FIN from %s: %d | port: %d,  sending last ACK\n", 
                            (currentSocket->role==CLIENT)? "CLIENT":"SERVER",TOS_NODE_ID, replyPkt.connection.srcPort, 
                            (currentSocket->role==CLIENT)? "SERVER":"CLIENT" ,replyPkt.connection.destAddr, replyPkt.connection.destPort);
            
            //send the Last Ack
            replyPkt.flag = ACK;

            //send an ack without waiting for an ack back
            call IP.send((uint8_t*)&replyPkt, replyPkt.connection.destAddr,  PROTOCOL_TCP);
        }
        else if(currentSocket->state==SOCKET_LAST_ACK && (pktTCP->flag == ACK)){//client/server in established state that recieves a FIN
            currentSocket->state=SOCKET_CLOSE_TIMER;
            currentSocket->closeTimer.status=TRUE;

            dbg(TRANSPORT_CHANNEL, "%s: %d | port: %d recieved LAST ACK from %s: %d | port: %d,  closing connection\n", 
                            (currentSocket->role==CLIENT)? "CLIENT":"SERVER",TOS_NODE_ID, replyPkt.connection.srcPort, 
                            (currentSocket->role==CLIENT)? "SERVER":"CLIENT" ,replyPkt.connection.destAddr, replyPkt.connection.destPort);
        }
        return SUCCESS;
    }

    

    command void TCP.receive(uint8_t* pkt){
        uint8_t pkt_buff[PACKET_MAX_PAYLOAD_SIZE];
        TCP_hdr* pktTCP;

        socket_t* currentSocket;

        memcpy(pkt_buff,pkt, PACKET_MAX_PAYLOAD_SIZE);
        pktTCP=(TCP_hdr*)pkt_buff;

        if(pktTCP->connection.destPort>=NUM_TCP_SOCKETS) return;
        currentSocket=&ports[pktTCP->connection.destPort];

        if (currentSocket->state!=SOCKET_LISTEN){//if there exists an initiated connection
            //drop if it does not have the right connection tupple
            if (currentSocket->connection.destPort!=pktTCP->connection.srcPort || currentSocket->connection.destAddr!=pktTCP->connection.srcAddr) return;
            //drop if it does not have the right seqNum
            if (pktTCP->seqNum != currentSocket->expectedSeqNum) return;
        }
        advanceExpectedSeqNum(currentSocket, pktTCP);

        // dbg(TRANSPORT_CHANNEL,"recieved TCP:%d state:%d\n",pktTCP->flag, currentSocket->state);

        // if not a data pack we are in the setup/tear down process
        if (!(pktTCP->flag & DAT) &&  !(pktTCP==ACK)) {
            receiveSetUpTearDown(currentSocket, pktTCP);
            return;
        }
        
        if (pktTCP->ackNum > currentSocket->sendSeqNum) return; //something we did not send drop

        
    }

    command error_t TCP.closeConnection(uint8_t port){
        TCP_Pack finPkt;
        socket_t* currentSocket;

        if (port >= NUM_TCP_SOCKETS){
            return FAIL;
        }

        currentSocket=&ports[port];
        if (currentSocket->state == SOCKET_ESTABLISHED) return FAIL;
        currentSocket->state=SOCKET_FIN_WAIT_1;

        //send a FIN
        initConnection(&finPkt.connection,
                            currentSocket->connection.srcPort, 
                            currentSocket->connection.destPort, 
                            TOS_NODE_ID, 
                            currentSocket->connection.destAddr);
        finPkt.flag = FIN;
        finPkt.seqNum = currentSocket->sendSeqNum;
        finPkt.ackNum = currentSocket->expectedSeqNum;
        finPkt.len =0;
        call IP.send((uint8_t*)&finPkt, finPkt.connection.destAddr,  PROTOCOL_TCP);
        advanceSendSequence(currentSocket, finPkt.flag, 0);



        dbg(TRANSPORT_CHANNEL,"Recieved close command for port: %d sending FIN to %d | port: %d\n", 
                                    port, currentSocket->connection.destAddr, currentSocket->connection.destPort);
        return SUCCESS;
    }

    void send(socket_timer_t* socket){
        
    }

    task void updateTimers(){
        int i;
        for(i=0; i<NUM_TCP_SOCKETS; i++){
            if (ports[i].state==SOCKET_CLOSED) continue;

            if (ports[i].ackTimer.status){
                if ((addTimeIsElapsed(&(ports[i].ackTimer),1))){
                    //call a function that resends un acked data if ack timer has elapsed
                    
                }
            }
            if (ports[i].closeTimer.status){
                if (addTimeIsElapsed(&(ports[i].closeTimer),1)){
                    initSocket(&ports[i]);
                } 
            }
        }
    }

    event void TCPTimer.fired() {
        post updateTimers();
    }
        
}