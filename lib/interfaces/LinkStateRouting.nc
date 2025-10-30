interface LinkStateRouting{
   command void stabilizeRoutingTable();
   command void advertise();
   command void receive(pack receivedLSPack);

   command int getNextHopFor(int destination);
   command void printRoutingTable();
   command bool isRoutingTableValid();
   
}
