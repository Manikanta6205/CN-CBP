#!/bin/bash

# Analyze firewall logs and show ALLOWED vs BLOCKED traffic

echo "=== FIREWALL LOG ANALYSIS ==="
echo ""

LOG_FILE="/tmp/firewall_trace.log"

if [ ! -f "$LOG_FILE" ]; then
    echo "Error: Log file not found at $LOG_FILE"
    exit 1
fi

echo "📊 Traffic Summary:"
echo "-------------------"

# Count ICMP traffic (ALLOWED)
ICMP_COUNT=$(grep -c "ICMP echo request" "$LOG_FILE" 2>/dev/null || echo "0")
echo "✅ ICMP (ping) packets: $ICMP_COUNT - ALLOWED"

# Count SSH attempts (BLOCKED)
SSH_COUNT=$(grep -c "\.22: Flags \[S\]" "$LOG_FILE" 2>/dev/null || echo "0")
echo "❌ SSH (port 22) attempts: $SSH_COUNT - BLOCKED"

# Count port 8080 attempts (BLOCKED by default)
PORT_8080_COUNT=$(grep -c "\.8080: Flags \[S\]" "$LOG_FILE" 2>/dev/null || echo "0")
echo "❌ Port 8080 attempts: $PORT_8080_COUNT - BLOCKED (default policy)"

# Count HTTP attempts (ALLOWED)
HTTP_COUNT=$(grep -c "\.80: Flags" "$LOG_FILE" 2>/dev/null || echo "0")
if [ "$HTTP_COUNT" -gt 0 ]; then
    echo "✅ HTTP (port 80) packets: $HTTP_COUNT - ALLOWED"
fi

echo ""
echo "📝 Detailed Traffic Log:"
echo "------------------------"

# Show ICMP traffic
echo ""
echo "🟢 ALLOWED - ICMP Traffic (ping):"
grep "ICMP echo" "$LOG_FILE" | head -10 | while read line; do
    echo "  $line"
done

# Show SSH blocks
echo ""
echo "🔴 BLOCKED - SSH Port 22 Attempts:"
grep "\.22: Flags \[S\]" "$LOG_FILE" | head -5 | while read line; do
    echo "  $line"
done

# Show port 8080 blocks
echo ""
echo "🔴 BLOCKED - Port 8080 Attempts (default policy):"
grep "\.8080: Flags \[S\]" "$LOG_FILE" | head -5 | while read line; do
    echo "  $line"
done

echo ""
echo "========================"
echo "Full log file: $LOG_FILE"
echo "View in real-time: tail -f $LOG_FILE"
