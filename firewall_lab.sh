#!/bin/bash

#############################################################################
# Firewall Lab - Packet Filtering Simulation with Network Namespaces
# Author: Automated Setup Script
# Date: November 6, 2025
# Description: Complete automation of a 3-namespace firewall topology
#              with nftables rules and live packet tracing
#############################################################################

set -e  # Exit on error

# Color codes for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Log file for packet traces
TRACE_LOG="/tmp/firewall_trace.log"
TRACE_PID_FILE="/tmp/firewall_trace.pid"

#############################################################################
# Function: Print colored messages
#############################################################################
print_info() {
    echo -e "${BLUE}[INFO]${NC} $1"
}

print_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_section() {
    echo -e "\n${GREEN}═══════════════════════════════════════════════════════${NC}"
    echo -e "${GREEN}  $1${NC}"
    echo -e "${GREEN}═══════════════════════════════════════════════════════${NC}\n"
}

#############################################################################
# Function: Cleanup existing setup
#############################################################################
cleanup() {
    print_section "Cleaning Up Existing Setup"
    
    # Stop trace monitoring if running
    if [ -f "$TRACE_PID_FILE" ]; then
        while read -r TRACE_PID; do
            if [ -n "$TRACE_PID" ] && ps -p "$TRACE_PID" > /dev/null 2>&1; then
                print_info "Stopping monitor process (PID: $TRACE_PID)"
                kill "$TRACE_PID" 2>/dev/null || true
            fi
        done < "$TRACE_PID_FILE"
        rm -f "$TRACE_PID_FILE"
    fi
    
    # Remove trace log
    if [ -f "$TRACE_LOG" ]; then
        print_info "Removing old trace log"
        rm -f "$TRACE_LOG"
    fi
    
    # Delete network namespaces (this also removes veth pairs inside them)
    for ns in ns-client ns-firewall ns-server; do
        if ip netns list | grep -q "^${ns}"; then
            print_info "Deleting namespace: $ns"
            ip netns del "$ns" 2>/dev/null || true
        fi
    done
    
    # Remove any remaining veth interfaces in default namespace
    for veth in veth-c veth-fw-c veth-s veth-fw-s; do
        if ip link show "$veth" &>/dev/null; then
            print_info "Deleting veth interface: $veth"
            ip link del "$veth" 2>/dev/null || true
        fi
    done
    
    # Flush nftables in default namespace
    print_info "Flushing nftables ruleset in default namespace"
    nft flush ruleset 2>/dev/null || true
    
    print_success "Cleanup completed"
}

#############################################################################
# Function: Create network namespaces
#############################################################################
create_namespaces() {
    print_section "Creating Network Namespaces"
    
    for ns in ns-client ns-firewall ns-server; do
        print_info "Creating namespace: $ns"
        ip netns add "$ns"
    done
    
    print_success "All namespaces created"
}

#############################################################################
# Function: Create and configure veth pairs
#############################################################################
setup_network() {
    print_section "Setting Up Network Topology"
    
    # Create veth pair: client <-> firewall
    print_info "Creating veth pair: veth-c <-> veth-fw-c"
    ip link add veth-c type veth peer name veth-fw-c
    
    # Create veth pair: server <-> firewall
    print_info "Creating veth pair: veth-s <-> veth-fw-s"
    ip link add veth-s type veth peer name veth-fw-s
    
    # Move interfaces to namespaces
    print_info "Moving veth-c to ns-client"
    ip link set veth-c netns ns-client
    
    print_info "Moving veth-fw-c to ns-firewall"
    ip link set veth-fw-c netns ns-firewall
    
    print_info "Moving veth-s to ns-server"
    ip link set veth-s netns ns-server
    
    print_info "Moving veth-fw-s to ns-firewall"
    ip link set veth-fw-s netns ns-firewall
    
    print_success "Network topology created"
}

