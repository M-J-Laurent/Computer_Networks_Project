interface PhysicalInterface{
   command void send(pack sendPIPack,  uint16_t dest, uint8_t sendPIProtocol);
   command void receive(pack receivedPIPack);
   command void ping(char* pingString, uint8_t dest);
}