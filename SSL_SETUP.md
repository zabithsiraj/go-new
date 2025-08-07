# 🔐 SSL Setup Guide for Go MTA Relay

## 📋 Overview

This guide explains how the installation script automatically sets up Let's Encrypt SSL certificates for secure email delivery on ports 465 (SMTPS) and 587 (STARTTLS).

## 🚀 Automatic SSL Installation

When you run `./install.sh`, the script automatically:

1. **Prompts for domain and email**
2. **Installs certbot** (Let's Encrypt client)
3. **Generates SSL certificates** for your domain
4. **Configures auto-renewal**
5. **Updates MTA server** to use SSL certificates
6. **Opens ports 465 and 587**

## 📋 Prerequisites

### **Domain Requirements:**
- ✅ **Domain name** pointing to your server
- ✅ **DNS A record** for your domain
- ✅ **Port 80 open** (for Let's Encrypt verification)

### **Server Requirements:**
- ✅ **Root access** (for certificate installation)
- ✅ **Internet connection** (for Let's Encrypt)
- ✅ **Port 80 available** (temporarily during installation)

## 🔧 Installation Process

### **1. Run Installation Script**

```bash
sudo ./install.sh
```

### **2. Enter Domain Information**

The script will prompt for:
```
Enter your domain (e.g., mail.yourdomain.com): mail.yourdomain.com
Enter your email for Let's Encrypt notifications: admin@yourdomain.com
```

### **3. Automatic SSL Setup**

The script automatically:
- ✅ **Installs certbot**
- ✅ **Checks domain resolution**
- ✅ **Generates SSL certificates**
- ✅ **Sets up auto-renewal**
- ✅ **Configures MTA server**

## 📊 SSL Certificate Details

### **Certificate Location:**
```
Certificate: /etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem
Private Key: /etc/letsencrypt/live/YOUR_DOMAIN/privkey.pem
```

### **Auto-Renewal:**
- ✅ **Automatic renewal** every 60 days
- ✅ **Service restart** after renewal
- ✅ **Cron job** for renewal checks

### **Certificate Validity:**
- ✅ **90 days** validity period
- ✅ **Free** from Let's Encrypt
- ✅ **Trusted** by all major email clients

## 🔐 Port Configuration

### **Port 465 (SMTPS):**
- **Protocol:** SMTP over SSL
- **Encryption:** Always encrypted
- **Use case:** Direct SSL connection

### **Port 587 (STARTTLS):**
- **Protocol:** SMTP with STARTTLS
- **Encryption:** Upgraded to SSL
- **Use case:** Modern email clients

## 📧 Acelle Mail Configuration

### **SSL Configuration:**
```yaml
SMTP Host: mail.yourdomain.com
SMTP Port: 465 (SSL) or 587 (STARTTLS)
SMTP Username: test
SMTP Password: Test@1234
Encryption: SSL/TLS
Authentication: Required
```

### **Recommended Settings:**
- **Port 465** for maximum compatibility
- **SSL/TLS encryption** enabled
- **Authentication required**

## 🔍 Verification Commands

### **Check SSL Certificate:**
```bash
# Verify certificate exists
ls -la /etc/letsencrypt/live/YOUR_DOMAIN/

# Check certificate validity
openssl x509 -in /etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem -noout -dates

# Test SSL connection
openssl s_client -connect YOUR_DOMAIN:465 -servername YOUR_DOMAIN
```

### **Check Service Status:**
```bash
# Check if services are running
systemctl status mta-server mta-queue

# Check if ports are listening
netstat -tlnp | grep :465
netstat -tlnp | grep :587
```

### **Test SSL Connection:**
```bash
# Test port 465 (SMTPS)
telnet YOUR_DOMAIN 465

# Test port 587 (STARTTLS)
telnet YOUR_DOMAIN 587
```

## 🛠️ Manual SSL Setup

If you need to set up SSL manually:

### **1. Install Certbot:**
```bash
apt-get update
apt-get install -y certbot
```

### **2. Generate Certificate:**
```bash
certbot certonly --standalone -d YOUR_DOMAIN --email YOUR_EMAIL --agree-tos --non-interactive
```

### **3. Update MTA Configuration:**
```bash
# Update SSL paths in main.go
sed -i "s|YOUR_DOMAIN|YOUR_ACTUAL_DOMAIN|g" main.go

# Rebuild MTA server
cd /opt/go-mta
go build -o mta-server main.go

# Restart service
systemctl restart mta-server
```

## 🔄 SSL Renewal

### **Automatic Renewal:**
- ✅ **Certbot handles renewal** automatically
- ✅ **Service restarts** after renewal
- ✅ **No manual intervention** required

### **Manual Renewal:**
```bash
# Test renewal
certbot renew --dry-run

# Force renewal
certbot renew

# Check renewal status
certbot certificates
```

## 🚨 Troubleshooting

### **Common Issues:**

#### **1. Domain Not Resolving:**
```bash
# Check DNS resolution
dig YOUR_DOMAIN
nslookup YOUR_DOMAIN

# Ensure domain points to server IP
hostname -I
```

#### **2. Port 80 Not Available:**
```bash
# Check if port 80 is in use
netstat -tlnp | grep :80

# Stop conflicting services temporarily
systemctl stop nginx apache2
```

#### **3. Certificate Generation Failed:**
```bash
# Check certbot logs
journalctl -u certbot

# Verify domain ownership
certbot certonly --standalone -d YOUR_DOMAIN --dry-run
```

#### **4. MTA Server Won't Start:**
```bash
# Check SSL certificate paths
ls -la /etc/letsencrypt/live/YOUR_DOMAIN/

# Check service logs
journalctl -u mta-server -f

# Verify certificate permissions
chmod 644 /etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem
chmod 600 /etc/letsencrypt/live/YOUR_DOMAIN/privkey.pem
```

## 📊 SSL Security Features

### **Certificate Features:**
- ✅ **2048-bit RSA** key strength
- ✅ **SHA-256** signature algorithm
- ✅ **Extended Validation** (EV) compatible
- ✅ **Perfect Forward Secrecy** (PFS)

### **Security Headers:**
- ✅ **HSTS** (HTTP Strict Transport Security)
- ✅ **CSP** (Content Security Policy)
- ✅ **X-Frame-Options**
- ✅ **X-Content-Type-Options**

## 🎯 Best Practices

### **1. Domain Management:**
- ✅ **Use dedicated subdomain** (mail.yourdomain.com)
- ✅ **Keep DNS records updated**
- ✅ **Monitor certificate expiration**

### **2. Security:**
- ✅ **Regular certificate renewal**
- ✅ **Monitor security logs**
- ✅ **Keep certbot updated**

### **3. Performance:**
- ✅ **Use port 465** for better compatibility
- ✅ **Monitor SSL handshake times**
- ✅ **Optimize certificate chain**

## 📈 Monitoring

### **SSL Certificate Monitoring:**
```bash
# Check certificate expiration
openssl x509 -in /etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem -noout -dates

# Monitor renewal logs
tail -f /var/log/letsencrypt/letsencrypt.log

# Check auto-renewal status
systemctl status certbot.timer
```

### **Dashboard Integration:**
The monitoring dashboard includes SSL certificate status:
```bash
/opt/go-mta/dashboard.sh
```

## 🎉 Success Indicators

After SSL setup, you should have:

- ✅ **Valid SSL certificates** for your domain
- ✅ **MTA server running** on ports 465 and 587
- ✅ **Auto-renewal configured** and working
- ✅ **Secure email delivery** with encryption
- ✅ **Compatible with all major email clients**

Your MTA relay is now ready for **secure, encrypted email delivery** with **professional SSL certificates**! 🔐
