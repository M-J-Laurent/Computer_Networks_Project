interface Flooding{
    
   command void send(uint16_t dest, uint8_t* dataToSend);
   command void recieve(pack* recievedPack);
}
