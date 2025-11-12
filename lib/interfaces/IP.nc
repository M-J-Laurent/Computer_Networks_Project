interface IP{
   command void send(uint8_t* dataPack, uint8_t dest, uint8_t protocol);
   command void receive(pack receivedIPPack);
   command void process(pack packToProcess);
}
