interface LinkLayer{
   command void send(uint8_t LLprotocol, pack *sendPack,  uint16_t dest);
   command void receive(pack* receivedLLPack);
}