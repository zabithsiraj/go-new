# 🗑️ Uninstall Guide for Go MTA Relay

## 📋 Overview

This guide explains how to safely and completely remove the Go MTA Relay system from your server using the `uninstall.sh` script.

## ⚠️ Important Warnings

### **Before Uninstalling:**
- ✅ **Backup important emails** from `/var/mailqueue/`
- ✅ **Update Acelle Mail configuration** to use different SMTP settings
- ✅ **Note down SSL certificate details** if you need them later
- ✅ **Ensure no critical emails** are in the queue

### **What Gets Removed:**
- 🗑️ **MTA server and queue processor**
- 🗑️ **Systemd services** (mta-server, mta-queue)
- 🗑️ **Queue directory and emails** (with backup option)
- 🗑️ **Log files** (mta-server.log, mta-queue.log)
- 🗑️ **Configuration files** (users.txt)
- 🗑️ **Firewall rules** (ports 465, 587)
- 🗑️ **SSL certificates** (optional)

## 🚀 Quick Uninstall

### **One-Command Uninstall:**

```bash
sudo ./uninstall.sh
```

### **What Happens:**

1. **Confirmation Prompt** - Script asks for confirmation
2. **Service Stop** - Stops and disables systemd services
3. **File Removal** - Removes MTA files and directories
4. **Queue Backup** - Offers to backup emails before removal
5. **SSL Management** - Options for SSL certificate handling
6. **Firewall Cleanup** - Removes port rules
7. **Go Cleanup** - Optional Go installation removal
8. **Final Cleanup** - Removes temporary files

## 📋 Step-by-Step Process

### **Step 1: Run Uninstall Script**

```bash
sudo ./uninstall.sh
```

### **Step 2: Confirm Uninstallation**

The script will show:
```
⚠️  WARNING: This will completely remove the MTA relay system!

This will remove:
  - MTA server and queue processor
  - Systemd services
  - SSL certificates (optional)
  - Queue directory and emails
  - Log files
  - Configuration files

This action cannot be undone!

Are you sure you want to continue? (yes/no): yes
```

### **Step 3: Email Backup (Optional)**

If emails are found in queue:
```
[!] Found 15 emails in queue
Do you want to backup emails before removal? (yes/no): yes
[+] Emails backed up to: /tmp/mta_backup_20241201_143022
```

### **Step 4: SSL Certificate Management**

Choose SSL certificate handling:
```
SSL Certificate Management

SSL certificates are managed by Let's Encrypt and may be used by other services.
Options:
1. Remove only MTA-related certificates
2. Keep all certificates (recommended)
3. Remove all Let's Encrypt certificates

Choose option (1/2/3): 2
```

### **Step 5: Go Installation Cleanup**

Choose whether to remove Go:
```
Go Installation Cleanup

Go may be used by other applications on this system.
Do you want to remove Go installation? (yes/no): no
```

## 🔧 Manual Uninstall (Alternative)

If you prefer manual uninstall:

### **1. Stop Services**
```bash
sudo systemctl stop mta-server mta-queue
sudo systemctl disable mta-server mta-queue
```

### **2. Remove Service Files**
```bash
sudo rm -f /etc/systemd/system/mta-server.service
sudo rm -f /etc/systemd/system/mta-queue.service
sudo systemctl daemon-reload
```

### **3. Remove MTA Files**
```bash
sudo rm -rf /opt/go-mta
sudo rm -f /usr/local/bin/mta-server
sudo rm -f /usr/local/bin/mta-queue
```

### **4. Remove Queue and Logs**
```bash
# Backup emails first (optional)
sudo cp -r /var/mailqueue /tmp/mta_backup_$(date +%Y%m%d_%H%M%S)

# Remove queue and logs
sudo rm -rf /var/mailqueue
sudo rm -f /var/log/mta-*.log
sudo rm -f /var/log/mta-*.err
```

### **5. Remove Configuration**
```bash
sudo rm -f /root/users.txt
```

