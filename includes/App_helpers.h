#ifndef APP_HELPERS_H
#define APP_HELPERS_H

#include <string.h>
#include "../../includes/TCP_helpers.h"

//constants and types for the application layer
#define MAX_USERS 10
#define SERVER_ADDRESS 1
#define SERVER_PORT 41
#define NUM_COMMAND_TYPES 6
#define MAX_USR_NAME_LEN 20
#define MAX_MSG_LEN 100
#define MAX_OUTSTANDING_MSGS 5
#define MAX_STREAM_BUFFER_SIZE 500 // Dedicated buffer size for stream reassembly
#define MAX_INCOMING_EVENTS 10

const char endOfMsg[3]={'\r','\n','\0'};//end of message marker

const char stream[NUM_COMMAND_TYPES][MAX_USR_NAME_LEN] = {
    {'l','o','g','i','n','\0'},
    {'h','e','l','l','o','\0'},
    {'m','s','g','\0'},
    {'w','h','i','s','p','e','r','\0'},
    {'l','i','s','t','U','s','r','\0'},
    {'R','p','l','y','_','l','i','s','t','U','s','r','\0'}
};




enum msgType {
    LOGIN,
    HELLO,
    MSG,
    WHISPER,
    LISTUSR,
    LISTUSRRPLY
};

typedef struct {
    char content[MAX_MSG_LEN];
    bool occupied;
} Message_t;
typedef struct usrCred{
    char username[MAX_USR_NAME_LEN];
    ConTup_t connection;
    // Outgoing message queue
    Message_t outQueue[MAX_OUTSTANDING_MSGS];
    uint8_t head;
    uint8_t tail;
    
    // Incoming message stream buffer (for TCP stream reassembly)
    char rcvStreamBuffer[MAX_STREAM_BUFFER_SIZE];
    uint16_t streamHead; // Index of the next byte to be processed/scanned
    uint16_t streamTail; // Index where the next incoming byte will be written
    
    bool loggedIn;
    bool connected;
} usrCred_t;
// Initialize a user structure
void initCredential(usrCred_t* usr) {
    memset(usr, 0, sizeof(usrCred_t));//resets all buffers
    usr->loggedIn = FALSE;
    usr->connected = FALSE;
    //initialize Outstanding Message Buffer
    usr->head = 0;
    usr->tail = 0;
    // Initialize stream buffer pointers
    usr->streamHead = 0;
    usr->streamTail = 0;
}
void connectCredential(usrCred_t* usr, ConTup_t con, char* username) {
    usr->loggedIn = TRUE;
    usr->connected = TRUE;
    usr->connection=con;
    strncpy(usr->username, username, MAX_USR_NAME_LEN);
}

// tcp incoming event queue
typedef struct IncomingEvent {
    ConTup_t conn;
    int len;
} IncomingEvent_t;

bool enqueueIncomingEvent(ConTup_t conn, int len, IncomingEvent_t* incomingQueue, int* queueHead, int* queueTail) {
    int nextTail = (*queueTail + 1) % MAX_INCOMING_EVENTS;
    if (nextTail == *queueHead) return FALSE; // queue full
    incomingQueue[*queueTail].conn = conn;
    incomingQueue[*queueTail].len = len;
    *queueTail = nextTail;
    return TRUE;
}

bool dequeueIncomingEvent(IncomingEvent_t* ev, IncomingEvent_t* incomingQueue, int* queueHead, int* queueTail) {
    if (*queueHead == *queueTail) return FALSE; // empty
    *ev = incomingQueue[*queueHead];
    *queueHead = (*queueHead + 1) % MAX_INCOMING_EVENTS;
    return TRUE;
}


int getCircularBufferFreeSpace(int head, int tail, int bufferSize) {
    if (tail >= head) {
        return bufferSize - (tail - head) - 1;
    } else {
        return head - tail - 1;
    }
}
//queue operations for buffers
bool enqueueMessage(usrCred_t* usr, const char* msg) {
    int nextTail = (usr->tail + 1) % MAX_OUTSTANDING_MSGS;
    if (nextTail == usr->head) return FALSE; // Queue full

    strncpy(usr->outQueue[usr->tail].content, msg, MAX_MSG_LEN);
    usr->outQueue[usr->tail].occupied = TRUE;
    usr->tail = nextTail;
    return TRUE;
}

