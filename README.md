# CPE2300-Project

Open MustyV Playground and use a 128 × 96 framebuffer. If needed, set it under
**Resolution → Custom**. Choose **Load** and select `Project.asm` from this
folder. MustyV replaces the source editor and assembles the entire file.
Once the console says `assembled:`, click **Run** and press and release **R**
to send a request.

Requests move to the servers in round-robin order, skipping full queues.
Each red dot under a server represents one of its four queue slots in use.
Each server processes its own queue, taking 120 display frames per request.
The lower stripe is yellow while the server is busy and green when it is idle.
