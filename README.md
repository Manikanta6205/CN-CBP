# 🔥 Packet Filtering Firewall Lab with Network Namespaces

A complete automation framework for simulating a packet filtering firewall on Ubuntu using network namespaces and nftables.

---

## 📋 Table of Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Files Description](#files-description)
- [How It Works](#how-it-works)
- [Understanding the Logs](#understanding-the-logs)
- [Testing Guide](#testing-guide)
- [Firewall Rules](#firewall-rules)
- [Troubleshooting](#troubleshooting)
- [Cleanup](#cleanup)

---

## 🎯 Overview

This project creates a realistic firewall simulation using Linux network namespaces to isolate three virtual networks:
- **Client Network** (10.0.0.0/24)
- **Firewall** (bridges both networks)
- **Server Network** (10.0.1.0/24)

The firewall implements packet filtering using **nftables** with custom rules to allow or block specific protocols and ports.

---

## 🏗️ Architecture

```
┌─────────────────┐         ┌──────────────────┐         ┌─────────────────┐
│   ns-client     │         │   ns-firewall    │         │   ns-server     │
│                 │         │                  │         │                 │
│  10.0.0.2/24    │◄────────┤  10.0.0.1/24     │         │  10.0.1.2/24    │
│                 │ veth-c  │       |          │         │                 │
│                 │◄───────►│  veth-fw-c       │         │                 │
└─────────────────┘         │                  │         └─────────────────┘
                            │  10.0.1.1/24     │
                            │       |          │
                            │  veth-fw-s       │◄────────►  veth-s
                            │                  │
                            │  [nftables]      │
                            │  Firewall Rules  │
                            └──────────────────┘
```

### Network Namespaces:
- **ns-client**: Simulates a client machine
- **ns-firewall**: Acts as the firewall/router with IP forwarding enabled
- **ns-server**: Simulates a server machine

### Virtual Ethernet Pairs (veth):
- `veth-c ↔ veth-fw-c`: Connects client to firewall
- `veth-s ↔ veth-fw-s`: Connects server to firewall

---

## ✅ Prerequisites

Make sure you have the following installed on Ubuntu:

```bash
sudo apt update
sudo apt install -y iproute2 nftables tcpdump netcat curl python3
```

**Required tools:**
- `ip` - Network namespace and interface management
- `nft` - nftables firewall configuration
- `tcpdump` - Packet capture for logging
- `nc` (netcat) - Network testing
- `curl` - HTTP testing
- `python3` - For HTTP server testing

---

## 🚀 Quick Start

### 1. Run the setup script:
```bash
sudo ./firewall_lab.sh
```

This will:
- Clean up any existing setup
- Create three network namespaces
- Configure veth pairs and IP addresses
- Set up routing and IP forwarding
- Apply nftables firewall rules
- Start packet capture logging

### 2. Run automated tests:
```bash
sudo ./firewall_lab.sh test
```

### 3. View logs:
```bash
# Real-time packet capture
tail -f /tmp/firewall_trace.log

# Analyzed summary
sudo ./analyze_logs.sh
```

---

## 📁 Files Description

### `firewall_lab.sh` (Main Script)
The core automation script that handles:
- Namespace creation and deletion
- Network interface configuration
- nftables rule setup
- Packet capture logging
- Automated testing

**Usage:**
```bash
sudo ./firewall_lab.sh          # Full setup
sudo ./firewall_lab.sh test     # Run tests
sudo ./firewall_lab.sh cleanup  # Remove everything
sudo ./firewall_lab.sh help     # Show help
```

### `analyze_logs.sh` (Log Analyzer)
Analyzes the packet capture log and provides a summary of:
- ICMP traffic (allowed)
- SSH attempts (blocked)
- Port 8080 attempts (blocked)
- Other traffic patterns

**Usage:**
```bash
sudo ./analyze_logs.sh
```

### `/tmp/firewall_trace.log` (Packet Log)
Contains real-time packet captures from both firewall interfaces using `tcpdump`.

---

## 🔍 How It Works

### 1. **Network Namespace Isolation**
Each namespace has its own isolated network stack:
```bash
# View all namespaces
ip netns list

# Execute commands in a namespace
sudo ip netns exec ns-client ping 10.0.1.2
```

### 2. **Virtual Ethernet (veth) Pairs**
veth pairs act like virtual network cables:
- One end in the client/server namespace
- Other end in the firewall namespace
- Packets entering one end come out the other

### 3. **IP Forwarding**
The firewall namespace has IP forwarding enabled:
```bash
sudo ip netns exec ns-firewall sysctl net.ipv4.ip_forward
# Output: net.ipv4.ip_forward = 1
```

### 4. **nftables Packet Filtering**
Rules are applied in the firewall's `forward` chain to filter packets passing through:
```bash
sudo ip netns exec ns-firewall nft list ruleset
```

### 5. **Packet Capture Logging**
`tcpdump` monitors both firewall interfaces and logs all traffic to `/tmp/firewall_trace.log`

---

## 📊 Understanding the Logs

### **Log Format:**
```
[TIMESTAMP] [INTERFACE: veth-fw-c/veth-fw-s] PACKET_DETAILS
```

### **Identifying ALLOWED vs BLOCKED Traffic:**

#### ✅ **ALLOWED Traffic Pattern:**
Traffic appears on **BOTH** firewall interfaces (client-side AND server-side):

```
[16:00:21] [INTERFACE: veth-fw-c] IP 10.0.0.2 > 10.0.1.2: ICMP echo request
[16:00:21] [INTERFACE: veth-fw-s] IP 10.0.0.2 > 10.0.1.2: ICMP echo request
[16:00:21] [INTERFACE: veth-fw-s] IP 10.0.1.2 > 10.0.0.2: ICMP echo reply
[16:00:21] [INTERFACE: veth-fw-c] IP 10.0.1.2 > 10.0.0.2: ICMP echo reply
```
**Indicators:**
- ✅ Packet crosses firewall (visible on both interfaces)
- ✅ Response received
- ✅ Bidirectional traffic

#### ❌ **BLOCKED Traffic Pattern:**
Traffic appears **ONLY** on client-side interface, with retransmissions:

```
[16:00:30] [INTERFACE: veth-fw-c] IP 10.0.0.2 > 10.0.1.2.22: Flags [S], seq 2651752414
[16:00:31] [INTERFACE: veth-fw-c] IP 10.0.0.2 > 10.0.1.2.22: Flags [S], seq 2651752414
                                                                    ^^^^^^^^^^^^
                                                              (same seq = retransmission)
```
**Indicators:**
- ❌ Only on `veth-fw-c` (client-facing interface)
- ❌ No traffic on `veth-fw-s` (server-side)
- ❌ TCP SYN retransmissions (same sequence number)
- ❌ No response

### **TCP Flags:**
- `[S]` = SYN (connection request)
- `[S.]` = SYN-ACK (connection accepted)
- `[.]` = ACK (acknowledgment)
- `[P]` = PUSH (data transfer)
- `[F]` = FIN (connection close)

---

## 🧪 Testing Guide

### **Test 1: ICMP (Ping) - Should SUCCEED ✅**
```bash
sudo ip netns exec ns-client ping -c 3 10.0.1.2
```
**Expected:** 3 packets transmitted, 3 received, 0% packet loss

**In logs:** You'll see both echo request and reply on both interfaces

---

### **Test 2: HTTP Port 80 - Should SUCCEED ✅**

Start a web server in ns-server:
```bash
sudo ip netns exec ns-server python3 -m http.server 80 &
```

Connect from ns-client:
```bash
sudo ip netns exec ns-client curl -m 5 http://10.0.1.2:80
```
**Expected:** HTML directory listing from the server

**In logs:** Complete TCP 3-way handshake (SYN, SYN-ACK, ACK)

---

### **Test 3: SSH Port 22 - Should be BLOCKED ❌**
```bash
sudo ip netns exec ns-client nc -zv -w 2 10.0.1.2 22
```
**Expected:** Connection timeout

**In logs:** Only SYN packets on client interface, retransmissions, no replies

---

### **Test 4: Custom Port 8080 - Should be BLOCKED ❌**
```bash
sudo ip netns exec ns-client nc -zv -w 2 10.0.1.2 8080
```
**Expected:** Connection timeout (blocked by default DROP policy)

**In logs:** Only SYN packets on client interface, no server-side traffic

---

### **Test 5: DNS Port 53 (UDP) - Should SUCCEED ✅**
```bash
# Start a simple UDP listener on port 53
sudo ip netns exec ns-server nc -u -l 53 &

# Send UDP packet from client
echo "test" | sudo ip netns exec ns-client nc -u -w 1 10.0.1.2 53
```
**Expected:** Packet delivered

---

## 🛡️ Firewall Rules

The nftables firewall in `ns-firewall` has the following configuration:

### **Rule Summary:**

| Protocol | Port | Action | Description |
|----------|------|--------|-------------|
| ICMP | - | ✅ ACCEPT | Allow ping (echo request/reply) |
| TCP | 80 | ✅ ACCEPT | Allow HTTP traffic |
| UDP | 53 | ✅ ACCEPT | Allow DNS queries |
| TCP | 22 | ❌ DROP | Block SSH connections |
| ALL | ALL | ❌ DROP | Default policy (drop everything else) |

### **Connection Tracking:**
The firewall uses **stateful inspection** - established and related connections are automatically allowed:
```
ct state established,related accept
```

### **View Current Rules:**
```bash
sudo ip netns exec ns-firewall nft list ruleset
```

### **Modify Rules:**
Edit the `setup_firewall()` function in `firewall_lab.sh` and rerun:
```bash
sudo ./firewall_lab.sh cleanup && sudo ./firewall_lab.sh
```

---

## 🐛 Troubleshooting

### **Issue: "Cannot open network namespace"**
**Solution:** Run the setup script first:
```bash
sudo ./firewall_lab.sh
```

---

### **Issue: Ping works but packets don't appear in logs**
**Solution:** Make sure tcpdump is running:
```bash
ps aux | grep tcpdump
# Should show 2 tcpdump processes

# If not running, restart setup:
sudo ./firewall_lab.sh cleanup && sudo ./firewall_lab.sh
```

---

### **Issue: Permission denied errors**
**Solution:** All commands must be run with `sudo`:
```bash
sudo ./firewall_lab.sh
sudo ./analyze_logs.sh
```

---

### **Issue: Packet loss or no connectivity**
**Check routing:**
```bash
sudo ip netns exec ns-client ip route
sudo ip netns exec ns-server ip route
```

**Check IP forwarding:**
```bash
sudo ip netns exec ns-firewall sysctl net.ipv4.ip_forward
# Should output: net.ipv4.ip_forward = 1
```

**Check interfaces are up:**
```bash
sudo ip netns exec ns-firewall ip link show
# All interfaces should show "state UP"
```

---

### **Issue: Log file is empty**
**Solution:** Wait a few seconds after setup, then generate traffic:
```bash
sudo ip netns exec ns-client ping -c 3 10.0.1.2
tail -20 /tmp/firewall_trace.log
```

---

## 🧹 Cleanup

### **Remove all namespaces and configurations:**
```bash
sudo ./firewall_lab.sh cleanup
```

This will:
- Delete all network namespaces (`ns-client`, `ns-firewall`, `ns-server`)
- Remove veth pairs
- Stop packet capture processes
- Flush nftables rules
- Remove log files

---

## 📚 Additional Resources

### **Understanding Network Namespaces:**
```bash
# List all namespaces
ip netns list

# Execute command in namespace
sudo ip netns exec <namespace> <command>

# Enter namespace shell
sudo ip netns exec ns-client bash
```

### **Debugging Commands:**

**View all interfaces in a namespace:**
```bash
sudo ip netns exec ns-firewall ip addr
```

**Test connectivity:**
```bash
# From client to firewall
sudo ip netns exec ns-client ping -c 1 10.0.0.1

# From client to server
sudo ip netns exec ns-client ping -c 1 10.0.1.2
```

**Monitor nftables counters:**
```bash
# Add counters to rules (automatically included)
sudo ip netns exec ns-firewall nft list ruleset -a

# Watch in real-time
watch -n 1 'sudo ip netns exec ns-firewall nft list ruleset'
```

**Packet capture on specific interface:**
```bash
sudo ip netns exec ns-firewall tcpdump -i veth-fw-c -n
```

---

## 🎓 Learning Objectives

By working with this lab, you'll understand:

1. **Network Namespaces** - Process-level network isolation
2. **Virtual Networking** - veth pairs and bridge concepts
3. **Packet Filtering** - How firewalls inspect and filter traffic
4. **nftables** - Modern Linux firewall framework
5. **Stateful Firewalls** - Connection tracking and state management
6. **TCP/IP** - Protocol behavior, 3-way handshake, retransmissions
7. **Packet Analysis** - Reading tcpdump output, identifying patterns
8. **Linux Routing** - IP forwarding and routing tables

---

## 📝 Quick Reference

### **Essential Commands:**

```bash
# Setup
sudo ./firewall_lab.sh

# Test everything
sudo ./firewall_lab.sh test

# View logs
tail -f /tmp/firewall_trace.log

# Analyze logs
sudo ./analyze_logs.sh

# View firewall rules
sudo ip netns exec ns-firewall nft list ruleset

# Manual tests
sudo ip netns exec ns-client ping 10.0.1.2
sudo ip netns exec ns-client nc -zv 10.0.1.2 22

# Cleanup
sudo ./firewall_lab.sh cleanup
```

---

## 🏆 Success Criteria

Your firewall lab is working correctly if:

✅ Ping (ICMP) from client to server succeeds  
✅ HTTP (port 80) connections succeed  
✅ DNS (port 53 UDP) traffic is allowed  
❌ SSH (port 22) connections are blocked  
❌ Arbitrary ports (e.g., 8080) are blocked  
📝 Logs show traffic patterns clearly  
📊 `analyze_logs.sh` shows correct ALLOW/BLOCK counts  

---

## 📧 Support

If you encounter issues:

1. Check the [Troubleshooting](#troubleshooting) section
2. Verify prerequisites are installed
3. Run cleanup and setup again: `sudo ./firewall_lab.sh cleanup && sudo ./firewall_lab.sh`
4. Check logs: `tail -100 /tmp/firewall_trace.log`

---

## 📜 License

This project is open source and available for educational purposes.

---

**Created:** November 6, 2025  
**Version:** 1.0  
**Platform:** Ubuntu Linux with network namespaces and nftables

---

🔥 **Happy Firewall Testing!** 🔥