#############################################################################
# Function: Assign IP addresses
#############################################################################
assign_ips() {
    print_section "Assigning IP Addresses"
    
    # ns-client: 10.0.0.2/24
    print_info "ns-client: veth-c -> 10.0.0.2/24"
    ip netns exec ns-client ip addr add 10.0.0.2/24 dev veth-c
    ip netns exec ns-client ip link set veth-c up
    ip netns exec ns-client ip link set lo up
    
    # ns-firewall: 10.0.0.1/24 (client side), 10.0.1.1/24 (server side)
    print_info "ns-firewall: veth-fw-c -> 10.0.0.1/24"
    ip netns exec ns-firewall ip addr add 10.0.0.1/24 dev veth-fw-c
    ip netns exec ns-firewall ip link set veth-fw-c up
    
    print_info "ns-firewall: veth-fw-s -> 10.0.1.1/24"
    ip netns exec ns-firewall ip addr add 10.0.1.1/24 dev veth-fw-s
    ip netns exec ns-firewall ip link set veth-fw-s up
    ip netns exec ns-firewall ip link set lo up
    
    # ns-server: 10.0.1.2/24
    print_info "ns-server: veth-s -> 10.0.1.2/24"
    ip netns exec ns-server ip addr add 10.0.1.2/24 dev veth-s
    ip netns exec ns-server ip link set veth-s up
    ip netns exec ns-server ip link set lo up
    
    print_success "IP addresses assigned and interfaces brought up"
}

#############################################################################
# Function: Configure routing
#############################################################################
setup_routing() {
    print_section "Configuring Routing"
    
    # Client default route -> firewall
    print_info "ns-client: Adding default route via 10.0.0.1"
    ip netns exec ns-client ip route add default via 10.0.0.1
    
    # Server default route -> firewall
    print_info "ns-server: Adding default route via 10.0.1.1"
    ip netns exec ns-server ip route add default via 10.0.1.1
    
    # Enable IP forwarding in firewall namespace
    print_info "ns-firewall: Enabling IP forwarding"
    ip netns exec ns-firewall sysctl -w net.ipv4.ip_forward=1 > /dev/null
    
    print_success "Routing configured"
}

#############################################################################
# Function: Configure nftables firewall rules
#############################################################################
setup_firewall() {
    print_section "Configuring nftables Firewall Rules"
    
    # Create nftables configuration
    print_info "Creating firewall ruleset in ns-firewall"
    
    ip netns exec ns-firewall nft -f - << 'EOF'
# Flush any existing rules
flush ruleset

# Define filter table for IPv4
table ip filter {
    # Forward chain - handles packets passing through the firewall
    chain forward {
        # Base chain for forwarding with default drop policy
        type filter hook forward priority 0; policy drop;
        
        # Enable connection tracking for stateful firewall
        ct state established,related log prefix "[ALLOWED] Established/Related: " accept comment "Allow established/related connections"
        
        # Allow ICMP (ping) - bidirectional
        ip protocol icmp log prefix "[ALLOWED] ICMP: " accept comment "Allow ICMP (ping)"
        
        # Allow TCP port 80 (HTTP)
        tcp dport 80 log prefix "[ALLOWED] HTTP port 80: " accept comment "Allow HTTP traffic"
        
        # Allow UDP port 53 (DNS)
        udp dport 53 log prefix "[ALLOWED] DNS port 53: " accept comment "Allow DNS traffic"
        
        # Explicitly drop TCP port 22 (SSH)
        tcp dport 22 log prefix "[BLOCKED] SSH port 22: " drop comment "Block SSH traffic"
        
        # Log all other dropped packets
        log prefix "[BLOCKED] Default Drop: " drop
    }
    
    # Input chain - traffic destined to the firewall itself
    chain input {
        type filter hook input priority 0; policy accept;
        
        # Allow loopback
        iif lo accept
        
        # Allow established connections
        ct state established,related accept
        
        # Allow ICMP to firewall itself
        ip protocol icmp accept
    }
    
    # Output chain - traffic originating from the firewall
    chain output {
        type filter hook output priority 0; policy accept;
    }
}
EOF
    
    print_success "Firewall rules applied"
    
    # Display the ruleset
    print_info "Current nftables ruleset:"
    ip netns exec ns-firewall nft list ruleset | sed 's/^/  /'
}