### **6. Remove Firewall Rules**
```bash
# UFW
sudo ufw delete allow 465/tcp
sudo ufw delete allow 587/tcp

# iptables
sudo iptables -D INPUT -p tcp --dport 465 -j ACCEPT
sudo iptables -D INPUT -p tcp --dport 587 -j ACCEPT
```

### **7. SSL Certificate Cleanup**
```bash
# Remove MTA renewal hook
sudo rm -f /etc/letsencrypt/renewal-hooks/post/mta-restart.sh

# Optional: Remove all Let's Encrypt certificates
sudo certbot delete --all
```

## 🔍 Verification Commands

### **Check if Services are Removed:**
```bash
# Check service status
systemctl status mta-server mta-queue

# Check if files exist
ls -la /opt/go-mta
ls -la /var/mailqueue
ls -la /var/log/mta-*.log
```

### **Check Firewall Rules:**
```bash
# Check UFW rules
sudo ufw status

# Check iptables rules
sudo iptables -L | grep "465\|587"
```

### **Check Port Status:**
```bash
# Check if ports are still listening
netstat -tlnp | grep :465
netstat -tlnp | grep :587
```

## 📊 Uninstall Options

### **SSL Certificate Options:**

#### **Option 1: Remove MTA-related only**
- ✅ Removes MTA renewal hooks
- ✅ Keeps other SSL certificates
- ✅ Safe for multi-service servers

#### **Option 2: Keep all certificates (Recommended)**
- ✅ Keeps all Let's Encrypt certificates
- ✅ Safe for other services
- ✅ No impact on other applications

#### **Option 3: Remove all certificates**
- ⚠️ Removes ALL Let's Encrypt certificates
- ⚠️ Affects other services
- ⚠️ Use only if no other services need SSL

### **Go Installation Options:**

#### **Keep Go (Recommended)**
- ✅ Safe for other Go applications
- ✅ No impact on system
- ✅ Faster for future Go projects

#### **Remove Go**
- 🗑️ Completely removes Go installation
- 🗑️ Frees up disk space
- ⚠️ May affect other Go applications

## 🚨 Troubleshooting

### **Common Issues:**

#### **1. Services Won't Stop**
```bash
# Force stop services
sudo systemctl kill mta-server mta-queue

# Check for zombie processes
ps aux | grep mta
```

#### **2. Files Won't Delete**
```bash
# Check file permissions
ls -la /opt/go-mta

# Force remove with sudo
sudo rm -rf /opt/go-mta
```

#### **3. Firewall Rules Won't Remove**
```bash
# Check UFW status
sudo ufw status numbered

# Remove by rule number
sudo ufw delete [rule_number]
```

#### **4. SSL Certificate Issues**
```bash
# Check certificate status
sudo certbot certificates

# Remove specific certificates
sudo certbot delete --cert-name yourdomain.com
```

## 📋 Post-Uninstall Checklist

### **After Uninstallation:**

1. ✅ **Update Acelle Mail configuration**
   - Remove MTA server settings
   - Configure alternative SMTP server

2. ✅ **Clean up backups**
   - Review `/tmp/mta_backup_*` directories
   - Remove if no longer needed

3. ✅ **Update DNS records**
   - Remove SPF records if no longer needed
   - Update MX records if necessary

4. ✅ **Monitor system**
   - Check for any remaining processes
   - Verify no port conflicts

5. ✅ **Document changes**
   - Note what was removed
   - Keep backup locations for reference

## 🎉 Success Indicators

After successful uninstallation:

- ✅ **No MTA services running**
- ✅ **No MTA files remaining**
- ✅ **No firewall rules for ports 465/587**
- ✅ **Clean system state**
- ✅ **No port conflicts**

## 🔄 Reinstallation

If you need to reinstall later:

```bash
# Clone repository again
git clone https://github.com/yourusername/go-mta-relay.git
cd go-mta-relay

# Run installation
sudo ./install.sh
```

## 📞 Support

If you encounter issues during uninstallation:

1. **Check logs** for error messages
2. **Review backup files** for important data
3. **Contact support** with specific error details
4. **Consider manual cleanup** if script fails

The uninstall script provides a **safe and complete removal** of the MTA relay system! 🗑️
