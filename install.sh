#!/bin/bash

set -e

echo "🚀 Installing Go MTA Relay for Acelle Mail Integration"
echo "======================================================"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Configuration
GO_VERSION="1.24.4"
GO_TAR="go$GO_VERSION.linux-amd64.tar.gz"
GO_URL="https://go.dev/dl/$GO_TAR"
GO_INSTALL_DIR="/usr/local"
GO_PATH="/usr/local/go/bin"
MTA_DIR="/opt/go-mta"
QUEUE_DIR="/var/mailqueue"
USERS_FILE="/root/users.txt"
LOG_DIR="/var/log"

# SSL Configuration
DOMAIN=""
EMAIL=""
SSL_CERT="/etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem"
SSL_KEY="/etc/letsencrypt/live/YOUR_DOMAIN/privkey.pem"

# Check if running as root
if [[ $EUID -ne 0 ]]; then
   echo -e "${RED}❌ This script must be run as root${NC}"
   exit 1
fi

# Get domain and email for SSL
get_ssl_config() {
    echo -e "${YELLOW}[+] SSL Certificate Setup${NC}"
    echo -e "${YELLOW}Enter your domain (e.g., mail.yourdomain.com):${NC}"
    read -r DOMAIN
    
    echo -e "${YELLOW}Enter your email for Let's Encrypt notifications:${NC}"
    read -r EMAIL
    
    # Update SSL paths with actual domain
    SSL_CERT="/etc/letsencrypt/live/$DOMAIN/fullchain.pem"
    SSL_KEY="/etc/letsencrypt/live/$DOMAIN/privkey.pem"
    
    echo -e "${GREEN}Domain: $DOMAIN${NC}"
    echo -e "${GREEN}Email: $EMAIL${NC}"
    echo -e "${GREEN}SSL Cert: $SSL_CERT${NC}"
    echo -e "${GREEN}SSL Key: $SSL_KEY${NC}"
    echo ""
}

# Install Let's Encrypt SSL
install_ssl() {
    echo -e "${YELLOW}[+] Installing Let's Encrypt SSL...${NC}"
    
    # Install certbot
    if ! command -v certbot &> /dev/null; then
        echo -e "${YELLOW}[+] Installing certbot...${NC}"
        apt-get update
        apt-get install -y certbot
        echo -e "${GREEN}[+] Certbot installed${NC}"
    else
        echo -e "${GREEN}[+] Certbot already installed${NC}"
    fi
    
    # Check if domain resolves to this server
    echo -e "${YELLOW}[+] Checking domain resolution...${NC}"
    SERVER_IP=$(hostname -I | awk '{print $1}')
    DOMAIN_IP=$(dig +short "$DOMAIN")
    
    if [ "$DOMAIN_IP" = "$SERVER_IP" ]; then
        echo -e "${GREEN}[+] Domain $DOMAIN resolves to this server${NC}"
    else
        echo -e "${RED}[!] Warning: Domain $DOMAIN does not resolve to this server ($SERVER_IP)${NC}"
        echo -e "${YELLOW}[!] Please ensure your domain points to this server before continuing${NC}"
        read -p "Press Enter to continue anyway..."
    fi
    
    # Generate SSL certificate
    echo -e "${YELLOW}[+] Generating SSL certificate for $DOMAIN...${NC}"
    certbot certonly --standalone -d "$DOMAIN" --email "$EMAIL" --agree-tos --non-interactive
    
    if [ -f "$SSL_CERT" ] && [ -f "$SSL_KEY" ]; then
        echo -e "${GREEN}[+] SSL certificate generated successfully${NC}"
        
        # Set proper permissions
        chmod 644 "$SSL_CERT"
        chmod 600 "$SSL_KEY"
        
        # Create renewal hook
        echo -e "${YELLOW}[+] Setting up SSL renewal...${NC}"
        cat > /etc/letsencrypt/renewal-hooks/post/mta-restart.sh << 'EOF'
#!/bin/bash
systemctl restart mta-server
EOF
        chmod +x /etc/letsencrypt/renewal-hooks/post/mta-restart.sh
        
    else
        echo -e "${RED}[!] SSL certificate generation failed${NC}"
        echo -e "${YELLOW}[!] Please check your domain DNS settings and try again${NC}"
        exit 1
    fi
}

# Install Go from official source
install_go() {
    echo -e "${YELLOW}[+] Installing Go $GO_VERSION...${NC}"
    
    # Check if Go is already installed
    if command -v go &> /dev/null; then
        echo -e "${GREEN}[+] Go is already installed${NC}"
        return
    fi
    
    # Install dependencies
    apt-get update
    apt-get install -y wget curl git
    
    # Download and install Go
    cd /tmp
    wget "$GO_URL"
    tar -C "$GO_INSTALL_DIR" -xzf "$GO_TAR"
    
    # Add Go to PATH
    echo "export PATH=\$PATH:$GO_PATH" >> /etc/profile
    export PATH="$PATH:$GO_PATH"
    
    # Clean up
    rm -f "$GO_TAR"
    echo -e "${GREEN}[+] Go installed and PATH updated${NC}"
}

