interface Flooding{
   command void send(uint16_t dest, uint8_t* dataToSend);
   command void receive(pack* receivedPack);
}
