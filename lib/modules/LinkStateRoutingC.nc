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
}
    