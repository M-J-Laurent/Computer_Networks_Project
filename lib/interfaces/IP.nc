interface IP{
   command void send(int dest, pack dataPack);
   command void receive(pack receivedIPPack);
}
