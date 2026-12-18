/**
 * @author UCM ANDES Lab
 * $Author: abeltran2 $
 * $LastChangedDate: 2014-08-31 16:06:26 -0700 (Sun, 31 Aug 2014) $
 *
 */


#include "../../includes/CommandMsg.h"
#include "../../includes/command.h"
#include "../../includes/channels.h"

module CommandHandlerP{
   provides interface CommandHandler;
   uses interface Receive;
   uses interface Pool<message_t>;
   uses interface Queue<message_t*>;
   uses interface Packet;
}

implementation{
    task void processCommand(){
        if(! call Queue.empty()){
            CommandMsg *msg;
            uint8_t commandID;
            uint8_t* buff;
            message_t *raw_msg;
            void *payload;
            // For whisper command
            char dest[30];
            char text[100];

            // Pop message out of queue.
            raw_msg = call Queue.dequeue();
            payload = call Packet.getPayload(raw_msg, sizeof(CommandMsg));

            // Check to see if the packet is valid.
            if(!payload){
                call Pool.put(raw_msg);
                post processCommand();
                return;
            }
            // Change it to our type.
            msg = (CommandMsg*) payload;

            dbg(COMMAND_CHANNEL, "A Command has been Issued.\n");
            buff = (uint8_t*) msg->payload;
            commandID = msg->id;

            //Find out which command was called and call related command
            switch(commandID){
            // A ping will have the destination of the packet as the first
            // value and the string in the remainder of the payload
            case CMD_PING:
                dbg(COMMAND_CHANNEL, "Command Type: Ping\n");
                signal CommandHandler.ping(buff[0], &buff[1]);
                break;
            //project 1 commands
            case CMD_NEIGHBOR_DUMP:
                dbg(COMMAND_CHANNEL, "Command Type: Neighbor Dump\n");
                signal CommandHandler.printNeighbors();
                break;
            //project 2 commands
            case CMD_LINKSTATE_DUMP:
                dbg(COMMAND_CHANNEL, "Command Type: Link State Dump\n");
                signal CommandHandler.printLinkState();
                break;

            case CMD_ROUTETABLE_DUMP:
                dbg(COMMAND_CHANNEL, "Command Type: Route Table Dump\n");
                signal CommandHandler.printRouteTable();
                break;
            //project 3 commands
            case CMD_TEST_CLIENT:
                dbg(COMMAND_CHANNEL, "Command Type: Client Test with transfer: %d\n", buff[4]<<8 | buff[3]);
                signal CommandHandler.setTestClient(buff[0], buff[1], buff[2], buff[4]<<8 | buff[3]);
                break;
            case CMD_TEST_SERVER:
                dbg(COMMAND_CHANNEL, "Command Type: Server Test\n");
                signal CommandHandler.setTestServer(buff[0]);
                break;
            case CMD_CLIENT_CLOSE:
                dbg(COMMAND_CHANNEL, "Command Type: Client Close\n");
                signal CommandHandler.closeTestClient(buff[0], buff[1], buff[2]);
                break;
            //project 4 commands
            case CMD_LOGIN:
                dbg(COMMAND_CHANNEL, "Command Type: Login\n");
                signal CommandHandler.login(buff[0], (char*)&buff[1]);//port, username
                break;
            case CMD_MSG:
                dbg(COMMAND_CHANNEL, "Command Type: Message\n");
                signal CommandHandler.msg((char*)&buff[0]);//message
                break;
            case CMD_WHISPER:
                dbg(COMMAND_CHANNEL, "Command Type: Whisper\n");
                // Extract destination username and message from payload
                sscanf((char*)buff, "%s %[^\r\n]", dest, text);
                signal CommandHandler.whisper(dest, text);
                break;
            case CMD_LISTUSR:
                dbg(COMMAND_CHANNEL, "Command Type: List Users\n");
                signal CommandHandler.listUsers();
                break;
            case CMD_StartServerApp:
                dbg(COMMAND_CHANNEL, "Command Type: Start Server App\n");
                signal CommandHandler.startServerApp();
                break;
            default:
                dbg(COMMAND_CHANNEL, "CMD_ERROR: \"%d\" does not match any known commands.\n", msg->id);
                break;
            }
            call Pool.put(raw_msg);
        }

        if(! call Queue.empty()){
            post processCommand();
        }
    }
    event message_t* Receive.receive(message_t* raw_msg, void* payload, uint8_t len){
        if (! call Pool.empty()){
            call Queue.enqueue(raw_msg);
            post processCommand();
            return call Pool.get();
        }
        return raw_msg;
    }
}
