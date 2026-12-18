#include "../../includes/packet.h"
#include "../../includes/protocol.h"
#include "../../includes/TCP_helpers.h"
#include "../../includes/App_helpers.h"
#include <string.h>

module SocketApplicationP {
    provides interface SocketApplication;
    uses interface TCP;
}

implementation {
    // Role management
    enum role { CLIENT, SERVER };
    uint8_t localRole;

    usrCred_t userList[MAX_USERS];//only need multiple if server but if client use slot 0 for buffer stuff
    usrCred_t* clientUsr; // for client will be connected at initialization;

    IncomingEvent_t incomingQueue[MAX_INCOMING_EVENTS];
    int queueHead = 0;
    int queueTail = 0;
    

    //initialization
    command void SocketApplication.boot(){
        int i;
        // Initialize user list
        for (i = 0; i < MAX_USERS; i++) {
            initCredential(&userList[i]);
        }
        clientUsr = &userList[0];//client data will be stored in the first part of userlist
        
    }

    // Client Commands
    //need to switch from tcp send to buffer to putting it in outstanding message queue
    command error_t SocketApplication.hello(uint8_t port,char* username) {
        char msg[MAX_MSG_LEN];
        ConTup_t localConnection;
        
        if (call TCP.establishSocketClient(SERVER_ADDRESS, port, SERVER_PORT) == FAIL) {
            dbg(GENERAL_CHANNEL,"Failed to connect to server\n");
            return FAIL;
        }

        localRole = CLIENT;
        // Initialize the client's usrCred structure
        localConnection = (ConTup_t){port, SERVER_PORT, TOS_NODE_ID, SERVER_ADDRESS};
        connectCredential(clientUsr, localConnection, username);

        //generate message and send to buffer
        snprintf(msg, MAX_MSG_LEN, "%s %s%s", stream[LOGIN], clientUsr->username, endOfMsg);
        dbg(GENERAL_CHANNEL, "Sending login to buffer: length: %d, message: %s", strlen(msg), msg);
        call TCP.sendToBuffer(clientUsr->connection, msg, strlen(msg));
        return SUCCESS;
    }

    command error_t SocketApplication.BroadCast(char* message) {
        char msg[MAX_MSG_LEN];
        if (localRole != CLIENT) return FAIL;//just in case but logically should not be called by server

        snprintf(msg, MAX_MSG_LEN, "%s %s%s", stream[MSG], message, endOfMsg);

        call TCP.sendToBuffer(clientUsr->connection, msg, strlen(msg));
        return SUCCESS;
    }

    command error_t SocketApplication.Whisper(char* destName, char* message) {
        char msg[MAX_MSG_LEN];
        if (localRole != CLIENT) return FAIL;//just in case but logically should not be called by server

        snprintf(msg, MAX_MSG_LEN, "%s %s %s%s", stream[WHISPER], destName, message, endOfMsg);

        call TCP.sendToBuffer(clientUsr->connection, msg, strlen(msg));
        return SUCCESS;
    }

    command error_t SocketApplication.ListUsers() {
        char msg[MAX_MSG_LEN];
        if (localRole != CLIENT) return FAIL;//just in case but logically should not be called by server

        snprintf(msg, MAX_MSG_LEN, "%s%s", stream[LISTUSR], endOfMsg);

        call TCP.sendToBuffer(clientUsr->connection, msg, strlen(msg));
        return SUCCESS;
    }

    //start server
    command error_t SocketApplication.startServerApp() {
        int i;
        // Set node to server role
        localRole = SERVER;
        // Clear previous user list
        for (i = 0; i < MAX_USERS; i++) {
            initCredential(&userList[i]);
        }
        // Prepare server TCP socket to listen
        if (call TCP.establishSocketServer(SERVER_PORT) == FAIL) {
            dbg(GENERAL_CHANNEL, "Failed to start server on port %d\n", SERVER_PORT);
            return FAIL;
        }
        dbg(GENERAL_CHANNEL, "Server started and listening on port %d\n", SERVER_PORT);
        return SUCCESS;
    }

    // Server Message Handlers
    void serverHandleLogin(ConTup_t conn, char* username) {
        usrCred_t* slot;
        char msg[MAX_MSG_LEN];
        char toSend[MAX_MSG_LEN];

        dbg(GENERAL_CHANNEL, "Server: login request from %s\n", username);
        // Check if username already exists
        slot=findUsrByName(username, userList);
        if (slot!=NULL) {
            if (slot->connected) {//if already connected, reject
                dbg(GENERAL_CHANNEL, "Username %s already logged in\n", username);
                return;
            }
        }else{
            slot=findUsrByConnection(conn, userList);//find the unkown user slot
        }
        if (!slot) {
            dbg(GENERAL_CHANNEL, "Server full or Invalid login attempt\n");
            return;
        }
        initCredential(slot);
        connectCredential(slot, conn, username);
        snprintf(msg, MAX_MSG_LEN, "%s welcome %s%s", stream[HELLO], username, endOfMsg);

        enqueueMessage(slot, msg);
        //need to make a task that dequeues messages of all usrs and sends them to the buffer
        if (dequeueMessage(slot, toSend)) {
            call TCP.sendToBuffer(conn, toSend, strlen(toSend));
        }
    }

    void serverHandleBroadcast(ConTup_t conn,char* message) {
        char msg[MAX_MSG_LEN];
        char toSend[MAX_MSG_LEN];
        usrCred_t* senderUsr;
        int i;

        senderUsr = findUsrByConnection(conn, userList);
        if (!senderUsr) {
            dbg(GENERAL_CHANNEL, "Server: Recieved Broadcast from invalid sender\n");
            return;
        }
        dbg(GENERAL_CHANNEL, "Server: broadcast from %s: %s\n", senderUsr->username, message);
        

        snprintf(msg, MAX_MSG_LEN, "%s %s %s%s", stream[MSG], senderUsr->username, message, endOfMsg);

        for (i = 0; i < MAX_USERS; i++) {
            if (userList[i].connected) {
                if (!enqueueMessage(&userList[i], msg)) {
                    dbg(GENERAL_CHANNEL, "Queue full for user %s, message dropped\n", userList[i].username);
                } else {
                    //need to make a task that dequeues messages of all usrs and sends them to the buffer
                    if (dequeueMessage(&userList[i], toSend)) {
                        call TCP.sendToBuffer(userList[i].connection, toSend, strlen(toSend));
                    }
                }
            }
        }
    }

    void serverHandleWhisper(ConTup_t conn, char* destUsr, char* message) {
        char msg[MAX_MSG_LEN];
        char toSend[MAX_MSG_LEN];
        usrCred_t* target;
        usrCred_t* sender;

        //check for valid user mappings
        sender = findUsrByConnection(conn, userList);
        if (!sender) {
            dbg(GENERAL_CHANNEL, "Server: Recieved Whisper from invalid sender\n");
            return;
        }
        target = findUsrByName(destUsr, userList);
        if (!target) {
            dbg(GENERAL_CHANNEL, "Server: recieved Whipser with invalid target from sender: %s\n", sender->username);
            return;
        }
        dbg(GENERAL_CHANNEL, "Server: whisper from: %s to %s: %s\n",target->username, destUsr, message);
        
        

        //generate whisper message to target
        snprintf(msg, MAX_MSG_LEN, "%s %s sent you %s%s", stream[WHISPER], sender->username, message, endOfMsg);

        if (enqueueMessage(target, msg)) {
            //need to make a task that dequeues messages of all usrs and sends them to the buffer
            if (dequeueMessage(target, toSend)) {
                call TCP.sendToBuffer(target->connection, toSend, strlen(toSend));
            }
        } else {
            dbg(GENERAL_CHANNEL, "Queue full for user %s, whisper dropped\n", target->username);
        }
    }

    void serverHandleListUsers(ConTup_t conn) {
        char msg[MAX_MSG_LEN];
        char toSend[MAX_MSG_LEN];
        int i;
        usrCred_t* usr;

        //form message
        msg[0] = '\0';//msg must be a valid c string for strcat to work
        strcat(msg, stream[LISTUSRRPLY]);
        strcat(msg, " ");
        for (i = 0; i < MAX_USERS; i++) {
            if (userList[i].connected) {
                strcat(msg, userList[i].username);
                strcat(msg, ",");
            }
        }
        strcat(msg, endOfMsg);

        usr = findUsrByConnection(conn, userList);
        if (usr) {
            enqueueMessage(usr, msg);
            //need to make a task that dequeues messages of all usrs and sends them to the buffer
            if (dequeueMessage(usr, toSend)) {
                call TCP.sendToBuffer(usr->connection, toSend, strlen(toSend));
            }
        }
    }

    // Client Message Handler definitions

    void clientHandleHello(char* msg) { dbg(GENERAL_CHANNEL, "Client: Logged in Server says - Hello %s\n", msg); }
    void clientHandleBroadcast(char* sender, char* text) { dbg(GENERAL_CHANNEL, "[%s]: %s\n", sender, text); }
    void clientHandleWhisper(char* from, char* text) { dbg(GENERAL_CHANNEL, "(whisper) %s: %s\n", from, text); }
    void clientHandleListReply(char* msg) { dbg(GENERAL_CHANNEL, "Users: %s\n", msg); }

    void handleMessage(usrCred_t* usr, int endOfMsgIndex) {
        char messageBuffer[MAX_MSG_LEN + 1]; // +1 for null terminator
        int8_t type;
        //tokenize message buffers
        char t1[30], t2[30], t3[100];

        if (!extractMessage(usr, endOfMsgIndex, messageBuffer)) {
            dbg(GENERAL_CHANNEL, "Failed to extract complete message from stream buffer for user %s\n", usr->username);
            return;
        }
        if (localRole==SERVER) {
            dbg(GENERAL_CHANNEL, "Server received complete message from user %s: %s\n", usr->username, messageBuffer);
        } else {
            dbg(GENERAL_CHANNEL, "Client received complete message from Server : %s\n", messageBuffer);
        }
        
        dbg(GENERAL_CHANNEL, "streamHead=%d, streamTail=%d, endOfMsgIndex=%d\n", usr->streamHead, usr->streamTail, endOfMsgIndex);
        //parse message into tokens
        extractTokens(messageBuffer, t1, t2, t3);//t1 is command type, t2 and t3 are args
        //determine command type
        if(!getCommandType(&type, t1)){
            dbg(GENERAL_CHANNEL, "Invalid command type in message: %s\n", messageBuffer);
            return;
        }
        //debug output
        if (localRole==SERVER) {
            dbg(GENERAL_CHANNEL, "Server processing command type %d from user %s\n", type, usr->username);
        } else {
            dbg(GENERAL_CHANNEL, "Client processing command type %d\n", type);
        }
        //check login status for server commands
        if (type != LOGIN && localRole == SERVER && !usr->loggedIn) {
            dbg(GENERAL_CHANNEL, "Server: user %s not logged in, ignoring command type %d\n", usr->username, type);
            return;
        }
        
        
        //process the message based on role and type
        if (localRole == SERVER) {
            switch (type) {
                case LOGIN: serverHandleLogin(usr->connection, t2); break;//t2 is username
                case MSG: serverHandleBroadcast(usr->connection, t2); break;//t2 is message
                case WHISPER: serverHandleWhisper(usr->connection, t2, t3); break;//t2 is recipient, t3 is message
                case LISTUSR: serverHandleListUsers(usr->connection); break;//t2 and t3 are unused
                default: dbg(GENERAL_CHANNEL, "Server: unhandled type %d\n", type); break;
            }
        } else { 
            switch (type) {
                case HELLO: clientHandleHello(t3); break;//t3 is username(should be clients own username)
                case MSG: clientHandleBroadcast(t2, t3); break;//t2 is sender, t3 is message
                case WHISPER: clientHandleWhisper(t2, t3); break;//t2 is sender, t3 is message
                case LISTUSRRPLY: clientHandleListReply(t2); break;//t2 contains the user list
                default: dbg(GENERAL_CHANNEL, "Client: unhandled type %d\n", type); break;
            }
        }
    }
    void handleUnkownUserStream(ConTup_t conn, char* msg, int len) {
        usrCred_t* currentUsr;
        char data[MAX_MSG_LEN];
        int previousLastChar;
        int endOfMsgIndex;
        int i;

        memcpy(data, msg, len);
        data[len] = '\0'; // Null-terminate for safe string printing

        //find a slot for possible user
        currentUsr = NULL;
        for (i = 0; i < MAX_USERS; i++) {
            if (!userList[i].connected) {
                currentUsr = &userList[i];
                connectCredential(currentUsr, conn, "unknown");
                currentUsr->loggedIn = FALSE;//mark as unkown user for now
                break;
            }
        }
        if (!currentUsr) {
            dbg(GENERAL_CHANNEL, "Server full. Closing connection from %d.\n", conn.srcAddr);
            call TCP.closeConnection(conn.srcPort, conn.destAddr, conn.destPort);
            return;
        }
        if(currentUsr->streamTail==0){
            previousLastChar=MAX_STREAM_BUFFER_SIZE-1;
        }
        else{
            previousLastChar = currentUsr->streamTail-1;
        }
        
        for (i = 0; i < len; i++) {
            currentUsr->rcvStreamBuffer[currentUsr->streamTail] = data[i];
            currentUsr->streamTail = (currentUsr->streamTail + 1) % MAX_STREAM_BUFFER_SIZE;
        }
        if (getCircularBufferFreeSpace(currentUsr->streamHead, currentUsr->streamTail, MAX_STREAM_BUFFER_SIZE) < MAX_MSG_LEN){//reset connection if unkown user exceeds max message length without login +1 for stream tail being non inclusive
            dbg(GENERAL_CHANNEL,"Unkown user has exceeded 1 message length without login");
            initCredential(currentUsr);
            return;
        }
        //check for complete messages in the receive buffer
        endOfMsgIndex = checkForMsgEnd(currentUsr);
        if (endOfMsgIndex != -1) {
            handleMessage(currentUsr, endOfMsgIndex);
        }
        


    }

    task void processIncomingEvent() {
        // Variables declared at the top of the function per TinyOS standard
        char data[MAX_MSG_LEN+1];//for null terminator
        usrCred_t* currentUsr;
        int previousTail;
        int endOfMsgIndex;
        int i;
        IncomingEvent_t Event;
        ConTup_t conn;
        int len;

        // Dequeue the next incoming event
        dequeueIncomingEvent(&Event, incomingQueue, &queueHead, &queueTail);
        conn = Event.conn;
        len = Event.len;

        // Locate the correct connection's application buffer
        if (localRole == CLIENT) {
            if (conn.destPort != SERVER_PORT || conn.destAddr != SERVER_ADDRESS) {
                return; //silent drop not for this application
            }
        }else{
            if (conn.srcPort != SERVER_PORT) {
                return; //silent drop not for this application
            }
        }
        if (len > MAX_MSG_LEN) {
            dbg(GENERAL_CHANNEL, "APP received data length %d exceeds MAX_MSG_LEN %d. Dropping.\n", len, MAX_MSG_LEN);//this is really bad should close connection but for now just drop
            return;
        }

        // Pull data from the TCP buffer
        call TCP.retreiveFromBuffer(conn, data, len);
        data[len] = '\0'; // Null-terminate for safe string printing
        dbg(GENERAL_CHANNEL, "APP data received %d bytes: %s\n", len, data);
        // for (i = 0; i < len; i++) {
        //     dbg(GENERAL_CHANNEL, "[%d] = 0x%02X '%c'\n", i, (unsigned char)data[i],
        //         (data[i] >= 32 && data[i] <= 126) ? data[i] : '.');
        // }

        currentUsr = findUsrByConnection(conn, userList);
        if (currentUsr == NULL) {
            dbg(GENERAL_CHANNEL, "Received data for unknown user connection. Handling as unknown user.\n");
            handleUnkownUserStream(conn, data, len);
            return;
        }
        if (getCircularBufferFreeSpace(currentUsr->streamHead, currentUsr->streamTail, MAX_STREAM_BUFFER_SIZE) < len) {
            dbg(GENERAL_CHANNEL, "Stream buffer overflow for %s. Dropping data.\n", currentUsr->username);//this is really bad should close connection but for now just drop
            return;
        }

       

        //write data to user stream buffer
        previousTail = currentUsr->streamTail;
        for (i = 0; i < len; i++) {
            currentUsr->rcvStreamBuffer[currentUsr->streamTail] = data[i];
            currentUsr->streamTail = (currentUsr->streamTail + 1) % MAX_STREAM_BUFFER_SIZE;
        }
        //check for complete messages in the receive buffer
        endOfMsgIndex = checkForMsgEnd(currentUsr);
        if (endOfMsgIndex != -1) {
            handleMessage(currentUsr, endOfMsgIndex);
        }
        
    }
    event void TCP.dataReceived(ConTup_t conn, int len) {
        //add connection and length to global variables for processing task
        enqueueIncomingEvent(conn, len, incomingQueue, &queueHead, &queueTail);
        post processIncomingEvent();
    }

    event void TCP.closed(ConTup_t conn) {
        if (localRole == SERVER) {
            usrCred_t* usr = findUsrByConnection(conn, userList);
            if (usr) {
                dbg(GENERAL_CHANNEL, "Server: user %s disconnected\n", usr->username);
                usr->connected = FALSE;
                // Optional: clear buffers/reset state for reuse
            }
        } else {
            dbg(GENERAL_CHANNEL, "Client: disconnected from server\n");
            // Clear client's connection state in userList[0]
            if (userList[0].connected) {
                 userList[0].connected = FALSE;
            }
        }
    }

    event void TCP.connected(ConTup_t conn) {
        if (localRole == SERVER) {
            usrCred_t* slot = NULL;
            int i;
            
            //Find the first available user slot
            for (i = 0; i < MAX_USERS; i++) {
                if (!userList[i].connected) {
                    slot = &userList[i];
                    break;
                }
            }

            if (slot) {
                //Reserve the slot and save the connection information
                slot->connection = conn;
                slot->connected = TRUE;
                slot->streamHead = 0; 
                slot->streamTail = 0;
                
                dbg(GENERAL_CHANNEL, "Server: Connection (srcPort %d) from %d saved in slot %d.\n", 
                    conn.srcPort, conn.srcAddr, i);
            } else {
                //Server full, close connection
                dbg(GENERAL_CHANNEL, "Server full. Closing connection from %d.\n", conn.srcAddr);
                call TCP.closeConnection(conn.srcPort, conn.destAddr, conn.destPort);
            }
        } else {
            dbg(GENERAL_CHANNEL, "Client: connected to server\n");
            // For the client role, initialize the local connection entry
            if (userList[0].username[0] != 0) {
                userList[0].connection = conn;
                userList[0].connected = TRUE;
            }
        }
    }

    

}