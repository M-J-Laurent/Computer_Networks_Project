configuration LinkLayerC{
   provides interface LinkLayer;
}

implementation{
    components LinkLayerP;
    LinkLayer = LinkLayerP;

    components NeighborDiscoveryC;
    LinkLayerP.NeighborDiscovery -> NeighborDiscoveryC;

    components LinkStateRoutingC;
    LinkLayerP.LinkStateRouting -> LinkStateRoutingC;


    components FloodingC;
    LinkLayerP.Flooding -> FloodingC;

    components new SimpleSendC(AM_PACK) as SimpleSend;
    LinkLayerP.SimpleSend -> SimpleSend;

    components IPC;
    LinkLayerP.IP -> IPC;
    
}    