#include "../../includes/packet.h"
#include "../../includes/protocol.h"
#include "../../includes/LS_helpers.h"

module LinkStateRoutingP{
    provides interface LinkStateRouting;

    uses interface NeighborDiscovery;

    uses interface Flooding;
}


implementation{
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
                addEdge(&LSGraph, NodeVertex, currentVertex->ID, edgeWeight);
            }
        }
        routingDijkstra(&LSGraph, routingTable, &routingTableLen, TOS_NODE_ID);
        isValidRoutingTable=TRUE;
        call LinkStateRouting.advertise();
    }

    command void LinkStateRouting.advertise(){
        uint8_t LSPack[PACKET_MAX_PAYLOAD_SIZE];
        LS_Header* LSPayload;
        int numOfPackets;
        int MAX_PACK_TUPLES;

        uint32_t* neighborIDS;
        int numOfNeighbors;
        int activeNeighbors;
        int neighborsTried;
        int i,j;
        
        
        //(MAX PAYLOAD SIZE - LINK STATE HEADER SIZE - FLOOD HEADER SIZE - LINK LAYER HEADER SIZE) / (SIZE OF NEIGHBOR TUPPLE)
        MAX_PACK_TUPLES=(PACKET_MAX_PAYLOAD_SIZE-sizeof(LS_Header)-2-1)/(sizeof(neighborTuple));
        
        neighborIDS= call NeighborDiscovery.getNeighborTableKeys();
        numOfNeighbors= call NeighborDiscovery.getNeighborTableSize();

        activeNeighbors=0;
        for(i=0; i<numOfNeighbors; i++){
            if (!(call NeighborDiscovery.isNeighborActive(neighborIDS[i])))continue;
            activeNeighbors++;
        }

        numOfPackets=(activeNeighbors+MAX_PACK_TUPLES-1)/MAX_PACK_TUPLES; //integer ceiling on num of neighbors/tupples per packet
        if (activeNeighbors==0) numOfPackets=1; //does not work on 0 to 1 so we need to manually set it to 1

        // dbg(ROUTING_CHANNEL, "advertising node: %d's table\n", TOS_NODE_ID);
        neighborsTried=0;
        for (i=0; i<numOfPackets; i++){
            memset(&LSPack, 0, PACKET_MAX_PAYLOAD_SIZE);
            LSPayload=(LS_Header*)LSPack;
            LSPayload->state=routingState;
            if (i>0 && routingState==RESTABLIZED_ROUTING_TABLE) LSPayload->state=STABLE_ROUTING_TABLE;
            
            j=0;
            while (j<MAX_PACK_TUPLES && neighborsTried<numOfNeighbors){
                if ((call NeighborDiscovery.isNeighborActive(neighborIDS[neighborsTried]))){
                    LSPayload->neighborData[j].neighborID=(uint8_t)neighborIDS[neighborsTried];
                    LSPayload->neighborData[j].linkStrength=(uint8_t)(call NeighborDiscovery.getNeighborField(neighborIDS[neighborsTried], NT_STRENGTH));
                    j++;
                }
                neighborsTried++;
            }
            LSPayload->numOfNeighborTuples=(uint8_t)j;
            call Flooding.send(LSPack, AM_BROADCAST_ADDR,  PROTOCOL_LINKSTATE);
            sequenceNum++;
            
            if (neighborsTried>=numOfNeighbors) break;
        }
        
    }

    command void LinkStateRouting.receive(uint8_t* receivedLSPack, uint16_t from){
        int i;
        uint8_t LSpack[PACKET_MAX_PAYLOAD_SIZE];
        LS_Header* LSPayload;
        Vertex* currentNodeVertex;
        Vertex* toVertex;
        int numOfActiveNeighbors;
        int costOfHop;

        memcpy(LSpack, receivedLSPack, PACKET_MAX_PAYLOAD_SIZE);
        LSPayload=(LS_Header*)LSpack;

        if (LSPayload->state==UNSTABLE_ROUTING_TABLE){
            dbg(ROUTING_CHANNEL, "recieved jam from %d\n", from);
            isValidRoutingTable=FALSE;
            routingState=UNSTABLE_ROUTING_TABLE;
            return;
        }
        if (LSPayload->state==RESTABLIZED_ROUTING_TABLE){
            // dbg(ROUTING_CHANNEL, "restabilize from %d\n", from);
            routingState=STABLE_ROUTING_TABLE;
            isValidRoutingTable=TRUE;
        }
        dbg(ROUTING_CHANNEL, "getting Neighbor Table from %d\n", from);
        if (LSPayload->numOfNeighborTuples==0){
            dbg(ROUTING_CHANNEL, "No neighbors in LS packet from %d\n", from);
            return;
        }
        currentNodeVertex= containsNode(&LSGraph, from);
        if (currentNodeVertex==NULL) {
            addVertex(&LSGraph, from);
            currentNodeVertex=&(LSGraph.Vertices[LSGraph.numOfVertices-1]);
        }
        if (LSPayload->state==RESTABLIZED_ROUTING_TABLE) currentNodeVertex->numOfEdges=0;
        numOfActiveNeighbors=LSPayload->numOfNeighborTuples;
        for(i=0; i<numOfActiveNeighbors; i++){
            toVertex=containsNode(&LSGraph, LSPayload->neighborData[i].neighborID);
            if (toVertex==NULL) {
                addVertex(&LSGraph, LSPayload->neighborData[i].neighborID);
                toVertex=&(LSGraph.Vertices[LSGraph.numOfVertices-1]);
            } 
            //is 0 to 100 we want to minimize uncertainty so we take complement and +100 is cost of going across 1 node;
            costOfHop= (100-LSPayload->neighborData[i].linkStrength)+100;
            addEdge(&LSGraph, currentNodeVertex, toVertex->ID,costOfHop);
        }
        routingDijkstra(&LSGraph, routingTable, &routingTableLen, TOS_NODE_ID);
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
        dbg(GENERAL_CHANNEL, "| Routing Table: %d       |\n", TOS_NODE_ID);
        dbg(GENERAL_CHANNEL, "| Dest | Next Hop | Cost |\n", TOS_NODE_ID);
        for (i=0; i< routingTableLen; i++){
            dbg(GENERAL_CHANNEL, "|  %d   |     %d    |  %d   |\n", routingTable[i].dest, routingTable[i].nextHop,routingTable[i].cost);
        }
        dbg(GENERAL_CHANNEL,"\n");
        graphPrint(&LSGraph);
    }
    command bool LinkStateRouting.isRoutingTableValid(){
        return isValidRoutingTable;
    }



    event void NeighborDiscovery.destabilized() {
        uint8_t jamPayload[PACKET_MAX_PAYLOAD_SIZE];
        
        isValidRoutingTable=FALSE;
        memset(routingTable, 0, sizeof(routingTable));
        routingTableLen=0;
        
        memset(jamPayload, 0, PACKET_MAX_PAYLOAD_SIZE);
        ((LS_Header*)jamPayload)->state=UNSTABLE_ROUTING_TABLE;

        dbg(ROUTING_CHANNEL, "%d is sending a jam\n", TOS_NODE_ID);
        call Flooding.send(jamPayload, AM_BROADCAST_ADDR, PROTOCOL_LINKSTATE);
    }

    event void NeighborDiscovery.restabilized(bool isRemoveNeighbor, int neighborChanged) {
        isValidRoutingTable=TRUE;
        if (isRemoveNeighbor){
            removeVertex(&LSGraph,neighborChanged);
            routingDijkstra(&LSGraph, routingTable, &routingTableLen, TOS_NODE_ID);
        }
        else{
            if (containsNode(&LSGraph, neighborChanged)==NULL){
                addVertex(&LSGraph, neighborChanged);
                routingDijkstra(&LSGraph, routingTable, &routingTableLen, TOS_NODE_ID);
            }
        }
        routingState=RESTABLIZED_ROUTING_TABLE;
        dbg(ROUTING_CHANNEL, "%d is sending a restabilization\n", TOS_NODE_ID);
        call LinkStateRouting.advertise();
        routingState=STABLE_ROUTING_TABLE;
    }
}