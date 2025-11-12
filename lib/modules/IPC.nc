configuration IPC{
   provides interface IP;
}

implementation{
    components IPP;
    IP = IPP;

    components LinkStateRoutingC;
    IPP.LinkStateRouting -> LinkStateRoutingC;

    components FloodingC;
    IPP.Flooding -> FloodingC;

    components PhysicalInterfaceC;
    IPP.PhysicalInterface -> PhysicalInterfaceC;
}
    