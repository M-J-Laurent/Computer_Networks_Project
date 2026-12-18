from TestSim import TestSim

def main():
    # Get simulation ready to run.
    s = TestSim();

    # Before we do anything, lets simulate the network off.
    s.runTime(1);

    # Load the the layout of the network.
    s.loadTopo("long_line.topo");

    # Add a noise model to all of the motes.
    # s.loadNoise("no_noise.txt");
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

    s.runTime(400)
    s.routeDMP(1)
    s.runTime(5)
    s.routeDMP(10)
    s.runTime(5)

    # Start serverW using the app command
    s.startServerApp()
    s.runTime(10)

    # Client 10 logs in
    s.login(10, 31, "client10")
    s.runTime(40)

    # Client 15 logs in
    # s.login(15, 32, "client15")
    # s.runTime(20)

    # Client 10 sends broadcast
    s.broadcastMsg(10, "Hello everyone")
    s.runTime(20)

    # Client 15 whispers to client 10
    # s.whisper(15, "client10", "Secret message")
    # s.runTime(20)

    # Client 10 requests user list
    s.listUsers(10)
    s.runTime(20)


if __name__ == '__main__':
    main()
