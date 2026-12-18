#include "../../includes/TCP_helpers.h"

interface TCP{
   command void boot();
   command error_t establishSocketClientAndBuffer(uint8_t destAddr, uint8_t srcPort, uint8_t destPort, void* data, int length);
   command error_t establishSocketClient(uint8_t srcPort, uint8_t destAddr, uint8_t destPort);
   command error_t establishSocketServer(uint8_t srcPort);
   command error_t closeConnection(uint8_t srcPort, uint8_t destAddr, uint8_t destPort);
   

   command void receive(uint8_t* pkt);
   command error_t sendToBuffer(ConTup_t connection, void* data, int length);
   command error_t retreiveFromBuffer(ConTup_t connection, void* data, int length);


   command void printBufferAsINT(uint16_t port,uint16_t destAddr, uint16_t destPort, bool isRCVBuffer);


   event void connected(ConTup_t connection);
   event void dataReceived(ConTup_t connection, int length);
   event void closed(ConTup_t connection);

   
}
