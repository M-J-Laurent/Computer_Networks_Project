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
    s.addChannel(s.NEIGHBOR_CHANNEL);
    # s.addChannel(s.FLOODING_CHANNEL);
    s.addChannel(s.ROUTING_CHANNEL);

    # After sending a ping, simulate a little to prevent collision.
    s.runTime(200);

    s.neighborDMP(3);
    s.runTime(2);

    s.routeDMP(3);
    s.runTime(2);

    s.ping(3, 19, "Test1");
    s.runTime(20);

    s.moteOff(5);
    s.runTime(20);

    s.neighborDMP(4);
    s.runTime(2);

    s.routeDMP(4);
    s.runTime(10);

    s.ping(4,7,"Test2");
    s.runTime(20);

    s.runTime(200);
    s.neighborDMP(4);
    s.runTime(2);

    s.routeDMP(4);
    s.runTime(10);

    # s.neighborDMP(3);
    # s.runTime(2);

    # s.routeDMP(3);
    # s.runTime(10);

    # s.neighborDMP(2);
    # s.runTime(2);

    # s.routeDMP(2);
    # s.runTime(10);

    # s.neighborDMP(1);
    # s.runTime(2);

    # s.routeDMP(1);
    # s.runTime(10);


    s.neighborDMP(6);
    s.runTime(2);

    s.routeDMP(6);
    s.runTime(10);

    s.ping(4,7,"Test3");
    s.runTime(20);

if __name__ == '__main__':
    main()