#############################################################################
# Function: Start packet tracing
#############################################################################
start_tracing() {
    print_section "Starting Packet Trace Monitoring"
    
    # Clear old log file
    > "$TRACE_LOG"
    
    print_info "Setting up packet capture and analysis system"
    print_info "Logs will be written to: $TRACE_LOG"
    
    # Start tcpdump on both firewall interfaces to capture all traffic
    # Capture on client-side interface
    ip netns exec ns-firewall tcpdump -i veth-fw-c -n -l 2>/dev/null | while read line; do
        echo "[$(date '+%H:%M:%S')] [INTERFACE: veth-fw-c] $line" >> "$TRACE_LOG"
    done &
    TCPDUMP_PID1=$!
    
    # Capture on server-side interface
    ip netns exec ns-firewall tcpdump -i veth-fw-s -n -l 2>/dev/null | while read line; do
        echo "[$(date '+%H:%M:%S')] [INTERFACE: veth-fw-s] $line" >> "$TRACE_LOG"
    done &
    TCPDUMP_PID2=$!
    
    # Save PIDs for cleanup
    echo "$TCPDUMP_PID1" > "$TRACE_PID_FILE"
    echo "$TCPDUMP_PID2" >> "$TRACE_PID_FILE"
    
    # Start a custom analyzer that watches conntrack and generates friendly logs
    (
        echo "=== Firewall Activity Log Started at $(date) ===" >> "$TRACE_LOG"
        echo "" >> "$TRACE_LOG"
        
        # Monitor conntrack events
        ip netns exec ns-firewall conntrack -E -o timestamp 2>/dev/null | while read line; do
            if echo "$line" | grep -q "DESTROY"; then
                # Connection ended
                proto=$(echo "$line" | grep -oP '(?<=proto=)[^ ]+' || echo "unknown")
                src=$(echo "$line" | grep -oP '(?<=src=)[0-9.]+' | head -1 || echo "unknown")
                dst=$(echo "$line" | grep -oP '(?<=dst=)[0-9.]+' | head -1 || echo "unknown")
                sport=$(echo "$line" | grep -oP '(?<=sport=)[0-9]+' | head -1 || echo "unknown")
                dport=$(echo "$line" | grep -oP '(?<=dport=)[0-9]+' | head -1 || echo "unknown")
                
                # Determine if allowed or blocked based on port
                status="UNKNOWN"
                if [ "$proto" = "icmp" ]; then
                    status="[ALLOWED] ICMP"
                elif [ "$dport" = "80" ]; then
                    status="[ALLOWED] HTTP"
                elif [ "$dport" = "53" ]; then
                    status="[ALLOWED] DNS"
                elif [ "$dport" = "22" ]; then
                    status="[BLOCKED] SSH"
                else
                    status="[BLOCKED] Default"
                fi
                
                echo "[$(date '+%H:%M:%S')] $status: $proto $src:$sport -> $dst:$dport (Connection closed)" >> "$TRACE_LOG"
            fi
        done
    ) &
    CONNTRACK_PID=$!
    echo "$CONNTRACK_PID" >> "$TRACE_PID_FILE"
    
    # Give it a moment to start
    sleep 2
    
    print_success "Packet capture started on firewall interfaces"
    print_success "Connection tracking monitor started (PID: $CONNTRACK_PID)"
    print_info "All traffic is being logged with timestamps"
}

