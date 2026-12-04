# CPE2300-Project

Open MustyV Playground and use a 128 × 96 framebuffer. If needed, set it under
**Resolution → Custom**. Choose **Load** and select `Project.asm` from this
folder. MustyV replaces the source editor and assembles the entire file.
Once the console says `assembled:`, click **Run**. Press **R** to submit one
request or **B** to submit 20 through the same router. For a repeatable burst,
click **Reset**, click **Run**, then press **B** once.

Press **1**, **2**, or **3** to take the corresponding server offline. Press
the same key again to bring it back online.

Up to six requests can travel at once. The router assigns them in round-robin
order and reserves a queue slot before starting each request. Each server has
four slots total for incoming and arrived requests. Hollow red dots mark
reservations. They fill in as requests arrive.

Requests wait when all six movement slots are in use. The router assigns new
requests only to online servers. If no online server has a free slot when
assignment is attempted, the `DROPPED` counter in the upper-left corner increases.

Each server processes its own queue, taking 120 display frames per request.
The lower stripe is green when idle, yellow when busy, and red when offline.
An offline server pauses its timer. Requests already in flight still arrive in
their reserved slots and wait. Processing resumes when the server comes online.
