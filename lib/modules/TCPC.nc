configuration TCPC{
   provides interface TCP;
}

implementation{
    components TCPP;
    TCP = TCPP;

    components new TimerMilliC() as TCPTimer;
    TCPP.TCPTimer -> TCPTimer;

    components IPC;
    TCPP.IP -> IPC;
}
    