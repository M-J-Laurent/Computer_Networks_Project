interface Flooding{
   command void send(uint8_t* payloadToFLD, uint16_t dest, uint16_t protocol);
   command void receive(pack receivedPack);
   
   command void flood(pack packToProcess);
   command pack removePackFromQueue();
}