#############################################################################
# Function: Display test instructions
#############################################################################
show_instructions() {
    print_section "Firewall Lab Setup Complete!"
    
    echo -e "${GREEN}Network Topology:${NC}"
    echo -e "  ${BLUE}ns-client${NC} (10.0.0.2) <--veth--> ${BLUE}ns-firewall${NC} (10.0.0.1 | 10.0.1.1) <--veth--> ${BLUE}ns-server${NC} (10.0.1.2)"
    echo ""
    
    echo -e "${GREEN}Firewall Rules (in ns-firewall):${NC}"
    echo -e "  ${GREEN}✓${NC} ICMP (ping) - ${GREEN}ALLOWED${NC}"
    echo -e "  ${GREEN}✓${NC} TCP port 80 (HTTP) - ${GREEN}ALLOWED${NC}"
    echo -e "  ${GREEN}✓${NC} UDP port 53 (DNS) - ${GREEN}ALLOWED${NC}"
    echo -e "  ${RED}✗${NC} TCP port 22 (SSH) - ${RED}BLOCKED${NC}"
    echo -e "  ${RED}✗${NC} All other traffic - ${RED}BLOCKED (default policy)${NC}"
    echo ""
    
    echo -e "${GREEN}Testing Commands:${NC}"
    echo ""
    echo -e "${YELLOW}1. Test ICMP (should succeed):${NC}"
    echo -e "   ${BLUE}sudo ip netns exec ns-client ping -c 3 10.0.1.2${NC}"
    echo ""
    
    echo -e "${YELLOW}2. Test HTTP on port 80 (should succeed):${NC}"
    echo -e "   # First, start a simple HTTP server in ns-server:"
    echo -e "   ${BLUE}sudo ip netns exec ns-server python3 -m http.server 80 &${NC}"
    echo -e "   # Then, try to connect from ns-client:"
    echo -e "   ${BLUE}sudo ip netns exec ns-client curl -m 5 http://10.0.1.2:80${NC}"
    echo ""
    
    echo -e "${YELLOW}3. Test SSH on port 22 (should be blocked):${NC}"
    echo -e "   ${BLUE}sudo ip netns exec ns-client nc -zv -w 2 10.0.1.2 22${NC}"
    echo -e "   ${BLUE}sudo ip netns exec ns-client telnet 10.0.1.2 22${NC}"
    echo ""
    
    echo -e "${YELLOW}4. Test blocked port (e.g., port 8080 - should be blocked):${NC}"
    echo -e "   ${BLUE}sudo ip netns exec ns-client nc -zv -w 2 10.0.1.2 8080${NC}"
    echo ""
    
    echo -e "${GREEN}Monitoring & Logs:${NC}"
    echo ""
    echo -e "${YELLOW}Option 1 - Use the Python real-time monitor (RECOMMENDED):${NC}"
    echo -e "   ${BLUE}sudo python3 firewall_monitor.py${NC}"
    echo -e "   ${CYAN}(Shows color-coded ALLOW/BLOCK decisions in real-time)${NC}"
    echo ""
    echo -e "${YELLOW}Option 2 - View raw packet captures:${NC}"
    echo -e "   ${BLUE}tail -f $TRACE_LOG${NC}"
    echo ""
    echo -e "${YELLOW}View nftables rules:${NC}"
    echo -e "   ${BLUE}sudo ip netns exec ns-firewall nft list ruleset${NC}"
    echo ""
    echo -e "${YELLOW}Check namespace connectivity:${NC}"
    echo -e "   ${BLUE}sudo ip netns exec ns-firewall ip addr${NC}"
    echo ""
    
    echo -e "${GREEN}Cleanup:${NC}"
    echo -e "   To remove all namespaces and rules, run:"
    echo -e "   ${BLUE}sudo $0 cleanup${NC}"
    echo ""
    
    echo -e "${GREEN}Quick Test Script:${NC}"
    echo -e "   Run all tests automatically:"
    echo -e "   ${BLUE}sudo $0 test${NC}"
    echo ""
}

