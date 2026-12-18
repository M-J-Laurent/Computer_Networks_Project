interface SocketApplication{
    command void boot();

    // Client-side commands
    command error_t hello(uint8_t port, char* username);     // login and start client app
    command error_t BroadCast(char* message);               // broadcast a message
    command error_t Whisper(char* destUsr, char* message);  // whisper to a specific user
    command error_t ListUsers();                             // request list of users

    // Server-side commands
    command error_t startServerApp();                       // start the server-side app
}
