interface Flooding{
   command void send(uint16_t dest, pack dataToSend);
   command void receive(pack* receivedPack);
   
   command void flood(pack packToProcess);
   command pack removePackFromQueue();
}
