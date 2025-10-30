#ifndef LS_HELPERS_H
#define LS_HELPERS_H

typedef struct Edge{
    struct Vertex* to;
    struct Vertex* from;
    int cost;
} Edge;

typedef struct Vertex{
    int ID;
    Edge Edges[256];
    int numOfEdges;
} Vertex;
void addEdge(Vertex* from, Vertex* to, int cost);

typedef struct Graph{
    Vertex Vertices[256];
    int numOfVertices;
} Graph;
void initializeGraph(Graph* currentGraph);
void addVertex(Graph* currentGraph, int ID);
struct Vertex* containsNode(Graph* currentGraph, int nodeID);
void clearGraph(Graph* currentGraph);

typedef struct Route{
    int dest;
    int cost;
    int nextHop;
} Route;
Route dijFindAndRemoveMin(Route tentative[], int* tentativeLen);
int inDijList(int destID, Route dijList[], int dijListLen);
void routingDijkstra(Graph* LinkStateGraph, Route routingTable[], int* routingTableLen, int source);








void addEdge(Vertex* from, Vertex* to, int cost){
    int i;
    if (from->numOfEdges==256){
        dbg(GENERAL_CHANNEL, "to many edges in route graph %d vertex: %d",TOS_NODE_ID, from->ID);
        return;
    }
    for(i=0; i<from->numOfEdges;i++){
        if (to==from->Edges[i].to) return;

    }
    from->Edges[from->numOfEdges].to=to;
    from->Edges[from->numOfEdges].from=from;
    from->Edges[from->numOfEdges].cost=cost;
    from->numOfEdges++;
}
void initializeGraph(Graph* currentGraph){
    currentGraph->numOfVertices=0;
}
void addVertex(Graph* currentGraph, int ID){
    if (currentGraph->numOfVertices==256){
        dbg(GENERAL_CHANNEL, "to many vertices in route graph %d",TOS_NODE_ID);
        return;
    }
    currentGraph->Vertices[currentGraph->numOfVertices].ID=ID;
    currentGraph->Vertices[currentGraph->numOfVertices].numOfEdges=0;
    currentGraph->numOfVertices++;
}
Vertex* containsNode(Graph* currentGraph, int nodeID){
    int i;
    Vertex* vertexFound=NULL;
    for (i=0; i<currentGraph->numOfVertices; i++){
        if (currentGraph->Vertices[i].ID!=nodeID)continue;
        vertexFound=&currentGraph->Vertices[i];
        break;
    }
    return vertexFound;
}
void clearGraph(Graph* currentGraph){
    currentGraph->numOfVertices=0;
}

Route dijFindAndRemoveMin(Route tentative[], int* tentativeLen){
    int i, j;
    Route minRoute;
    int minIndex=0;
    for(i=1; i<*tentativeLen; i++){
        if (tentative[i].cost<tentative[minIndex].cost){
            minIndex=i;
        }
    }
    minRoute=tentative[minIndex];
    for (j=minIndex; j<*tentativeLen-1; j++){
        tentative[j]=tentative[j+1];
    }
    (*tentativeLen)--;
    return minRoute;
}

int inDijList(int destID, Route dijList[], int dijListLen){
    int i;
    for (i=0;i<dijListLen;i++){
        if (dijList[i].dest==destID) return i;
    }
    return -1;
}

void routingDijkstra(Graph* LinkStateGraph, Route routingTable[], int* routingTableLen, int source){
    Route confirmed[256], tentative[256];
    int confirmedLen, tentativeLen;

    int i;
    Vertex* currentVertex;
    Route currentEntry;
    int inTentativeIndex;
    int inComfirmedIndex;

    confirmedLen=0;
    tentativeLen=0;
    *routingTableLen=0;
    i=0;

    currentVertex=containsNode(LinkStateGraph, source);
    if (currentVertex==NULL) return;
    confirmed[confirmedLen].dest=currentVertex->ID;//from how we set up the graph should be TOS_NODE_ID(source)
    confirmed[confirmedLen].cost=0;
    confirmed[confirmedLen].nextHop=currentVertex->ID;;
    confirmedLen++;
    routingTable[*routingTableLen].dest=currentVertex->ID;
    routingTable[*routingTableLen].cost=0;
    routingTable[*routingTableLen].nextHop=currentVertex->ID;
    (*routingTableLen)++;

    for(i=0; i< currentVertex->numOfEdges; i++){
        tentative[tentativeLen].dest=currentVertex->Edges[i].to->ID;
        tentative[tentativeLen].cost=currentVertex->Edges[i].cost;
        tentative[tentativeLen].nextHop=currentVertex->Edges[i].to->ID;
        tentativeLen++;
    }
    

    while(tentativeLen>0){
        currentEntry=dijFindAndRemoveMin(tentative, &tentativeLen);
        currentVertex=containsNode(LinkStateGraph, currentEntry.dest);

        
        confirmed[confirmedLen].dest=currentEntry.dest;
        confirmed[confirmedLen].cost=currentEntry.cost;
        confirmed[confirmedLen].nextHop=currentEntry.nextHop;
        confirmedLen++;
        routingTable[*routingTableLen].dest=currentEntry.dest;
        routingTable[*routingTableLen].cost=currentEntry.cost;
        routingTable[*routingTableLen].nextHop=currentEntry.nextHop;
        (*routingTableLen)++;

        for(i=0; i< currentVertex->numOfEdges; i++){
            inTentativeIndex=inDijList(currentVertex->Edges[i].to->ID, tentative, tentativeLen);
            inComfirmedIndex=inDijList(currentVertex->Edges[i].to->ID, confirmed, confirmedLen);
            if (inTentativeIndex==-1 && inComfirmedIndex==-1){//if not in both confirmed and tentative add it to the list
                tentative[tentativeLen].dest=currentVertex->Edges[i].to->ID;
                tentative[tentativeLen].cost=currentVertex->Edges[i].cost+currentEntry.cost;
                tentative[tentativeLen].nextHop=currentEntry.nextHop;
                tentativeLen++;
            }
            else if(inTentativeIndex!=-1){//if in tentative
                if (tentative[inTentativeIndex].cost>currentVertex->Edges[i].cost+currentEntry.cost){
                    tentative[inTentativeIndex].cost=currentVertex->Edges[i].cost+currentEntry.cost;
                    tentative[inTentativeIndex].nextHop=currentEntry.nextHop;
                }
            }
        }
    }
}

void graphPrint(Graph* LSGraph){
    int i,j;
    dbg(ROUTING_CHANNEL, "Printing Graph\n");
    for (i=0; i<LSGraph->numOfVertices;i++){
        dbg(ROUTING_CHANNEL, "from: %d\n",LSGraph->Vertices[i].ID);
        for(j=0;j<LSGraph->Vertices[i].numOfEdges;j++){
            dbg(ROUTING_CHANNEL, "  to ->%d \n", LSGraph->Vertices[i].Edges[j].to->ID);
        }
    }
}



#endif