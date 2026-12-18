interface CommandHandler{
   // Events
   event void ping(uint16_t destination, uint8_t *payload);
   event void printNeighbors();
   event void printRouteTable();
   event void printLinkState();
   event void printDistanceVector();
   event void setTestServer(uint16_t srcPort);
   event void setTestClient(uint16_t destAddr, uint16_t srcPort, uint16_t destPort, uint16_t transfer);
   event void closeTestClient(uint16_t destAddr, uint16_t srcPort, uint16_t destPort);
   event void setAppServer();
   event void setAppClient();

   event void startServerApp();
   event void login(uint8_t port, char* username);         // username + port from payload
   event void msg(char* message);                           // broadcast message
   event void whisper(char* destUsr, char* message);     // dest + message
   event void listUsers();                                     // request list of users
}
