
generic configuration NeighborDiscoveryC(int channel){
   provides interface NeighborDiscovery;
}

implementation{
    components New NeighborDiscoveryP();
    NeighborDiscovery = NeighborDiscoveryP.NeighborDiscovery;

   components new TimerMilliC() as neighborTimer;
   NiehgborDiscoveryP.neighborTimer -> neihgborTimer;

   components RandomC as Random;;
   NeighborDiscoveryP.Random -> Random;
}
