#!/bin/bash

# Ensure the script is run with sudo privileges
if [ "$EUID" -ne 0 ]; then
  echo "Please run as root or with sudo to allow 'ss' to read process information."
  exit 1
fi

echo "Querying MongoDB for ALL client connections (active and idle)..."

# Safely build the mongosh command arguments to include the connection string if it exists
MONGO_ARGS=()
if [ -n "$MONGO_CONNECTION_STRING" ]; then
    MONGO_ARGS+=("$MONGO_CONNECTION_STRING")
fi

# Append the rest of the arguments
MONGO_ARGS+=(--quiet --eval '
  db.getSiblingDB("admin").aggregate([
    { $currentOp: { allUsers: true, idleConnections: true } },
    { $match: { client: { $exists: true } } }
  ]).forEach(op => {
    const parts = op.client.split(":");
    print(parts[parts.length - 1]); 
  });
')

# Execute mongosh with the array of arguments
PORTS=$(mongosh "${MONGO_ARGS[@]}")

if [ -z "$PORTS" ]; then
  echo "No client connections found."
  exit 0
fi

echo "Tracing back to OS processes... (This may take a moment)"
echo ""

# Create a temporary file to hold the raw process data
TEMP_FILE=$(mktemp)

for PORT in $PORTS; do
    # Extract PIDs matching the port and "MainThread"
    PIDS=$(ss -atp | grep -w "$PORT" | grep "MainThread" | sed -n 's/.*pid=\([0-9]\+\).*/\1/p' | sort -u)
    
    if [ ! -z "$PIDS" ]; then
        for PID in $PIDS; do
            # Fetch process data without the header row
            PS_DATA=$(ps -p "$PID" -o pid,%cpu,user,start,args --no-headers)
            
            # Ensure the process didn't terminate between the ss check and the ps check
            if [ ! -z "$PS_DATA" ]; then
                # Strip leading whitespace from ps output and save to temp file with the Port
                PS_DATA=$(echo "$PS_DATA" | sed 's/^ *//')
                echo "$PORT $PS_DATA" >> "$TEMP_FILE"
            fi
        done
    fi
done

# If no OS processes were mapped, clean up and exit
if [ ! -s "$TEMP_FILE" ]; then
    echo "No matching OS processes found currently running."
    rm -f "$TEMP_FILE"
    exit 0
fi

# Calculate total CPU across all Mongo connections, including repeated PIDs
TOTAL_CPU=$(awk '{sum+=$3} END {printf "%.2f", sum}' "$TEMP_FILE")

make_border_segment() {
    printf '%*s' "$1" '' | tr ' ' '-'
}

CPU_COL_WIDTH=8
CONN_COL_WIDTH=6
CMD_COL_WIDTH=211
TABLE_INNER_WIDTH=$((CPU_COL_WIDTH + CONN_COL_WIDTH + CMD_COL_WIDTH + 6))
TABLE_BORDER="+$(make_border_segment $((CPU_COL_WIDTH + 2)))+$(make_border_segment $((CONN_COL_WIDTH + 2)))+$(make_border_segment $((CMD_COL_WIDTH + 2)))+"
FOOTER_BORDER="+$(make_border_segment $((TABLE_INNER_WIDTH + 2)))+"

# Print the aggregated ASCII table header
echo "$TABLE_BORDER"
printf "| %-8s | %-6s | %-211s |\n" "%CPU" "CONNS" "COMMAND"
echo "$TABLE_BORDER"

# Sum CPU by command across all Mongo connections, sort by total CPU descending, then format line-by-line
awk '
{
    cmd = $6
    for (i = 7; i <= NF; i++) {
        cmd = cmd " " $i
    }
    cpu[cmd] += $3
    conn_count[cmd]++
}
END {
    for (cmd in cpu) {
        printf "%.2f\t%d\t%s\n", cpu[cmd], conn_count[cmd], cmd
    }
}
' "$TEMP_FILE" | sort -k1,1nr | while IFS=$'\t' read -r CPU CONN_COUNT CMD; do
    TRUNC_CMD=${CMD:0:$CMD_COL_WIDTH}
    printf "| %-8s | %-6s | %-211s |\n" "$CPU" "$CONN_COUNT" "$TRUNC_CMD"
done

# Print the table footer and total CPU
echo "$TABLE_BORDER"
printf "| %-131s |\n" "TOTAL CPU USAGE: ${TOTAL_CPU}%"
echo "$FOOTER_BORDER"

# Clean up the temporary file
rm -f "$TEMP_FILE"
