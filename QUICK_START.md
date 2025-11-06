# QUICK COMMAND REFERENCE

## Directory
```bash
cd ~/CN\ CBP
```

## Commands (run in order)

### 1. Cleanup
```bash
sudo ./firewall_lab.sh cleanup
```

### 2. Setup
```bash
sudo ./firewall_lab.sh
```

### 3. Test
```bash
sudo ./firewall_lab.sh test
```

### 4. View logs
```bash
sudo ./analyze_logs.sh
tail -50 /tmp/firewall_trace.log
```

## All-in-one command
```bash
cd ~/CN\ CBP && sudo ./firewall_lab.sh cleanup && sudo ./firewall_lab.sh && sudo ./firewall_lab.sh test && sudo ./analyze_logs.sh
```
