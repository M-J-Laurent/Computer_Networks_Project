#include "../../includes/packet.h"
#include "../../includes/LinkLayerProtocols.h"
#include "../../includes/protocol.h"
#include "../../includes/LS_helpers.h"

module LinkStateRoutingP{
    provides interface LinkStateRouting;

    uses interface NeighborDiscovery;

    uses interface Flooding;
    uses interface SimpleSend;

    uses interface LinkLayer;
}


implementation{
    const int MAX_PACK_TUPLES=(PACKET_MAX_PAYLOAD_SIZE-2-2-4)/2;
    enum LSRoutingStates{
        UNSTABLE_ROUTING_TABLE,
        STABLE_ROUTING_TABLE,
        RESTABLIZED_ROUTING_TABLE
    };
    typedef struct neighborTuple{
        uint8_t neighborID;
        uint8_t linkStrength;
    } neighborTuple;
    typedef struct LS_Header{
        uint8_t state;
        uint8_t numOfNeighborTuples;
        neighborTuple neighborData[0];
    } LS_Header;


    Graph LSGraph ={ .numOfVertices = 0 };
    Route routingTable[256];
    int routingTableLen=0;
    int routingState=UNSTABLE_ROUTING_TABLE;

    bool isValidRoutingTable=FALSE;
    int sequenceNum=0;

    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length);
    void setPackHeaders(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq);

    event void NeighborDiscovery.initialStabilization(){
        routingState=STABLE_ROUTING_TABLE;
        call LinkStateRouting.stabilizeRoutingTable();
    }

    command void LinkStateRouting.stabilizeRoutingTable(){
        int i;
        uint32_t* neighborIDS;
        int numOfNeighbors;
        int neighborStatus;
        int edgeWeight;
        Vertex* NodeVertex;
        Vertex* currentVertex;

        NodeVertex= containsNode(&LSGraph, TOS_NODE_ID);
        if (NodeVertex==NULL) {
            addVertex(&LSGraph,TOS_NODE_ID);
            NodeVertex=&(LSGraph.Vertices[LSGraph.numOfVertices-1]);
        }

        neighborIDS = call NeighborDiscovery.getNeighborTableKeys();
        numOfNeighbors= call NeighborDiscovery.getNeighborTableSize();

        for (i=0;i<numOfNeighbors;i++){ 
            neighborStatus = call NeighborDiscovery.isNeighborActive(neighborIDS[i]);
            if (neighborStatus){
                currentVertex= containsNode(&LSGraph, neighborIDS[i]);
                if (currentVertex==NULL) {
                    addVertex(&LSGraph,neighborIDS[i]);
                    currentVertex=&(LSGraph.Vertices[LSGraph.numOfVertices-1]);
                }
                edgeWeight=100-(call NeighborDiscovery.getNeighborField(neighborIDS[i], NT_STRENGTH))+100;
                addEdge(NodeVertex, currentVertex, edgeWeight);
            }
        }
        routingDijkstra(&LSGraph, routingTable, &routingTableLen, TOS_NODE_ID);
        isValidRoutingTable=TRUE;
        call LinkStateRouting.advertise();
    }

    command void LinkStateRouting.advertise(){
        pack LSPack;
        LS_Header* LSPayload;

        uint32_t* neighborIDS;
        int numOfNeighbors;
        int activeNeighbors;

        int i;

        LSPayload=(LS_Header*)LSPack.payload;
        neighborIDS= call NeighborDiscovery.getNeighborTableKeys();
        numOfNeighbors= call NeighborDiscovery.getNeighborTableSize();

        LSPayload->state=routingState;
        
        activeNeighbors=0;
        for(i=0; i<numOfNeighbors; i++){
            if (!(call NeighborDiscovery.isNeighborActive(neighborIDS[i])))continue;
            LSPayload->neighborData[activeNeighbors].neighborID=(uint8_t)neighborIDS[i];
            LSPayload->neighborData[activeNeighbors].linkStrength=(uint8_t)(call NeighborDiscovery.getNeighborField(neighborIDS[i], NT_STRENGTH));
            activeNeighbors++;
        }
        LSPayload->numOfNeighborTuples=activeNeighbors;

        setPackHeaders(&LSPack, TOS_NODE_ID, AM_BROADCAST_ADDR, 100, PROTOCOL_LINKSTATE, sequenceNum);
        call LinkLayer.send(LL_PROTOCOL_LS, &LSPack, AM_BROADCAST_ADDR);
        sequenceNum++;
        
    }

    command void LinkStateRouting.receive(pack receivedLSPack){
        int i;
        LS_Header* LSPayload;
        Vertex* currentNodeVertex;
        Vertex* toVertex;
        int numOfActiveNeighbors;
        int costOfHop;

        LSPayload=(LS_Header*)receivedLSPack.payload;

        if (LSPayload->state==UNSTABLE_ROUTING_TABLE){
            // dbg(ROUTING_CHANNEL, "recieved jam from %d\n", receivedLSPack.src);
            isValidRoutingTable=FALSE;
            routingState=UNSTABLE_ROUTING_TABLE;
            clearGraph(&LSGraph);
            routingTableLen=0;
            return;
        }
        if (LSPayload->state==RESTABLIZED_ROUTING_TABLE){
            // dbg(ROUTING_CHANNEL, "restabilize from %d\n", receivedLSPack.src);
            routingState=STABLE_ROUTING_TABLE;
            call LinkStateRouting.stabilizeRoutingTable();
        }
        
        currentNodeVertex= containsNode(&LSGraph, receivedLSPack.src);
        if (currentNodeVertex==NULL) {
            addVertex(&LSGraph, receivedLSPack.src);
            currentNodeVertex=&(LSGraph.Vertices[LSGraph.numOfVertices-1]);
        }
        numOfActiveNeighbors=LSPayload->numOfNeighborTuples;
        for(i=0; i<numOfActiveNeighbors; i++){
            toVertex=containsNode(&LSGraph, LSPayload->neighborData[i].neighborID);
            if (toVertex==NULL) {
                addVertex(&LSGraph, LSPayload->neighborData[i].neighborID);
                toVertex=&(LSGraph.Vertices[LSGraph.numOfVertices-1]);
            } 
            //is 0 to 100 we want to minimize uncertainty so we take complement and +100 is cost of going across 1 node;
            costOfHop= (100-LSPayload->neighborData[i].linkStrength)+100;
            addEdge(currentNodeVertex, toVertex,costOfHop);
        }
        // dbg(ROUTING_CHANNEL, "getting Neighbor Table from %d\n", receivedLSPack.src);
        // call LinkStateRouting.printRoutingTable();
        // if (receivedLSPack.payload[0]==RESTABLIZED_ROUTING_TABLE) dbg(ROUTING_CHANNEL, "restabiling table from %d\n", receivedLSPack.src);
        // if (receivedLSPack.src==19 && TOS_NODE_ID==6) graphPrint(&LSGraph);
        routingDijkstra(&LSGraph, routingTable, &routingTableLen, TOS_NODE_ID);
        // call LinkStateRouting.printRoutingTable();
    }

    

    command int LinkStateRouting.getNextHopFor(int destination){
        int i;
        for (i=0;i<routingTableLen;i++){
            if(routingTable[i].dest==destination) return routingTable[i].nextHop;
        }
        return -1;
    }
    command void LinkStateRouting.printRoutingTable(){
        int i;
        dbg(ROUTING_CHANNEL, "| Routing Table: %d       |\n", TOS_NODE_ID);
        dbg(ROUTING_CHANNEL, "| Dest | Next Hop | Cost |\n", TOS_NODE_ID);
        for (i=0; i< routingTableLen; i++){
            dbg(ROUTING_CHANNEL, "|  %d   |     %d    |  %d   |\n", routingTable[i].dest, routingTable[i].nextHop,routingTable[i].cost);
        }
         dbg(ROUTING_CHANNEL,"\n");
    }
    command bool LinkStateRouting.isRoutingTableValid(){
        return isValidRoutingTable;
    }



    event void NeighborDiscovery.destabilized() {
        pack jamPacket;
        uint8_t jamPayload[1];

        isValidRoutingTable=FALSE;
        
        clearGraph(&LSGraph);
        routingTableLen=0;
        jamPayload[0]=UNSTABLE_ROUTING_TABLE;
        makePack(&jamPacket, TOS_NODE_ID, AM_BROADCAST_ADDR, 20, PROTOCOL_LINKSTATE, 0, jamPayload,1);
        call LinkLayer.send(LL_PROTOCOL_LS, &jamPacket, AM_BROADCAST_ADDR);
    }

    event void NeighborDiscovery.restabilized() {
        isValidRoutingTable=TRUE;
        routingState=RESTABLIZED_ROUTING_TABLE;
        call LinkStateRouting.stabilizeRoutingTable();
        routingState=STABLE_ROUTING_TABLE;
    }




    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
      memcpy(Package->payload, payload, length);
   }
   void setPackHeaders(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
   }
}