# Prepare directories and files
prepare_environment() {
    echo -e "${YELLOW}[+] Preparing environment...${NC}"
    
    # Create directories
    mkdir -p "$MTA_DIR"
    mkdir -p "$QUEUE_DIR"
    mkdir -p "$LOG_DIR"
    
    # Set up users file
    if [ ! -f "$USERS_FILE" ]; then
        echo "test:Test@1234" > "$USERS_FILE"
        chmod 600 "$USERS_FILE"
        echo -e "${GREEN}[+] Created users.txt with default credentials${NC}"
        echo -e "${YELLOW}[!] Please update $USERS_FILE with your credentials${NC}"
    else
        echo -e "${GREEN}[+] Users file already exists${NC}"
    fi
    
    # Set proper permissions
    chown -R root:root "$MTA_DIR"
    chmod 755 "$MTA_DIR"
    chmod 755 "$QUEUE_DIR"
}

# Copy and build MTA binaries
install_mta() {
    echo -e "${YELLOW}[+] Installing MTA binaries...${NC}"
    
    # Create source files directly in MTA directory
    cd "$MTA_DIR"
    
    # Create main.go
    cat > main.go << 'EOF'
// Package main provides an SMTP relay server for Acelle Mail integration
package main

import (
	"bufio"
	"crypto/tls"
	"fmt"
	"io"
	"log"
	"os"
	"strings"
	"time"

	smtp "github.com/emersion/go-smtp"
)

// Configuration constants
const (
	mailDir   = "/var/mailqueue"
	usersFile = "/root/users.txt"
	sslCert   = "/etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem"
	sslKey    = "/etc/letsencrypt/live/YOUR_DOMAIN/privkey.pem"
)

// Backend implements the SMTP server backend
type Backend struct{}

// Login authenticates users against the users file
func (bkd *Backend) Login(state *smtp.ConnectionState, username, password string) (smtp.Session, error) {
	if !isValidUser(username, password) {
		log.Printf("❌ AUTH FAILED for %s", username)
		return nil, smtp.ErrAuthRequired
	}
	log.Printf("✅ AUTH SUCCESS for %s", username)
	return &Session{}, nil
}

// AnonymousLogin is not allowed
func (bkd *Backend) AnonymousLogin(state *smtp.ConnectionState) (smtp.Session, error) {
	return nil, smtp.ErrAuthRequired
}

// Session represents an SMTP session
type Session struct {
	from string
	to   string
}

// Mail sets the sender address
func (s *Session) Mail(from string, opts smtp.MailOptions) error {
	s.from = strings.Trim(from, " <>")
	log.Printf("📧 MAIL FROM: %s", s.from)
	return nil
}

// Rcpt sets the recipient address
func (s *Session) Rcpt(to string) error {
	s.to = strings.Trim(to, " <>")
	log.Printf("📧 RCPT TO: %s", s.to)
	return nil
}

// Data processes the email content and saves it to the queue
func (s *Session) Data(r io.Reader) error {
	body, err := io.ReadAll(r)
	if err != nil {
		log.Printf("❌ Error reading email body: %v", err)
		return err
	}

	cleanFrom := strings.Trim(s.from, " <>")
	cleanTo := strings.Trim(s.to, " <>")

	// Create email filename with timestamp
	filename := fmt.Sprintf("mail-%d.eml", time.Now().UnixNano())
	filepath := fmt.Sprintf("%s/%s", mailDir, filename)

	log.Printf("📩 Saving email: From=%s To=%s", cleanFrom, cleanTo)

	// Ensure queue directory exists
	if err := os.MkdirAll(mailDir, 0755); err != nil {
		log.Printf("❌ Error creating queue directory: %v", err)
		return err
	}

	// Write email to queue
	if err := os.WriteFile(filepath, body, 0644); err != nil {
		log.Printf("❌ Error writing email to queue: %v", err)
		return err
	}

	log.Printf("✅ Email saved to queue: %s", filepath)
	return nil
}

// Reset clears the session state
func (s *Session) Reset() {
	s.from = ""
	s.to = ""
}

// Logout ends the session
func (s *Session) Logout() error {
	return nil
}

// isValidUser checks if the username/password combination is valid
func isValidUser(username, password string) bool {
	f, err := os.Open(usersFile)
	if err != nil {
		log.Printf("❌ Error reading users file: %v", err)
		return false
	}
	defer f.Close()

	scanner := bufio.NewScanner(f)
	for scanner.Scan() {
		line := strings.TrimSpace(scanner.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}

		parts := strings.SplitN(line, ":", 2)
		if len(parts) != 2 {
			continue
		}

		u, p := strings.TrimSpace(parts[0]), strings.TrimSpace(parts[1])
		if username == u && password == p {
			return true
		}
	}

	return false
}

// loadSSLCertificates loads SSL certificates for the server
func loadSSLCertificates() (*tls.Config, error) {
	// Check if Let's Encrypt certificates exist
	if _, err := os.Stat(sslCert); err == nil {
		if _, err := os.Stat(sslKey); err == nil {
			log.Printf("🔐 Loading Let's Encrypt SSL certificates")
			cert, err := tls.LoadX509KeyPair(sslCert, sslKey)
			if err != nil {
				return nil, fmt.Errorf("failed to load Let's Encrypt certificates: %v", err)
			}
			return &tls.Config{
				Certificates: []tls.Certificate{cert},
			}, nil
		}
	}

	// Fallback to default certificates
	log.Printf("⚠️  Let's Encrypt certificates not found, using default certificates")
	defaultCert := "/etc/ssl/certs/ssl-cert-snakeoil.pem"
	defaultKey := "/etc/ssl/private/ssl-cert-snakeoil.key"
	
	if _, err := os.Stat(defaultCert); err != nil {
		return nil, fmt.Errorf("default SSL certificate not found: %v", err)
	}
	if _, err := os.Stat(defaultKey); err != nil {
		return nil, fmt.Errorf("default SSL key not found: %v", err)
	}

	cert, err := tls.LoadX509KeyPair(defaultCert, defaultKey)
	if err != nil {
		return nil, fmt.Errorf("failed to load default certificates: %v", err)
	}

	return &tls.Config{
		Certificates: []tls.Certificate{cert},
	}, nil
}

// startServer starts the SMTP server on the specified port
func startServer(port string, tlsConfig *tls.Config) error {
	backend := &Backend{}
	server := smtp.NewServer(backend)

	server.Addr = "0.0.0.0:" + port
	server.Domain = "yourdomain.com"
	server.AuthDisabled = false
	server.AllowInsecureAuth = false
	server.TLSConfig = tlsConfig

	// Ensure queue directory exists
	if err := os.MkdirAll(mailDir, 0755); err != nil {
		return fmt.Errorf("failed to create queue directory: %v", err)
	}

	log.Printf("🚀 SMTP server starting on port %s", port)
	return server.ListenAndServe()
}

// main starts the SMTP server
func main() {
	// Load SSL certificates
	tlsConfig, err := loadSSLCertificates()
	if err != nil {
		log.Fatalf("❌ Failed to load SSL certificates: %v", err)
	}

	// Start server on port 465 (SMTPS)
	go func() {
		if err := startServer("465", tlsConfig); err != nil {
			log.Printf("❌ Server on port 465 failed: %v", err)
		}
	}()

	// Start server on port 587 (STARTTLS)
	if err := startServer("587", tlsConfig); err != nil {
		log.Fatalf("❌ Server on port 587 failed: %v", err)
	}
}
EOF

    # Create queue.go
    cat > queue.go << 'EOF'
// Package main provides the queue processor for the Go MTA relay
package main

import (
	"bufio"
	"fmt"
	"log"
	"net"
	"net/smtp"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

// DNSCache provides caching for MX records
type DNSCache struct {
	mxRecords  map[string][]*net.MX
	lastUpdate map[string]time.Time
	mutex      sync.RWMutex
}

var dnsCacheInstance = &DNSCache{
	mxRecords:  make(map[string][]*net.MX),
	lastUpdate: make(map[string]time.Time),
}

// getMX retrieves MX records with caching
func (dc *DNSCache) getMX(domain string) ([]*net.MX, error) {
	dc.mutex.RLock()
	if records, exists := dc.mxRecords[domain]; exists {
		if time.Since(dc.lastUpdate[domain]) < GlobalConfig.DNSCacheTTL {
			dc.mutex.RUnlock()
			return records, nil
		}
	}
	dc.mutex.RUnlock()

	// Cache miss, do DNS lookup
	records, err := net.LookupMX(domain)
	if err != nil {
		return nil, err
	}

	dc.mutex.Lock()
	dc.mxRecords[domain] = records
	dc.lastUpdate[domain] = time.Now()
	dc.mutex.Unlock()

	return records, nil
}

// ConnectionPool manages SMTP connections
type ConnectionPool struct {
	connections map[string][]*smtp.Client
	mutex       sync.RWMutex
}

var connPoolInstance = &ConnectionPool{
	connections: make(map[string][]*smtp.Client),
}

// getConnection gets a connection from the pool or creates a new one
func (cp *ConnectionPool) getConnection(host string) (*smtp.Client, error) {
	cp.mutex.Lock()
	defer cp.mutex.Unlock()

	if connections, exists := cp.connections[host]; exists && len(connections) > 0 {
		client := connections[len(connections)-1]
		cp.connections[host] = connections[:len(connections)-1]
		return client, nil
	}

	// Create new connection
	conn, err := net.DialTimeout("tcp", host+":25", GlobalConfig.ConnectionTimeout)
	if err != nil {
		return nil, err
	}

	client, err := smtp.NewClient(conn, host)
	if err != nil {
		conn.Close()
		return nil, err
	}

	return client, nil
}

// returnConnection returns a connection to the pool
func (cp *ConnectionPool) returnConnection(host string, client *smtp.Client) {
	cp.mutex.Lock()
	defer cp.mutex.Unlock()

	if len(cp.connections[host]) < GlobalConfig.MaxConnsPerHost {
		cp.connections[host] = append(cp.connections[host], client)
	} else {
		client.Close()
	}
}

// RateLimiter manages sending rates per domain
type RateLimiter struct {
	lastSent map[string]time.Time
	mutex    sync.RWMutex
}

var rateLimiterInstance = &RateLimiter{
	lastSent: make(map[string]time.Time),
}

// canSend checks if we can send to a domain based on rate limits
func (rl *RateLimiter) canSend(domain string) bool {
	rl.mutex.Lock()
	defer rl.mutex.Unlock()

	last, exists := rl.lastSent[domain]
	if !exists {
		rl.lastSent[domain] = time.Now()
		return true
	}

	if time.Since(last) < time.Second/time.Duration(GlobalConfig.RateLimitPerDomain) {
		return false
	}

	rl.lastSent[domain] = time.Now()
	return true
}

// sendRawMailOptimized sends an email with connection pooling and rate limiting
func sendRawMailOptimized(from, to, subject, body string) error {
	// Extract domain from recipient
	parts := strings.Split(to, "@")
	if len(parts) != 2 {
		return fmt.Errorf("invalid email address: %s", to)
	}
	domain := parts[1]

	// Check rate limits
	if !rateLimiterInstance.canSend(domain) {
		return fmt.Errorf("rate limit exceeded for domain: %s", domain)
	}

	// Get MX records
	mxRecords, err := dnsCacheInstance.getMX(domain)
	if err != nil {
		return fmt.Errorf("failed to get MX records for %s: %v", domain, err)
	}

	if len(mxRecords) == 0 {
		return fmt.Errorf("no MX records found for domain: %s", domain)
	}

	// Sort by priority
	sort.Slice(mxRecords, func(i, j int) bool {
		return mxRecords[i].Pref < mxRecords[j].Pref
	})

	// Try each MX server
	for _, mx := range mxRecords {
		host := strings.TrimSuffix(mx.Host, ".")

		// Get connection from pool
		client, err := connPoolInstance.getConnection(host)
		if err != nil {
			log.Printf("❌ Failed to connect to %s: %v", host, err)
			continue
		}

		// Send email
		err = client.Mail(from)
		if err != nil {
			log.Printf("❌ MAIL FROM failed: %v", err)
			client.Close()
			continue
		}

		err = client.Rcpt(to)
		if err != nil {
			log.Printf("❌ RCPT TO failed: %v", err)
			client.Close()
			continue
		}

		// Send data
		w, err := client.Data()
		if err != nil {
			log.Printf("❌ DATA command failed: %v", err)
			client.Close()
			continue
		}

		emailContent := fmt.Sprintf("From: %s\r\nTo: %s\r\nSubject: %s\r\n\r\n%s", from, to, subject, body)
		_, err = w.Write([]byte(emailContent))
		if err != nil {
			log.Printf("❌ Failed to write email content: %v", err)
			w.Close()
			client.Close()
			continue
		}

		err = w.Close()
		if err != nil {
			log.Printf("❌ Failed to close email data: %v", err)
			client.Close()
			continue
		}

		// Return connection to pool
		connPoolInstance.returnConnection(host, client)
		log.Printf("✅ Email sent successfully to %s via %s", to, host)
		return nil
	}

	return fmt.Errorf("failed to send email to %s after trying all MX servers", to)
}

// sendRawMail is a wrapper for compatibility
func sendRawMail(from, to, subject, body string) error {
	return sendRawMailOptimized(from, to, subject, body)
}

// processEmailFile processes a single email file
func processEmailFile(filepath string) error {
	file, err := os.Open(filepath)
	if err != nil {
		return fmt.Errorf("failed to open email file: %v", err)
	}
	defer file.Close()

	scanner := bufio.NewScanner(file)
	var lines []string
	for scanner.Scan() {
		lines = append(lines, scanner.Text())
	}

	if err := scanner.Err(); err != nil {
		return fmt.Errorf("error reading email file: %v", err)
	}

	// Parse email headers to extract From, To, Subject
	var from, to, subject string
	for _, line := range lines {
		if strings.HasPrefix(line, "From: ") {
			from = strings.TrimPrefix(line, "From: ")
		} else if strings.HasPrefix(line, "To: ") {
			to = strings.TrimPrefix(line, "To: ")
		} else if strings.HasPrefix(line, "Subject: ") {
			subject = strings.TrimPrefix(line, "Subject: ")
		}
	}

	if from == "" || to == "" {
		return fmt.Errorf("missing From or To headers in email file")
	}

	// Extract email body (everything after first empty line)
	bodyStart := -1
	for i, line := range lines {
		if line == "" {
			bodyStart = i + 1
			break
		}
	}

	var body string
	if bodyStart >= 0 && bodyStart < len(lines) {
		body = strings.Join(lines[bodyStart:], "\n")
	}

	// Send email
	err = sendRawMail(from, to, subject, body)
	if err != nil {
		return fmt.Errorf("failed to send email: %v", err)
	}

	// Remove the processed file
	err = os.Remove(filepath)
	if err != nil {
		log.Printf("⚠️  Warning: failed to remove processed email file %s: %v", filepath, err)
	}

	return nil
}

// main starts the queue processor
func main() {
	// Load configuration
	GlobalConfig = DefaultConfig()
	if err := LoadConfig(); err != nil {
		log.Printf("⚠️  Using default configuration: %v", err)
	}

	// Start monitoring
	startMonitoring()

	// Generate test emails if requested
	if len(os.Args) > 1 && os.Args[1] == "generate" {
		generateTestEmails()
		return
	}

	log.Printf("🚀 Queue processor starting with %d workers", GlobalConfig.NumWorkers)

	// Create worker pool
	var wg sync.WaitGroup
	for i := 0; i < GlobalConfig.NumWorkers; i++ {
		wg.Add(1)
		go func(workerID int) {
			defer wg.Done()
			log.Printf("👷 Worker %d started", workerID)

			for {
				// Look for email files
				files, err := filepath.Glob(filepath.Join(GlobalConfig.QueueDir, "mail-*.eml"))
				if err != nil {
					log.Printf("❌ Error scanning queue directory: %v", err)
					time.Sleep(5 * time.Second)
					continue
				}

				if len(files) == 0 {
					time.Sleep(1 * time.Second)
					continue
				}

				// Process the first file
				filepath := files[0]
				log.Printf("📧 Worker %d processing: %s", workerID, filepath)

				err = processEmailFile(filepath)
				if err != nil {
					log.Printf("❌ Worker %d failed to process %s: %v", workerID, filepath, err)
					monitorEmailProcessing(false)
					
					// Move to failed directory or retry later
					failedDir := filepath.Join(GlobalConfig.QueueDir, "failed")
					os.MkdirAll(failedDir, 0755)
					
					// Rename file to failed directory
					filename := filepath.Base(filepath)
					failedPath := filepath.Join(failedDir, filename)
					os.Rename(filepath, failedPath)
					
					time.Sleep(5 * time.Second)
				} else {
					log.Printf("✅ Worker %d successfully processed: %s", workerID, filepath)
					monitorEmailProcessing(true)
				}
			}
		}(i)
	}

	wg.Wait()
}
EOF

    # Create config.go
    cat > config.go << 'EOF'
// Package main provides configuration management for the Go MTA relay
package main

import (
	"encoding/json"
	"log"
	"os"
	"time"
)

// Config holds the application configuration
type Config struct {
	QueueDir           string        `json:"queue_dir"`
	NumWorkers         int           `json:"num_workers"`
	MaxConnsPerHost    int           `json:"max_conns_per_host"`
	RateLimitPerDomain int           `json:"rate_limit_per_domain"`
	DNSCacheTTL        time.Duration `json:"dns_cache_ttl"`
	ConnectionTimeout   time.Duration `json:"connection_timeout"`
	ReadTimeout        time.Duration `json:"read_timeout"`
	WriteTimeout       time.Duration `json:"write_timeout"`
	RetryAttempts      int           `json:"retry_attempts"`
	RetryDelay         time.Duration `json:"retry_delay"`
}

// DefaultConfig returns the default configuration optimized for Acelle Mail + 50 emails/sec
func DefaultConfig() *Config {
	return &Config{
		QueueDir:           "/var/mailqueue",
		NumWorkers:         50,                    // 50 workers for 50 emails/sec
		MaxConnsPerHost:    5,                     // 5 connections per domain
		RateLimitPerDomain: 10,                    // 10 emails/sec per domain
		DNSCacheTTL:        5 * time.Minute,       // 5 minutes DNS cache
		ConnectionTimeout:   30 * time.Second,     // 30 seconds connection timeout
		ReadTimeout:        30 * time.Second,      // 30 seconds read timeout
		WriteTimeout:       30 * time.Second,      // 30 seconds write timeout
		RetryAttempts:      3,                     // 3 retry attempts
		RetryDelay:         5 * time.Second,       // 5 seconds between retries
	}
}

// LoadConfig loads configuration from file or creates default
func LoadConfig() error {
	configFile := "/opt/go-mta/config.json"
	
	// Try to load existing config
	if _, err := os.Stat(configFile); err == nil {
		data, err := os.ReadFile(configFile)
		if err != nil {
			return err
		}

		err = json.Unmarshal(data, GlobalConfig)
		if err != nil {
			return err
		}

		log.Printf("📋 Configuration loaded from %s", configFile)
		return nil
	}

	// Create default config file
	err := SaveConfig()
	if err != nil {
		return err
	}

	log.Printf("📋 Created default configuration at %s", configFile)
	return nil
}

// SaveConfig saves the current configuration to file
func SaveConfig() error {
	configFile := "/opt/go-mta/config.json"
	
	data, err := json.MarshalIndent(GlobalConfig, "", "  ")
	if err != nil {
		return err
	}

	err = os.WriteFile(configFile, data, 0644)
	if err != nil {
		return err
	}

	return nil
}

func init() {
	GlobalConfig = DefaultConfig()
}
EOF

    # Create monitor.go
    cat > monitor.go << 'EOF'
// Package main provides performance monitoring for the Go MTA relay
package main

import (
	"log"
	"sync"
	"time"
)

// PerformanceMonitor tracks email processing statistics
type PerformanceMonitor struct {
	emailsSent   int64
	emailsFailed int64
	startTime    time.Time
	mutex        sync.RWMutex
}

var monitor = &PerformanceMonitor{
	startTime: time.Now(),
}

// recordSuccess records a successful email delivery
func (pm *PerformanceMonitor) recordSuccess() {
	pm.mutex.Lock()
	defer pm.mutex.Unlock()
	pm.emailsSent++
}

// recordFailure records a failed email delivery
func (pm *PerformanceMonitor) recordFailure() {
	pm.mutex.Lock()
	defer pm.mutex.Unlock()
	pm.emailsFailed++
}

// getStats returns current performance statistics
func (pm *PerformanceMonitor) getStats() (int64, int64, time.Duration) {
	pm.mutex.RLock()
	defer pm.mutex.RUnlock()
	
	uptime := time.Since(pm.startTime)
	return pm.emailsSent, pm.emailsFailed, uptime
}

// printStats prints current performance statistics
func (pm *PerformanceMonitor) printStats() {
	sent, failed, uptime := pm.getStats()
	
	// Calculate current rate (emails per second)
	var currentRate float64
	if uptime.Seconds() > 0 {
		currentRate = float64(sent) / uptime.Seconds()
	}
	
	// Calculate queue size
	queueSize := 0
	files, _ := filepath.Glob(filepath.Join(GlobalConfig.QueueDir, "mail-*.eml"))
	if files != nil {
		queueSize = len(files)
	}
	
	log.Printf("📊 PERFORMANCE STATS - Uptime: %v, Sent: %d, Failed: %d, Rate: %.2f/sec, Queue: %d", 
		uptime.Round(time.Second), sent, failed, currentRate, queueSize)
}

// startMonitoring starts the monitoring goroutine
func startMonitoring() {
	go func() {
		ticker := time.NewTicker(10 * time.Second)
		defer ticker.Stop()
		
		for {
			select {
			case <-ticker.C:
				monitor.printStats()
			}
		}
	}()
}

// monitorEmailProcessing is a helper to record success/failure
func monitorEmailProcessing(success bool) {
	if success {
		monitor.recordSuccess()
	} else {
		monitor.recordFailure()
	}
}

// filepath functions for compatibility
func filepathJoin(elem ...string) string {
	return filepath.Join(elem...)
}

func filepathBase(path string) string {
	return filepath.Base(path)
}
EOF

    # Create test_generator.go
    cat > test_generator.go << 'EOF'
// Package main provides test email generation for the Go MTA relay
package main

import (
	"fmt"
	"log"
	"os"
	"path/filepath"
	"strconv"
	"time"
)

// TestEmailGenerator creates test email files
type TestEmailGenerator struct {
	queueDir string
}

// NewTestEmailGenerator creates a new test email generator
func NewTestEmailGenerator(queueDir string) *TestEmailGenerator {
	return &TestEmailGenerator{
		queueDir: queueDir,
	}
}

// generateTestEmail creates a single test email file
func (teg *TestEmailGenerator) generateTestEmail(index int) error {
	from := fmt.Sprintf("test%d@example.com", index)
	to := fmt.Sprintf("recipient%d@example.com", index)
	subject := fmt.Sprintf("Test Email %d", index)
	body := fmt.Sprintf("This is test email number %d sent at %s", index, time.Now().Format(time.RFC3339))
	
	emailContent := fmt.Sprintf("From: %s\r\nTo: %s\r\nSubject: %s\r\n\r\n%s", from, to, subject, body)
	
	filename := fmt.Sprintf("mail-%d.eml", time.Now().UnixNano())
	filepath := filepath.Join(teg.queueDir, filename)
	
	err := os.WriteFile(filepath, []byte(emailContent), 0644)
	if err != nil {
		return fmt.Errorf("failed to write test email: %v", err)
	}
	
	return nil
}

// generateBatch creates multiple test emails
func (teg *TestEmailGenerator) generateBatch(count int) error {
	log.Printf("📧 Generating %d test emails...", count)
	
	for i := 0; i < count; i++ {
		err := teg.generateTestEmail(i)
		if err != nil {
			return fmt.Errorf("failed to generate test email %d: %v", i, err)
		}
		
		// Small delay to avoid overwhelming the system
		time.Sleep(10 * time.Millisecond)
	}
	
	log.Printf("✅ Generated %d test emails successfully", count)
	return nil
}

// generateTestEmails handles command-line test generation
func generateTestEmails() {
	if len(os.Args) < 3 {
		log.Printf("Usage: %s generate <count>", os.Args[0])
		return
	}
	
	count, err := strconv.Atoi(os.Args[2])
	if err != nil {
		log.Printf("❌ Invalid count: %s", os.Args[2])
		return
	}
	
	if count <= 0 {
		log.Printf("❌ Count must be positive")
		return
	}
	
	generator := NewTestEmailGenerator(GlobalConfig.QueueDir)
	err = generator.generateBatch(count)
	if err != nil {
		log.Printf("❌ Failed to generate test emails: %v", err)
		return
	}
}
EOF

    # Initialize Go module
    if [ ! -f "go.mod" ]; then
        "$GO_PATH/go" mod init go-mta
        "$GO_PATH/go" get github.com/emersion/go-smtp@v0.15.0
    fi

    # Build binaries
    echo -e "${YELLOW}[+] Building MTA server...${NC}"
    "$GO_PATH/go" build -o mta-server main.go

    echo -e "${YELLOW}[+] Building MTA queue processor...${NC}"
    "$GO_PATH/go" build -o mta-queue queue.go config.go monitor.go test_generator.go

    # Make executable
    chmod +x mta-server mta-queue

    echo -e "${GREEN}[+] MTA binaries built successfully${NC}"
}

# Create systemd services
create_services() {
    echo -e "${YELLOW}[+] Creating systemd services...${NC}"
    
    # MTA Server service
    cat > /etc/systemd/system/mta-server.service << EOF
[Unit]
Description=Go MTA Relay Server for Acelle Mail
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$MTA_DIR
ExecStart=$MTA_DIR/mta-server
Restart=always
RestartSec=5
StandardOutput=append:$LOG_DIR/mta-server.log
StandardError=append:$LOG_DIR/mta-server.err

[Install]
WantedBy=multi-user.target
EOF

    # MTA Queue service
    cat > /etc/systemd/system/mta-queue.service << EOF
[Unit]
Description=Go MTA Queue Processor for Acelle Mail
After=network.target

[Service]
Type=simple
User=root
WorkingDirectory=$MTA_DIR
ExecStart=$MTA_DIR/mta-queue
Restart=always
RestartSec=5
StandardOutput=append:$LOG_DIR/mta-queue.log
StandardError=append:$LOG_DIR/mta-queue.err

[Install]
WantedBy=multi-user.target
EOF

    # Reload systemd and enable services
    systemctl daemon-reload
    systemctl enable mta-server.service
    systemctl enable mta-queue.service
    
    echo -e "${GREEN}[+] Systemd services created and enabled${NC}"
}

# Configure firewall
configure_firewall() {
    echo -e "${YELLOW}[+] Configuring firewall...${NC}"
    
    # Check if ufw is available
    if command -v ufw &> /dev/null; then
        ufw allow 465/tcp
        ufw allow 587/tcp
        echo -e "${GREEN}[+] Ports 465 and 587 opened in UFW${NC}"
    else
        echo -e "${YELLOW}[!] UFW not found, please manually open ports 465 and 587${NC}"
    fi
    
    # Check if iptables is available
    if command -v iptables &> /dev/null; then
        iptables -A INPUT -p tcp --dport 465 -j ACCEPT
        iptables -A INPUT -p tcp --dport 587 -j ACCEPT
        echo -e "${GREEN}[+] Ports 465 and 587 opened in iptables${NC}"
    fi
}

# Create monitoring dashboard
create_dashboard() {
    echo -e "${YELLOW}[+] Creating monitoring dashboard...${NC}"
    
    cat > "$MTA_DIR/dashboard.sh" << 'EOF'
#!/bin/bash
echo "=== Acelle Mail MTA Relay Status ==="
echo "Server Status: $(systemctl is-active mta-server)"
echo "Queue Status: $(systemctl is-active mta-queue)"
echo "Queue Size: $(ls /var/mailqueue/mail-*.eml 2>/dev/null | wc -l)"
echo ""
echo "Recent Deliveries:"
grep "Delivered and removed" /var/log/mta-queue.log 2>/dev/null | tail -3
echo ""
echo "Recent Errors:"
grep "Failed to process" /var/log/mta-queue.log 2>/dev/null | tail -3
echo ""
echo "Performance Stats:"
grep "📊 PERFORMANCE STATS" /var/log/mta-queue.log 2>/dev/null | tail -1
echo ""
echo "SSL Certificate Status:"
if [ -f "/etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem" ]; then
    echo "✅ SSL Certificate: Valid"
    openssl x509 -in /etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem -noout -dates | head -1
else
    echo "❌ SSL Certificate: Not found"
fi
EOF

    chmod +x "$MTA_DIR/dashboard.sh"
    echo -e "${GREEN}[+] Monitoring dashboard created${NC}"
}

# Start services
start_services() {
    echo -e "${YELLOW}[+] Starting services...${NC}"
    
    systemctl start mta-server.service
    systemctl start mta-queue.service
    
    # Wait a moment for services to start
    sleep 3
    
    # Check service status
    if systemctl is-active --quiet mta-server; then
        echo -e "${GREEN}[+] MTA Server is running${NC}"
    else
        echo -e "${RED}[!] MTA Server failed to start${NC}"
        systemctl status mta-server
    fi
    
    if systemctl is-active --quiet mta-queue; then
        echo -e "${GREEN}[+] MTA Queue is running${NC}"
    else
        echo -e "${RED}[!] MTA Queue failed to start${NC}"
        systemctl status mta-queue
    fi
}

# Display final information
display_info() {
    echo -e "${GREEN}"
    echo "🎉 Installation Complete!"
    echo "========================"
    echo ""
    echo "📋 Acelle Mail Configuration:"
    echo "   SMTP Host: $DOMAIN"
    echo "   SMTP Port: 465 (SSL) or 587 (STARTTLS)"
    echo "   SMTP Username: test"
    echo "   SMTP Password: Test@1234"
    echo "   Encryption: SSL/TLS"
    echo "   Authentication: Required"
    echo ""
    echo "🔐 SSL Certificate:"
    echo "   Certificate: $SSL_CERT"
    echo "   Private Key: $SSL_KEY"
    echo "   Auto-renewal: Enabled"
    echo ""
    echo "📊 Monitoring Commands:"
    echo "   Status: systemctl status mta-server mta-queue"
    echo "   Logs: tail -f /var/log/mta-server.log"
    echo "   Queue: tail -f /var/log/mta-queue.log"
    echo "   Dashboard: $MTA_DIR/dashboard.sh"
    echo ""
    echo "🔧 Management Commands:"
    echo "   Restart: systemctl restart mta-server mta-queue"
    echo "   Stop: systemctl stop mta-server mta-queue"
    echo "   Start: systemctl start mta-server mta-queue"
    echo ""
    echo "🎯 Performance Target: 50 emails/second"
    echo "📁 Queue Directory: $QUEUE_DIR"
    echo "📄 Log Files: $LOG_DIR/mta-*.log"
    echo ""
    echo "⚠️  Important: Update $USERS_FILE with your credentials"
    echo ""
    echo "📚 Documentation:"
    echo "   - README.md - Main documentation"
    echo "   - PERFORMANCE_GUIDE.md - Performance optimization guide"
    echo "   - DNS_SETUP.md - DNS configuration guide"
    echo ""
    echo -e "${NC}"
}

# Main installation process
main() {
    echo -e "${BLUE}Starting installation...${NC}"
    
    get_ssl_config
    install_ssl
    install_go
    prepare_environment
    install_mta
    create_services
    configure_firewall
    create_dashboard
    start_services
    
    # Update SSL paths with actual domain
    echo -e "${YELLOW}[+] Updating SSL certificate paths...${NC}"
    sed -i "s|sslCert   = \"/etc/letsencrypt/live/YOUR_DOMAIN/fullchain.pem\"|sslCert   = \"/etc/letsencrypt/live/$DOMAIN/fullchain.pem\"|g" "$MTA_DIR/main.go"
    sed -i "s|sslKey    = \"/etc/letsencrypt/live/YOUR_DOMAIN/privkey.pem\"|sslKey    = \"/etc/letsencrypt/live/$DOMAIN/privkey.pem\"|g" "$MTA_DIR/main.go"
    
    # Rebuild MTA server with updated SSL paths
    echo -e "${YELLOW}[+] Rebuilding MTA server with SSL certificates...${NC}"
    cd "$MTA_DIR"
    "$GO_PATH/go" build -o mta-server main.go
    
    # Restart services
    systemctl restart mta-server.service
    systemctl restart mta-queue.service
    
    display_info
    
    echo -e "${GREEN}✅ Installation completed successfully!${NC}"
}

# Run main function
main
