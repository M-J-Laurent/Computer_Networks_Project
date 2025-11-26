configuration IPC{
   provides interface IP;
}

implementation{
    components IPP;
    IP = IPP;

    components LinkStateRoutingC;
    IPP.LinkStateRouting -> LinkStateRoutingC;

    components TCPC;
    IPP.TCP -> TCPC;

    components PhysicalInterfaceC;
    IPP.PhysicalInterface -> PhysicalInterfaceC;
}
    