#############################################################################
# Function: Run automated tests
#############################################################################
run_tests() {
    print_section "Running Automated Firewall Tests"
    
    echo -e "\n${YELLOW}Test 1: ICMP (ping) - Should SUCCEED${NC}"
    echo -e "${BLUE}Command: ip netns exec ns-client ping -c 3 10.0.1.2${NC}\n"
    if ip netns exec ns-client ping -c 3 -W 2 10.0.1.2; then
        print_success "ICMP test PASSED - Ping is allowed"
    else
        print_error "ICMP test FAILED - Ping should be allowed"
    fi
    
    echo -e "\n${YELLOW}Test 2: TCP Port 22 (SSH) - Should be BLOCKED${NC}"
    echo -e "${BLUE}Command: ip netns exec ns-client nc -zv -w 2 10.0.1.2 22${NC}\n"
    if ip netns exec ns-client timeout 3 nc -zv -w 2 10.0.1.2 22 2>&1; then
        print_error "SSH test FAILED - Port 22 should be blocked"
    else
        print_success "SSH test PASSED - Port 22 is blocked"
    fi
    
    echo -e "\n${YELLOW}Test 3: TCP Port 8080 (Custom) - Should be BLOCKED (default policy)${NC}"
    echo -e "${BLUE}Command: ip netns exec ns-client nc -zv -w 2 10.0.1.2 8080${NC}\n"
    if ip netns exec ns-client timeout 3 nc -zv -w 2 10.0.1.2 8080 2>&1; then
        print_error "Custom port test FAILED - Port 8080 should be blocked"
    else
        print_success "Custom port test PASSED - Port 8080 is blocked by default policy"
    fi
    
    echo -e "\n${YELLOW}Test 4: HTTP Port 80 - Should SUCCEED${NC}"
    print_info "Starting HTTP server on ns-server..."
    ip netns exec ns-server python3 -m http.server 80 > /dev/null 2>&1 &
    HTTP_PID=$!
    sleep 2
    
    echo -e "${BLUE}Command: ip netns exec ns-client curl -m 5 http://10.0.1.2:80${NC}\n"
    if ip netns exec ns-client curl -m 5 -s http://10.0.1.2:80 > /dev/null 2>&1; then
        print_success "HTTP test PASSED - Port 80 is allowed"
    else
        print_error "HTTP test FAILED - Port 80 should be allowed"
    fi
    
    # Cleanup HTTP server
    kill $HTTP_PID 2>/dev/null || true
    
    print_section "Test Summary Complete"
    echo -e "${YELLOW}Check the trace log for detailed packet flow:${NC}"
    echo -e "   ${BLUE}tail -50 $TRACE_LOG${NC}"
}

#############################################################################
# Function: Display usage
#############################################################################
usage() {
    echo -e "\n${GREEN}Firewall Lab - Usage${NC}\n"
    echo -e "  ${BLUE}$0${NC}              - Set up the complete firewall lab"
    echo -e "  ${BLUE}$0 cleanup${NC}      - Remove all namespaces, interfaces, and rules"
    echo -e "  ${BLUE}$0 test${NC}         - Run automated tests after setup"
    echo -e "  ${BLUE}$0 help${NC}         - Show this help message"
    echo ""
}

#############################################################################
# Main execution
#############################################################################
main() {
    # Check if running as root
    if [ "$EUID" -ne 0 ]; then
        print_error "This script must be run as root (use sudo)"
        exit 1
    fi
    
    # Check for required commands
    for cmd in ip nft nc curl python3; do
        if ! command -v "$cmd" &> /dev/null; then
            print_error "Required command '$cmd' not found. Please install it first."
            exit 1
        fi
    done
    
    print_section "Firewall Lab - Automated Setup"
    
    # Run cleanup first
    cleanup
    
    # Build the topology
    create_namespaces
    setup_network
    assign_ips
    setup_routing
    setup_firewall
    start_tracing
    
    # Display instructions
    show_instructions
}

#############################################################################
# Script entry point
#############################################################################
case "${1:-setup}" in
    setup|"")
        main
        ;;
    cleanup)
        cleanup
        print_success "Cleanup completed. All namespaces and rules removed."
        ;;
    test)
        run_tests
        ;;
    help|--help|-h)
        usage
        ;;
    *)
        print_error "Unknown command: $1"
        usage
        exit 1
        ;;
esac

print_success "Script execution completed"
