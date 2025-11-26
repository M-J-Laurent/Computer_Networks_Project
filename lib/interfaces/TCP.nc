interface TCP{
   command error_t establishSocketClient(uint8_t srcPort, uint8_t destAddr, uint8_t destPort);
   command error_t establishSocketServer(uint8_t srcPort);
   command void receive(uint8_t* pkt);
   command error_t closeConnection(uint8_t port);
}
