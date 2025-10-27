interface LinkStateRouting{
   command void advertise();
   command void getRoutingTable();
   command void receive(pack receivedLSPack);
}
