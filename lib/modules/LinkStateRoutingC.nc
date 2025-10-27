configuration LinkStateRoutingC{
   provides interface LinkStateRouting;
}

implementation{
    components LinkStateRoutingP;
    LinkStateRouting = LinkStateRoutingP;

    components NeighborDiscoveryC;
    LinkStateRoutingP.NeighborDiscovery -> NeighborDiscoveryC;

    components FloodingC;
    LinkStateRoutingP.Flooding -> FloodingC;

    components new SimpleSendC(AM_PACK) as SimpleSend;
    LinkStateRoutingP.SimpleSend -> SimpleSend;

    components LinkLayerC;
    LinkStateRoutingP.LinkLayer -> LinkLayerC;
}
    