from TestSim import TestSim

def main():
    # Get simulation ready to run.
    s = TestSim();

    # Before we do anything, lets simulate the network off.
    s.runTime(1);

    # Load the the layout of the network.
    s.loadTopo("circle.topo");

    # Add a noise model to all of the motes.
    s.loadNoise("no_noise.txt");

    # Turn on all of the sensors.
    s.bootAll();

    # Add the main channels. These channels are declared in includes/channels.h
    s.addChannel(s.COMMAND_CHANNEL);
    s.addChannel(s.GENERAL_CHANNEL);
    # s.addChannel(s.NEIGHBOR_CHANNEL);
    # s.addChannel(s.FLOODING_CHANNEL);
    # s.addChannel(s.ROUTING_CHANNEL);
    s.addChannel(s.TRANSPORT_CHANNEL);

    # After sending a ping, simulate a little to prevent collision.
    s.runTime(400);

    s.routeDMP(2);
    s.runTime(5);

    s.neighborDMP(2);
    s.runTime(5);



    s.testServer(2, 10);
    s.runTime(5);

    s.testClient(15, 2, 1, 10, 5);
    s.runTime(100);

    s.clientClose(15,2,1,10);
    s.runTime(100);

    s.clientClose(2,15,10,1);
    s.runTime(200);

if __name__ == '__main__':
    main()
