configuration PhysicalInterfaceC{
   provides interface PhysicalInterface;
}

implementation{
    components PhysicalInterfaceP;
    PhysicalInterface = PhysicalInterfaceP;

    components NeighborDiscoveryC;
    PhysicalInterfaceP.NeighborDiscovery -> NeighborDiscoveryC;

    components FloodingC;
    PhysicalInterfaceP.Flooding -> FloodingC;

    components new SimpleSendC(AM_PACK) as SimpleSend;
    PhysicalInterfaceP.SimpleSend -> SimpleSend;

    components IPC;
    PhysicalInterfaceP.IP -> IPC;
    
}    