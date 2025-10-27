#include "../../includes/packet.h"
#include "../../includes/LinkLayerProtocols.h"
#include "../../includes/protocol.h"

module LinkStateRoutingP{
    provides interface LinkStateRouting;

    uses interface NeighborDiscovery;

    uses interface Flooding;
    uses interface SimpleSend;

    uses interface LinkLayer;
}


implementation{
    Edge{
        int toID;
        int fromID;
        int cost;
    }
    Vertex{
        int ID;
        Edge Edges[100];
        int numofEdges=0;
        
        void addEdge(int toID, int cost){
            if (numofEdges==100){
                dbg(GENERAL_CHANNEL, "to many edges in route graph %d vertex: %d",TOS_NODE_ID, ID);
                return;
            }
            Edges[numofEdges].toID=toID;
            Edges[numofEdges].fromID=ID;
            Edges[numofEdges].cost=cost;
            numofEdges++;
        }
    }
    struct Graph{
        Vertex Vertices[100];
        int numOfVertices=0;
        void addVertex(int ID){
            if (numOfVertices==100){
                dbg(GENERAL_CHANNEL, "to many vertices in route graph %d",TOS_NODE_ID);
                return;
            }
            Vertices[numOfVertices].ID=ID;
            numOfVertices++;
        }
    }typedef Graph

    Graph LSGraph;
    int sequenceNum=0;

    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length);



    command void LinkStateRouting.advertise(){
        pack shareNeighborsPack;
        uint8_t neighborPayload[PACKET_MAX_PAYLOAD_SIZE];

        uint32_t* neighborIDS;
        int numOfNeighbors;

        int i;

        neighborIDS= call NeighborDiscovery.getNeighborTableKeys();
        numOfNeighbors= call NeighborDiscovery.getNeighborTableSize();

        neighborPayload[0]=numOfNeighbors;
        for(i=0; i<numOfNeighbors; i++){
            if (!(call NeighborDiscovery.isNeighborActive(neighborIDS[i])))continue;
            neighborPayload[i+1]=neighborIDS[i];
        }
        makePack(&shareNeighborsPack, TOS_NODE_ID, AM_BROADCAST_ADDR, 20, PROTOCOL_PING, sequenceNum, neighborPayload, PACKET_MAX_PAYLOAD_SIZE);
        sequenceNum++;
        call LinkLayer.send(LL_PROTOCOL_LS, &shareNeighborsPack, AM_BROADCAST_ADDR);
    }

    event void NeighborDiscovery.initialStabilization(){
        int i, j;
        uint32_t* neighborIDS;
        int numOfNeighbors;
        int neighborStatus;

        LSGraph.addVertex(TOS_NODE_ID);//the first vertex will be the node we are operating the Link State algorithm on
        neighborIDS= call NeighborDiscovery.getNeighborTableKeys();
        numOfNeighbors= call NeighborDiscovery.getNeighborTableSize();

        for (i=0;i<numOfNeighbors;i++){ 
            neighborStatus = call NeighborDiscovery.isNeighborActive(neighborIDS[i]);
            if (neighbors)

        call LinkStateRouting.advertise();


        
        }

    }

    
    command void LinkStateRouting.getRoutingTable(){
        
    }

    command void LinkStateRouting.receive(pack receivedLSPack){
        
    }

    event void NeighborDiscovery.destabilized() {}

    event void NeighborDiscovery.restabilized() {}


    void makePack(pack *Package, uint16_t src, uint16_t dest, uint16_t TTL, uint16_t protocol, uint16_t seq, uint8_t* payload, uint8_t length){
      Package->src = src;
      Package->dest = dest;
      Package->TTL = TTL;
      Package->seq = seq;
      Package->protocol = protocol;
      memcpy(Package->payload, payload, length);
   }
}