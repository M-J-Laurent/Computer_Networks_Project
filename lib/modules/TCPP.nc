#include <Timer.h>

#include "../../includes/packet.h"
#include "../../includes/TCP_helpers.h"



module TCPP{
    provides interface TCP;

    uses interface Timer<TMilli> as TCPTimer;

    uses interface IP;
}

implementation{
    socket_t ports[NUM_TCP_SOCKETS];
    const int clockIntervalMS=100;

    //clock variables
    bool updateTimersTaskRunning = FALSE;
    uint32_t deltaTimeMS=0;

    //funcs
    
    error_t sendFromBuffer(socket_t* s);


    command void TCP.boot(){
        int i;
        for (i=0;i<NUM_TCP_SOCKETS; i++){
            initSocket(&ports[i]);
        }
        call TCPTimer.startPeriodic(clockIntervalMS);
    }

    command error_t TCP.establishSocketClientAndBuffer(uint8_t destAddr, uint8_t srcPort, uint8_t destPort, void* data, int length){
        error_t res;
        res= call TCP.establishSocketClient(destAddr, srcPort, destPort);
        if (res != SUCCESS) return res;
        res= call TCP.sendToBuffer( (ConTup_t){srcPort, destPort, TOS_NODE_ID, destAddr}, data, length);
        call TCP.printBufferAsINT(srcPort, destAddr, destPort, FALSE);
        return res;
    }
    command error_t TCP.establishSocketClient(uint8_t destAddr, uint8_t srcPort, uint8_t destPort){
        socket_t* currentSocket;
        ConTup_t attemptedConnection;
        uint8_t syn_buff[PACKET_MAX_PAYLOAD_SIZE];

        TCP_hdr* synPkt = (TCP_hdr*)syn_buff;

        initConnection(&attemptedConnection, srcPort, destPort, TOS_NODE_ID, destAddr);
        currentSocket=allocateSocket(&attemptedConnection, ports);
        if (currentSocket==NULL) return FAIL;

        currentSocket->role = CLIENT;
        currentSocket->state = SOCKET_SYN_SENT;

        //send SYN TCP Pack
        synPkt->flag=SYN;
        synPkt->seqNum=currentSocket->sendSeqNum;
        synPkt->ackNum=0;
        synPkt->len=0;
        synPkt->advertisedWindow = calcBuffFreeSpace(currentSocket, TRUE);
        synPkt->connection = currentSocket->connection;

        call IP.send(syn_buff, destAddr,  PROTOCOL_TCP);

        advanceSendSequence(currentSocket, synPkt);
        //start retransmission timer and stopwatch
        initTimer(&(currentSocket->ackTimer), currentSocket->RTTms);
        currentSocket->ackTimer.status=TRUE;
        initTimer(&(currentSocket->stopWatch), 60000);
        currentSocket->stopWatch.status=TRUE;

        dbg(TRANSPORT_CHANNEL, "| Client Node: %d | port: %d | starting handshake with | Server addr: %d | dest port: %d | SYN is sent\n", 
                                            TOS_NODE_ID, srcPort,                                   destAddr, destPort);
        return SUCCESS;
    }
    command error_t TCP.establishSocketServer(uint8_t srcPort){
        socket_t* currentSocket;
        ConTup_t attemptedConnection;
        initConnection(&attemptedConnection, srcPort, 0, TOS_NODE_ID, 0);//default dest port and addr to 0 for listening socket
        currentSocket=allocateSocket(&attemptedConnection, ports);
        if (currentSocket==NULL) return FAIL;
        
        currentSocket->role = SERVER;
        currentSocket->state=SOCKET_LISTEN;

        dbg(TRANSPORT_CHANNEL, "Listening on Node: %d, for a connection on port: %d\n", TOS_NODE_ID, srcPort);

        return SUCCESS;
    }

    error_t receiveSetUpTearDown(socket_t* currentSocket, TCP_hdr* pktTCP){
        uint8_t reply_buff[PACKET_MAX_PAYLOAD_SIZE];
        TCP_hdr* replyPkt = (TCP_hdr*)reply_buff;

        

        initConnection(&replyPkt->connection,       //reversed dest and src ports/addrs
                        pktTCP->connection.destPort, 
                        pktTCP->connection.srcPort, 
                        TOS_NODE_ID, 
                        pktTCP->connection.srcAddr);
        replyPkt->seqNum = currentSocket->sendSeqNum;
        replyPkt->ackNum = currentSocket->expectedSeqNum;
        replyPkt->advertisedWindow = calcBuffFreeSpace(currentSocket, TRUE);
        replyPkt->len = 0;

        //setup a connection   
        if(currentSocket->state==SOCKET_LISTEN && (pktTCP->flag == SYN)){//server is listening and recieves a SYN send a SYN + ACK
            socket_t* allocatedSocket;
            ConTup_t attemptedConnection;

            //allocate a new socket for the connection
            attemptedConnection=reverseConnection(&pktTCP->connection);
            allocatedSocket=allocateSocket(&attemptedConnection, ports);
            allocatedSocket->state=SOCKET_SYN_RCVD;
            allocatedSocket->role=SERVER;
            advanceSendSequence(allocatedSocket, replyPkt);
            advanceExpectedSeqNum(allocatedSocket, pktTCP);//will not be advanced outside because the outside socket is just the listening one
            
            //send SYN ACK
            replyPkt->flag = SYN | ACK; // gives us both a syn and ack at the same time
            call IP.send(reply_buff, replyPkt->connection.destAddr,  PROTOCOL_TCP);
            dbg(TRANSPORT_CHANNEL, "Server: %d | port: %d, recieved SYN from Client: %d | port: %d transitioning to SOCKET_SYN_RCVD and sending SYN ACK\n", 
                                TOS_NODE_ID, replyPkt->connection.srcPort, replyPkt->connection.destAddr, replyPkt->connection.destPort);

            //start retransmission timer and stopwatch
            initTimer(&(allocatedSocket->ackTimer), allocatedSocket->RTTms);
            allocatedSocket->ackTimer.status=TRUE;
            initTimer(&(allocatedSocket->stopWatch), 60000);
            allocatedSocket->stopWatch.status=TRUE;
            return SUCCESS;
        }
        else if(currentSocket->state==SOCKET_SYN_RCVD && (pktTCP->flag & SYN)){ //server recieves a repeated SYN while in SYN RCVD
            replyPkt->flag = SYN | ACK; // gives us both a syn and ack at the same time
            //we are resending a SYN ACK
            dbg(TRANSPORT_CHANNEL, "Resending SYN ACK due to repeated syn from already open connection on port: %d\n", currentSocket->connection.srcPort);
            replyPkt->seqNum = currentSocket->unAckedSeq;
            call IP.send(reply_buff, replyPkt->connection.destAddr,  PROTOCOL_TCP);
        }
        else if((currentSocket->state==SOCKET_SYN_SENT || currentSocket->state==SOCKET_ESTABLISHED) && (pktTCP->flag & (SYN | ACK))){ //client recieves a SYN+ACK while having sent a SYN
            dbg(TRANSPORT_CHANNEL, "Client: %d, recieved SYN ACK from Server: %d transitioning to SOCKET_ESTABLISHED and sending ACK\n", TOS_NODE_ID, replyPkt->connection.destAddr);
            currentSocket->state=SOCKET_ESTABLISHED;
            currentSocket->connection.destAddr=pktTCP->connection.srcAddr;
            currentSocket->connection.destPort=pktTCP->connection.srcPort;
            
            replyPkt->flag = ACK;

            call IP.send(reply_buff, replyPkt->connection.destAddr,  PROTOCOL_TCP);

            //stop retransmission timer and stopwatch and update RTT
            updateRTTms(currentSocket, currentSocket->stopWatch.timeMSSinceElapse);
            initTimer(&(currentSocket->ackTimer), currentSocket->RTTms);
            initTimer(&(currentSocket->stopWatch), 60000);
        }
        else if(currentSocket->state==SOCKET_SYN_RCVD && (pktTCP->flag & ACK)){//server recieved ACK from client
            if(pktTCP->ackNum != currentSocket->sendSeqNum){
                dbg(TRANSPORT_CHANNEL, "Server: %d, recieved invalid ACK from Client: %d cannot transition to established dropping packet\n", TOS_NODE_ID, replyPkt->connection.destAddr);
                logTCPPacketInfo(pktTCP);
                return FAIL;
            }
            currentSocket->state = SOCKET_ESTABLISHED;

            //stop retransmission timer and stopwatch and update RTT
            updateRTTms(currentSocket, currentSocket->stopWatch.timeMSSinceElapse);
            initTimer(&(currentSocket->ackTimer), currentSocket->RTTms);
            initTimer(&(currentSocket->stopWatch), 60000);

            dbg(TRANSPORT_CHANNEL, "Server: %d, recieved ACK from Client: %d transitioning to SOCKET_ESTABLISHED\n", TOS_NODE_ID, replyPkt->connection.destAddr);
        }

        //Tear Down a connection
        else if((currentSocket->state==SOCKET_ESTABLISHED || currentSocket->state==SOCKET_CLOSE_WAIT) && (pktTCP->flag == FIN)){//client/server in established state that recieves a FIN
            currentSocket->state=SOCKET_CLOSE_WAIT;
            dbg(TRANSPORT_CHANNEL, "%s: %d | port: %d recieved FIN from Initiator %s: %d | port: %d,  transitioning to SOCKET_CLOSE_WAIT and sending ACK\n", 
                            (currentSocket->role==CLIENT)? "CLIENT":"SERVER",TOS_NODE_ID, replyPkt->connection.srcPort, 
                            (currentSocket->role==CLIENT)? "SERVER":"CLIENT" ,replyPkt->connection.destAddr, replyPkt->connection.destPort);

            //send an ACK for the FIN
            replyPkt->flag = ACK;
            call IP.send(reply_buff, replyPkt->connection.destAddr,  PROTOCOL_TCP);


        }
        else if(currentSocket->state==SOCKET_FIN_WAIT_1 && (pktTCP->flag == ACK)){
            currentSocket->state=SOCKET_FIN_WAIT_2;
            dbg(TRANSPORT_CHANNEL, "Initiator %s: %d | port: %d recieved ACK to the FIN from %s: %d | port: %d,  transitioning to SOCKET_FIN_WAIT_2\n", 
                            (currentSocket->role==CLIENT)? "CLIENT":"SERVER",TOS_NODE_ID, replyPkt->connection.srcPort, 
                            (currentSocket->role==CLIENT)? "SERVER":"CLIENT" ,replyPkt->connection.destAddr, replyPkt->connection.destPort);
            //stop retransmission timer and stopwatch and update RTT
            updateRTTms(currentSocket, currentSocket->stopWatch.timeMSSinceElapse);
            initTimer(&(currentSocket->ackTimer), currentSocket->RTTms);
            initTimer(&(currentSocket->stopWatch), 60000);


        }
        //if the fin timer is not out by the time the other side sends its fin close the connection and send the last ack
        else if(currentSocket->state==SOCKET_FIN_WAIT_2 && (pktTCP->flag & FIN)){
            currentSocket->state=SOCKET_CLOSE_TIMER;
            currentSocket->closeTimer.status=TRUE;
    
            dbg(TRANSPORT_CHANNEL, "Initiator %s: %d | port: %d recieved final FIN from %s: %d | port: %d, closing connection and sending last ACK\n", 
                            (currentSocket->role==CLIENT)? "CLIENT":"SERVER",TOS_NODE_ID, replyPkt->connection.srcPort, 
                            (currentSocket->role==CLIENT)? "SERVER":"CLIENT" ,replyPkt->connection.destAddr, replyPkt->connection.destPort);
            
            //send the Last Ack
            replyPkt->flag = ACK;

            //send an ack
            call IP.send(reply_buff, replyPkt->connection.destAddr,  PROTOCOL_TCP);
        }
        else if(currentSocket->state==SOCKET_LAST_ACK && (pktTCP->flag == ACK)){//client/server in established state that recieves a FIN
            currentSocket->state=SOCKET_CLOSE_TIMER;
            currentSocket->closeTimer.status=TRUE;

            dbg(TRANSPORT_CHANNEL, "%s: %d | port: %d recieved LAST ACK from %s: %d | port: %d,  closing connection\n", 
                            (currentSocket->role==CLIENT)? "CLIENT":"SERVER",TOS_NODE_ID, replyPkt->connection.srcPort, 
                            (currentSocket->role==CLIENT)? "SERVER":"CLIENT" ,replyPkt->connection.destAddr, replyPkt->connection.destPort);
            //stop retransmission timer and stopwatch and update RTT
            updateRTTms(currentSocket, currentSocket->stopWatch.timeMSSinceElapse);
            initTimer(&(currentSocket->ackTimer), currentSocket->RTTms);
            initTimer(&(currentSocket->stopWatch), 60000);
        }
        return SUCCESS;
    }

    void handleDataPacket(socket_t* currentSocket, TCP_hdr* pktTCP){
        uint8_t i;
        uint8_t ack_buff[PACKET_MAX_PAYLOAD_SIZE];
        TCP_hdr* ackPkt = (TCP_hdr*)ack_buff;

        
        if (pktTCP->len > calcBuffFreeSpace(currentSocket, TRUE)){
            //not enough space in receive buffer drop packet
            dbg(TRANSPORT_CHANNEL,"Dropped DATA TCP packet at Node: %d due to insufficient receive buffer space\n", TOS_NODE_ID);
            return;
        }

        //store data in receive buffer
        for (i=0; i<pktTCP->len; i++){
            currentSocket->receiveBuffer[(currentSocket->rcvBuffTail+i)%TCP_BUFFER_SIZE]=pktTCP->data[i];
        }
        currentSocket->rcvBuffTail=(currentSocket->rcvBuffTail+pktTCP->len)%TCP_BUFFER_SIZE;
        //signal data received event
        signal TCP.dataReceived(currentSocket->connection, pktTCP->len);

        //send ack for data received
        
        initConnection(&ackPkt->connection,       //reversed dest and src ports/addrs
                        pktTCP->connection.destPort, 
                        pktTCP->connection.srcPort, 
                        TOS_NODE_ID, 
                        pktTCP->connection.srcAddr);
        ackPkt->flag = ACK;
        ackPkt->seqNum = currentSocket->sendSeqNum;
        ackPkt->ackNum = currentSocket->expectedSeqNum;
        ackPkt->advertisedWindow = calcBuffFreeSpace(currentSocket, TRUE);
        ackPkt->len = 0;


        call IP.send((uint8_t*)ackPkt, ackPkt->connection.destAddr,  PROTOCOL_TCP);
    }

    

    command void TCP.receive(uint8_t* pkt){
        uint8_t pkt_buff[PACKET_MAX_PAYLOAD_SIZE];
        TCP_hdr* pktTCP;
        ConTup_t attemptedConnection;
        socket_t* currentSocket;
        socket_state_e oldState;


        dbg(TRANSPORT_CHANNEL,"TCP Packet received at Node: %d\n", TOS_NODE_ID);
        memcpy(pkt_buff,pkt, PACKET_MAX_PAYLOAD_SIZE);
        pktTCP=(TCP_hdr*)pkt_buff;

        attemptedConnection=reverseConnection(&pktTCP->connection);
        currentSocket=findSocketByConnection(&attemptedConnection, ports);
        if (currentSocket==NULL && (pktTCP->flag & SYN) ){
            //possible new connection attempt on a listening socket
            currentSocket=findListeningSocket(pktTCP->connection.destPort, ports);
        }
        if (currentSocket==NULL){
            //no corresponding socket drop packet
            dbg(TRANSPORT_CHANNEL,"Dropped TCP packet at Node: %d due to no corresponding socket\n", TOS_NODE_ID);
            return;
        }
        if (currentSocket==NULL){
            dbg(TRANSPORT_CHANNEL,"Dropped TCP packet at Node: %d due to incorrect connection tupple\n", TOS_NODE_ID);
            dbg(TRANSPORT_CHANNEL,"Received: srcPort:%d destPort:%d destAddr:%d\n\n",
                pktTCP->connection.srcPort,
                pktTCP->connection.destPort,
                pktTCP->connection.destAddr);
            return;
        }
        // dbg(TRANSPORT_CHANNEL,"recieved TCP:%d state:%d\n",pktTCP->flag, currentSocket->state);
        
        //if we have recieved a packet out of order drop it unless we are in the setup phase
        if (pktTCP->seqNum != currentSocket->expectedSeqNum && 
            currentSocket->state != SOCKET_LISTEN &&
            currentSocket->state != SOCKET_SYN_SENT &&
            currentSocket->state != SOCKET_SYN_RCVD &&
            pktTCP->flag != SYN + FIN){ //out of order data packet{
            dbg(TRANSPORT_CHANNEL,"Dropped out of order TCP packet at Node: %d\n", TOS_NODE_ID);
            logTCPSocketState(currentSocket);
            logTCPPacketInfo(pktTCP);
            dbg(TRANSPORT_CHANNEL, "\n");

            return;
        }
        oldState=currentSocket->state;
        //this prevents the listening socket from advancing its expected seq num
        if (currentSocket->state != SOCKET_LISTEN) advanceExpectedSeqNum(currentSocket, pktTCP);
        
        // if not a data pack we could be in the setup/tear down process
        
        if (((pktTCP->flag & ACK) && currentSocket->state != SOCKET_ESTABLISHED) || (pktTCP->flag & (SYN | FIN))){
            dbg(TRANSPORT_CHANNEL,"CNTRL TCP packet received at Node: %d\n", TOS_NODE_ID);
            receiveSetUpTearDown(currentSocket, pktTCP);
        }
        if (pktTCP->flag & DAT){ //data packet
            dbg(TRANSPORT_CHANNEL,"DATA TCP packet received at Node: %d\n", TOS_NODE_ID);
            handleDataPacket(currentSocket, pktTCP);
        }
        if (pktTCP->flag & ACK){
            if (pktTCP->ackNum > currentSocket->sendSeqNum) return; //something we did not send drop
            if (pktTCP->ackNum > currentSocket->unAckedSeq){
                dbg(TRANSPORT_CHANNEL,"ACK TCP packet received at Node: %d\n", TOS_NODE_ID);
                //update data pointers/indexers
                if(currentSocket->state == SOCKET_ESTABLISHED && oldState == SOCKET_ESTABLISHED){//prevents cntrl packets from moving the buffer pointers
                    currentSocket->sndBuffHead = (currentSocket->sndBuffHead+ (pktTCP->ackNum - currentSocket->unAckedSeq)) % TCP_BUFFER_SIZE;
                }
                currentSocket->unAckedSeq = pktTCP->ackNum;
                currentSocket->remoteWindow=pktTCP->advertisedWindow;
                
                //calibrate RTT
                if (currentSocket->stopWatch.status){
                    
                    //calibrate RTT and reset ack timer
                    updateRTTms(currentSocket, currentSocket->stopWatch.timeMSSinceElapse);
                    initTimer(&(currentSocket->ackTimer), currentSocket->RTTms);

                    //stop and reset stopwatch
                    initTimer(&(currentSocket->stopWatch), 60000);
                }
                sendFromBuffer(currentSocket);
            
            
            }
        }
        


        logTCPSocketState(currentSocket);
        logTCPPacketInfo(pktTCP);
        dbg(TRANSPORT_CHANNEL, "\n");
    }

    command error_t TCP.closeConnection(uint8_t srcPort, uint8_t destAddr, uint8_t destPort){
        uint8_t fin_buff[PACKET_MAX_PAYLOAD_SIZE];
        TCP_hdr* finPkt = (TCP_hdr*)fin_buff;
        socket_t* currentSocket;

        currentSocket=findSocketByConnection(& (ConTup_t){srcPort, destPort, TOS_NODE_ID, destAddr}, ports);
        if (currentSocket==NULL) return FAIL;

        if (currentSocket->sendSeqNum != currentSocket->unAckedSeq){
            //there is still unacked data to be sent
            dbg(TRANSPORT_CHANNEL,"Cannot close connection on port: %d there is still unacked data to be sent\n", srcPort);

            return FAIL;
        }
        else if (currentSocket->state == SOCKET_ESTABLISHED){
            //proceed to close connection
            currentSocket->state=SOCKET_FIN_WAIT_1;
            dbg(TRANSPORT_CHANNEL,"Recieved close command for port: %d sending FIN to %d | port: %d\n", 
                                    srcPort, currentSocket->connection.destAddr, currentSocket->connection.destPort);
        }
        else if (currentSocket->state == SOCKET_CLOSE_WAIT){
            //connection already closing just reset timer
            currentSocket->state=SOCKET_LAST_ACK;
            dbg(TRANSPORT_CHANNEL,"Recieved close command for port: %d sending final FIN to %d | port: %d\n", 
                                    srcPort, currentSocket->connection.destAddr, currentSocket->connection.destPort);
        }
        else{
            return FAIL;
        }

        //send FIN TCP Pack
        initConnection(&finPkt->connection,
                            currentSocket->connection.srcPort, 
                            currentSocket->connection.destPort, 
                            TOS_NODE_ID, 
                            currentSocket->connection.destAddr);
        finPkt->flag = FIN;
        finPkt->seqNum = currentSocket->sendSeqNum;
        finPkt->ackNum = currentSocket->expectedSeqNum;
        finPkt->advertisedWindow = calcBuffFreeSpace(currentSocket, TRUE);
        finPkt->len =0;
        call IP.send(fin_buff, finPkt->connection.destAddr,  PROTOCOL_TCP);
        advanceSendSequence(currentSocket, finPkt);

        //start retransmission timer and stopwatch
        initTimer(&(currentSocket->ackTimer), currentSocket->RTTms);
        currentSocket->ackTimer.status=TRUE;
        initTimer(&(currentSocket->stopWatch), 60000);
        currentSocket->stopWatch.status=TRUE;
        
        return SUCCESS;
    }

    command error_t TCP.sendToBuffer(ConTup_t connection, void* data, int length){
        socket_t* sendSocket;
        ConTup_t* sendCon;
        int i;
        uint8_t* inPtr;

        inPtr=(uint8_t*)data;

        //check for corresponding socket
        sendSocket=findSocketByConnection(&connection, ports);
        if (sendSocket==NULL) return FAIL;
        sendCon=&(sendSocket->connection);

        //check for correct connection
        if (connection.srcPort != sendCon->srcPort ||
            connection.destPort != sendCon->destPort ||
            connection.srcAddr != sendCon->srcAddr ||
            connection.destAddr != sendCon->destAddr) return FAIL;

        //check for overflowing send byte stream
        if (calcBuffFreeSpace(sendSocket, FALSE) < length) return FAIL;
        

        for (i=0; i<length; i++){
            sendSocket->sendBuffer[((i+sendSocket->sndBuffTail)%TCP_BUFFER_SIZE)]=inPtr[i];
        }
        sendSocket->sndBuffTail+=length;
        sendSocket->sndBuffTail%=TCP_BUFFER_SIZE;

        dbg(TRANSPORT_CHANNEL, "Added %d bytes to send buffer on port: %d\n", length, connection.srcPort);
        if(sendSocket->state == SOCKET_ESTABLISHED)sendFromBuffer(sendSocket);
        
        logTCPSocketState(sendSocket);
        return SUCCESS;
    }

    command error_t TCP.retreiveFromBuffer(ConTup_t connection, void* data, int length){
        socket_t* rtvSocket;
        ConTup_t* rtvCon;
        int i;
        uint8_t* dataPtr;


        dataPtr=(uint8_t*)data;

        //check for corresponding socket
        rtvSocket=findSocketByConnection(&connection, ports);
        if (rtvSocket==NULL) return FAIL;
        rtvCon=&(rtvSocket->connection);
        dbg(TRANSPORT_CHANNEL, "Retreive: rcvBuffHead is %d, reading %d bytes.\n", rtvSocket->rcvBuffHead, length);

        //check for correct connection
        if (connection.srcPort != rtvCon->srcPort ||
            connection.destPort != rtvCon->destPort ||
            connection.srcAddr != rtvCon->srcAddr ||
            connection.destAddr != rtvCon->destAddr) return FAIL;


        for (i=0; i<length;i++){
            dataPtr[i]=rtvSocket->receiveBuffer[(i+rtvSocket->rcvBuffHead)%TCP_BUFFER_SIZE];
        }
        rtvSocket->rcvBuffHead=(rtvSocket->rcvBuffHead+length)%TCP_BUFFER_SIZE;

        return SUCCESS;
    }

    error_t sendFromBuffer(socket_t* s){
        uint8_t TCPSendBuffer[PACKET_MAX_PAYLOAD_SIZE-1];//-1 for link Layer header info
        TCP_hdr* TCPPkt;
        int i;
        int effectiveWindow;
        int bytesToSend;
        int outstandingBytes;
        
        if (s->state != SOCKET_ESTABLISHED) return FAIL;
        if (s->sndBuffHead == s->sndBuffTail) return SUCCESS; //no data to send

        if(s->remoteWindow < GBN_WINDOW_SIZE * (PACKET_MAX_PAYLOAD_SIZE - sizeof(TCP_hdr))){
            effectiveWindow = s->remoteWindow;
        } else {
            effectiveWindow = GBN_WINDOW_SIZE * (PACKET_MAX_PAYLOAD_SIZE - sizeof(TCP_hdr));
        }

        if (s->sendSeqNum - s->unAckedSeq >= effectiveWindow){
            // Window is full, cannot send more data
            return FAIL;
        }

        if (s->sndBuffHead <= s->sndBuffTail){
            bytesToSend = s->sndBuffTail - s->sndBuffHead;
        } else {
            bytesToSend = (TCP_BUFFER_SIZE - s->sndBuffHead) + s->sndBuffTail;
        }
        if (bytesToSend <= 0) return SUCCESS; //no data to send

        outstandingBytes = s->sendSeqNum - s->unAckedSeq;
        dbg(TRANSPORT_CHANNEL, "Attempting to send %d bytes from buffer\n", 
                        bytesToSend);
        logTCPSocketState(s);

        TCPPkt=(TCP_hdr*)TCPSendBuffer;
        TCPPkt->connection=s->connection;
        TCPPkt->flag=DAT;
        TCPPkt->ackNum=s->expectedSeqNum;
        TCPPkt->advertisedWindow = calcBuffFreeSpace(s, TRUE);
        while(bytesToSend > outstandingBytes && outstandingBytes < effectiveWindow){
            for (i=0; i<PACKET_MAX_PAYLOAD_SIZE-1-sizeof(TCP_hdr);i++){
                if (outstandingBytes+i >= bytesToSend){
                    break;
                }
                TCPPkt->data[i]=s->sendBuffer[(i+(s->sndBuffHead)+outstandingBytes) %TCP_BUFFER_SIZE];
            }
            TCPPkt->seqNum=s->sendSeqNum;
            TCPPkt->len = i;
            call IP.send(TCPSendBuffer, s->connection.destAddr, PROTOCOL_TCP);

            outstandingBytes += i;
            advanceSendSequence(s, TCPPkt);
            dbg(TRANSPORT_CHANNEL, "Sent data from buffer on port:%d\n", 
                            s->connection.srcPort);
            dbg(TRANSPORT_CHANNEL, "Sent %c byte from buffer\n", 
                            (TCPPkt->data[0]<32 || TCPPkt->data[0]>126)? '.': (char)TCPPkt->data[0]);
            logTCPPacketInfo(TCPPkt);
        }
        s->stopWatch.status=TRUE;
        s->stopWatch.timeMSSinceElapse=0;
        if(!(s->ackTimer.status))s->ackTimer.status=TRUE;

        
        return SUCCESS;
    }

    error_t resendUnackedData(socket_t* s){
        uint8_t TCPSendBuffer[PACKET_MAX_PAYLOAD_SIZE-1];//-1 for link Layer header info
        TCP_hdr* TCPPkt;
        int i, byteToResend;
        uint16_t seqToResend;
        TCPPkt=(TCP_hdr*)TCPSendBuffer;
        if (s->sendSeqNum == s->unAckedSeq) return SUCCESS; //no unacked data to resend



        seqToResend = s->unAckedSeq;
        byteToResend=s->sndBuffHead;

        TCPPkt->connection=s->connection;
        TCPPkt->flag=DAT;
        TCPPkt->ackNum=s->expectedSeqNum;
        TCPPkt->advertisedWindow = calcBuffFreeSpace(s, TRUE);
        while (seqToResend < s->sendSeqNum){
            TCPPkt->seqNum=seqToResend;
            for (i=0; i<PACKET_MAX_PAYLOAD_SIZE-1-sizeof(TCP_hdr);i++){
                if ( (seqToResend + i) >= s->sendSeqNum){
                    break;
                }
                TCPPkt->data[i]=s->sendBuffer[(i+byteToResend) %TCP_BUFFER_SIZE];
            }
        
            TCPPkt->len = i;
            call IP.send(TCPSendBuffer, s->connection.destAddr, PROTOCOL_TCP);

            seqToResend += i;
            byteToResend=(byteToResend+i) %TCP_BUFFER_SIZE;
        }

         //reset stopwatch for RTT measurement
        s->stopWatch.status=TRUE;
        s->stopWatch.timeMSSinceElapse=0;
        return SUCCESS;
    }

    error_t resendControlPacket(socket_t* s){
        uint8_t ctrl_buff[PACKET_MAX_PAYLOAD_SIZE];
        TCP_hdr* ctrlPkt = (TCP_hdr*)ctrl_buff;

        initConnection(&ctrlPkt->connection,
                            s->connection.srcPort, 
                            s->connection.destPort, 
                            TOS_NODE_ID, 
                            s->connection.destAddr);
        ctrlPkt->seqNum = s->unAckedSeq;
        ctrlPkt->ackNum = s->expectedSeqNum;
        ctrlPkt->advertisedWindow = calcBuffFreeSpace(s, TRUE);
        ctrlPkt->len = 0;
        switch(s->state){
            case SOCKET_SYN_SENT:   
                dbg(TRANSPORT_CHANNEL, "Resending SYN on port: %d\n", s->connection.srcPort);
                ctrlPkt->flag = SYN;
                break;
            case SOCKET_SYN_RCVD:
                dbg(TRANSPORT_CHANNEL, "Resending SYN ACK on port: %d\n", s->connection.srcPort);
                ctrlPkt->flag = SYN | ACK;
                break;
            case SOCKET_FIN_WAIT_1:
                dbg(TRANSPORT_CHANNEL, "Resending FIN on port: %d\n", s->connection.srcPort);
                ctrlPkt->flag = FIN;
                break;
            case SOCKET_LAST_ACK:
                dbg(TRANSPORT_CHANNEL, "Resending final FIN on port: %d\n", s->connection.srcPort);
                ctrlPkt->flag = FIN;
                break;
            default:
                return FAIL;
        }
        

        call IP.send(ctrl_buff, ctrlPkt->connection.destAddr,  PROTOCOL_TCP);
        return SUCCESS;
    }


    //clock and timer handlers
    task void updateTimers(){
        int i;
        for(i=0; i<NUM_TCP_SOCKETS; i++){
            if (ports[i].state==SOCKET_CLOSED) continue;
            if (ports[i].ackTimer.status){
                if ((addTimeIsElapsed(&(ports[i].ackTimer),deltaTimeMS))){
                    dbg(TRANSPORT_CHANNEL, "ACK timer elapsed on port: %d resending unacked data\n", ports[i].connection.srcPort);
                    
                    if (ports[i].state != SOCKET_ESTABLISHED){
                        //resend control packet
                        resendControlPacket(&ports[i]);
                    }
                    else{
                        //resend unacked data
                        resendUnackedData(&ports[i]);
                    }
                    ports[i].stopWatch.timeMSSinceElapse=0; //reset stopwatch for RTT measurement as we asume the packet is lost
                    
                    ports[i].RTTms*=2; //exponential backoff
                    if (ports[i].RTTms>60000) ports[i].RTTms=60000;     //cap at 60s
                    initTimer(&(ports[i].ackTimer), ports[i].RTTms);    //reset ack timer
                    ports[i].ackTimer.status=TRUE;
                }
            }
            if (ports[i].closeTimer.status){
                if (addTimeIsElapsed(&(ports[i].closeTimer),deltaTimeMS)){
                    //close timer elapsed close socket
                    dbg(TRANSPORT_CHANNEL, "Connection on port: %d closed due to timeout\n", ports[i].connection.srcPort);
                    initSocket(&ports[i]);//reset socket
                } 
            }
            if (ports[i].stopWatch.status){
                if (addTimeIsElapsed(&(ports[i].stopWatch),deltaTimeMS)){
                    //really bad as the data has taken so long to be acked we have basically exceeded the close timeout
                }
            }
        }
        updateTimersTaskRunning = FALSE;
        deltaTimeMS = 0;
    }

    command void TCP.printBufferAsINT(uint16_t port,uint16_t destAddr, uint16_t destPort, bool isRCVBuffer){
        socket_t* currentSocket;
        uint8_t* bufferPtr;
        uint16_t bufferHead;
        int i,numInts;
        int val;

        currentSocket=findSocketByConnection(& (ConTup_t){port, destPort, TOS_NODE_ID, destAddr}, ports);
        if (currentSocket==NULL) {
            dbg(TRANSPORT_CHANNEL, "No socket found on port %d for printBuffer\n", port);
            return;
        }
        if (isRCVBuffer) {
            bufferPtr = currentSocket->receiveBuffer;
            bufferHead = currentSocket->rcvBuffHead;;
        } else {
            bufferPtr = currentSocket->sendBuffer;
            bufferHead = currentSocket->sndBuffHead;
        }
        numInts=(TCP_BUFFER_SIZE-calcBuffFreeSpace(currentSocket, isRCVBuffer))/2;
        dbg(TRANSPORT_CHANNEL, "\n");
        if (isRCVBuffer) {
            dbg(TRANSPORT_CHANNEL, "Receive Buffer Content on port %d from (Node %d, port %d):\n", port, destAddr, destPort);
        }
        else {
            dbg(TRANSPORT_CHANNEL, "Send Buffer Content on port %d to (Node %d, port %d):\n", port, destAddr, destPort);
        }
        for (i=0; i<numInts; i++){
            val=bufferPtr[(2*i+1+bufferHead) % TCP_BUFFER_SIZE]<<8 | bufferPtr[(2*i+bufferHead) % TCP_BUFFER_SIZE];
            dbg(TRANSPORT_CHANNEL, "Buffer[%d]=%d\n", i, val);
        }
        dbg(TRANSPORT_CHANNEL, "\n");
        

    }

    event void TCPTimer.fired() {
        if (!updateTimersTaskRunning) {
            updateTimersTaskRunning = TRUE;
            post updateTimers();
        } else {
            deltaTimeMS += clockIntervalMS;
        }

    }

    
    
        
}