bool dequeueMessage(usrCred_t* usr, char* outMsg) {
    if (usr->head == usr->tail) return FALSE; // Queue empty
    if (!usr->outQueue[usr->head].occupied) return FALSE;

    strncpy(outMsg, usr->outQueue[usr->head].content, MAX_MSG_LEN);
    usr->outQueue[usr->head].occupied = FALSE;
    usr->head = (usr->head + 1) % MAX_OUTSTANDING_MSGS;
    return TRUE;
}

// Lookup users
usrCred_t* findUsrByConnection(ConTup_t conn, usrCred_t* list) {
    int i;
    for (i = 0; i < MAX_USERS; i++) {
        if (list[i].connected &&
            list[i].connection.srcAddr == conn.srcAddr &&
            list[i].connection.srcPort == conn.srcPort &&
            list[i].connection.destPort == conn.destPort &&
            list[i].connection.destAddr == conn.destAddr){
            return &list[i];
        }
    }
    return NULL;
}
usrCred_t* findUsrByName(char* name, usrCred_t* list) {
    int i;
    for (i = 0; i < MAX_USERS; i++) {
        if (list[i].connected &&
            strncmp(list[i].username, name, MAX_USR_NAME_LEN) == 0){
            return &list[i];
        }
    }
    return NULL;
}

int checkForMsgEnd(usrCred_t* usr) {
    int i = usr->streamHead;
    int next;
    while (i != usr->streamTail) {
        next = (i + 1) % MAX_STREAM_BUFFER_SIZE;
        if (usr->rcvStreamBuffer[i] == '\r' && next != usr->streamTail
            && usr->rcvStreamBuffer[next] == '\n') {
            return next; // index of '\n' in buffer
        }
        i = next;
    }
    return -1; // no complete message yet
}

bool extractMessage(usrCred_t* usr, int endOfMsgIndex, char* outMsg) {
    int BuffIndex;
    int msgLength;
    //calculate message length
    if (endOfMsgIndex >= usr->streamHead) {
        msgLength = (uint16_t)(endOfMsgIndex - usr->streamHead + 1);
    } else {
        msgLength = (uint16_t)(MAX_STREAM_BUFFER_SIZE - usr->streamHead + endOfMsgIndex + 1);
    }

    //make sure this message is not too long
    if (msgLength > MAX_MSG_LEN) {
        dbg(GENERAL_CHANNEL, "Message too long from user %s, dropping\n", usr->username);
        // Advance head pointer past the invalid message
        usr->streamHead = (usr->streamHead + msgLength) % MAX_STREAM_BUFFER_SIZE;
        return FALSE;
    }
    //copy to outMsg
    BuffIndex = usr->streamHead;
    while(BuffIndex != (endOfMsgIndex + 1) % MAX_STREAM_BUFFER_SIZE){//+1 to include the character at end of message
        *(outMsg++) = usr->rcvStreamBuffer[BuffIndex];//copy char to current current outMsg position and move pointer forward 
        BuffIndex = (BuffIndex + 1) % MAX_STREAM_BUFFER_SIZE;

    }
    *outMsg = '\0'; // Null-terminate the output message
    usr->streamHead = (usr->streamHead + msgLength) % MAX_STREAM_BUFFER_SIZE;//advance head pointer
    return TRUE;
}

bool getCommandType(int8_t* type, char* msg) {
    int i;
    *type = -1;
    for (i = 0; i < NUM_COMMAND_TYPES; i++) {
        if (strlen(msg) < strlen(stream[i])) {//just in case but should not happen
            continue;
        }
        if (strncmp(msg, stream[i], strlen(stream[i])) == 0) {
            *type = i;
            return TRUE;
        }
    }
    return FALSE;
}

void extractTokens(char* msg, char* a, char* b, char* c) {
    a[0] = b[0] = c[0] = '\0';
    sscanf(msg, "%s %s %99[^\r\n]", a, b, c);//should be safe with max lengths
}



#endif