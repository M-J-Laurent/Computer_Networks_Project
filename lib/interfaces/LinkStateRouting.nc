interface LinkStateRouting{
   command void stabilizeRoutingTable();
   command void advertise();
   command void receive(uint8_t* receivedLSPack, uint16_t from);

   command int getNextHopFor(int destination);
   command void printRoutingTable();
   command bool isRoutingTableValid();
   
}
