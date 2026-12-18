configuration SocketApplicationC{
   provides interface SocketApplication;
}

implementation{
    components SocketApplicationP;
    SocketApplication = SocketApplicationP;

    components TCPC;
    SocketApplicationP.TCP -> TCPC;
    
}    