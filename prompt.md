### Session Summary: Tracking Orphaned Mongo Connections

**The Goal:** Identify which local scripts were spawning MongoDB processes, especially when the standard OS process tree was unhelpful due to processes daemonizing or being orphaned (Parent PID 1).

**The Strategy:** We moved from OS-level process trees to database-level connection tracking. By querying MongoDB for open connections and grabbing the client ports, we could map those ports back to the OS level using `ss` (socket statistics) to find the exact PIDs and their CPU usage.

---

### Conversation Log

* **User Query 1:** *I have a bunch of mongo processes in linux, and I want to know which of my many scripts called it? how can I do that, I have full access to the system*
* **My Response:** Suggested standard Linux tools like `pstree`, `ps --forest`, checking `/proc/<PID>/environ`, and using `execsnoop` to trace process ancestry.


* **User Query 2:** *all of these processes have a parent id of 1, not helpful. Suggest alternatives through mongo itself, maybe mongosh?*
* **My Response:** Pivoted to using `mongosh` and the `$currentOp` aggregation to view active connections. Suggested grabbing the client port from MongoDB's output and matching it to a Linux PID using `sudo ss -atp | grep <PORT>`.


* **User Query 3:** *Create a bash script that will call mongosh and filter only the active: true connected clients, then get the client port and for every client call `sudo ss -atp | grep {PORT}` get the PID of the line that includes MainThread and for every result of that call do ps -fp {PID}. Make sure to include the CPU usage of that process. The result should be a list of processes with their CPU usage.*
* **My Response:** Wrote the initial iteration of the bash script that linked `mongosh` port extraction with `ss` and `ps`, formatting the `ps` command to explicitly include `%CPU`. *(Script omitted per request)*.


* **User Query 4:** *modify the script to sum all the values of the CPU and output the total at the end*
* **My Response:** Updated the script to use `awk` for floating-point math to sum the CPU usage of all matched processes and print a grand total. *(Script omitted per request)*.


* **User Query 5:** *what does active mean in the output of the mongosh query?*
* **My Response:** Explained that `active: true` means the connection is currently executing a query or command on the database CPU at that exact microsecond. `active: false` means the connection is open but idle (sleeping), waiting for the script's next command.


* **User Query 6:** *modify the script to also include active: false I want to see all processes connected to mongo not just those active in that exact microsecond*
* **My Response:** Updated the MongoDB aggregation pipeline in the script to include `idleConnections: true` and removed the `active: true` filter. *(Script omitted per request)*.


* **User Query 7:** *output the result of all the processes as sorted by CPU(in decreasing order) ASCII table*
* **My Response:** Refactored the script to dump process stats into a temporary file, sort them using `sort -k3,3nr`, and output them as a cleanly formatted ASCII table using `printf`. *(Script omitted per request)*.


* **User Query 8:** *make the table wider, at least 30 characters wider so it can fit all the TRUNC_CMD and also add the connection string to the mongosh command, get it from the environ $MONGO_CONNECTION_STRING*
* **My Response:** Expanded the `COMMAND` column to 79 characters, adjusted the table borders, and implemented safe bash arrays to conditionally pass the `$MONGO_CONNECTION_STRING` to `mongosh`.



---

### Final Bash Script (`mongo_trace.sh`)
