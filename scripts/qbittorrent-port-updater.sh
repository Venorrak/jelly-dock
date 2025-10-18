#!/bin/bash

# qBittorrent Dynamic Port Updater
# This script continuously updates qBittorrent's listening port using natpmpc

set -e

# Configuration
# Load environment variables from .env file
if [ -f "/scripts/.env" ]; then
    source "/scripts/.env"
elif [ -f "/config/.env" ]; then
    source "/config/.env"
elif [ -f "/.env" ]; then
    source "/.env"
fi

# Set defaults if not provided in .env
QBITTORRENT_URL="${QBITTORRENT_URL:-http://localhost:8080}"
GATEWAY_IP="${GATEWAY_IP:-10.2.0.1}"
UPDATE_INTERVAL="${UPDATE_INTERVAL:-45}"
MAX_RETRIES="${MAX_RETRIES:-3}"
LOG_FILE="/var/log/qbit-port-updater.log"

# Validate required credentials
if [ -z "$QBITTORRENT_USERNAME" ] || [ -z "$QBITTORRENT_PASSWORD" ]; then
    echo "ERROR: QBITTORRENT_USERNAME and QBITTORRENT_PASSWORD must be set in .env file"
    exit 1
fi

# Logging function
log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

# Function to get qBittorrent session cookie
get_qbt_cookie() {
    local retries=0
    while [ $retries -lt $MAX_RETRIES ]; do
        # Try to login to qBittorrent with credentials from .env
        local response=$(curl -k -s -c /tmp/qbt_cookie.txt -d "username=${QBITTORRENT_USERNAME}&password=${QBITTORRENT_PASSWORD}" \
            "$QBITTORRENT_URL/api/v2/auth/login" 2>/dev/null || echo "FAILED")
        
        if [ "$response" = "Ok." ]; then
            log "Successfully authenticated with qBittorrent"
            return 0
        fi
        
        retries=$((retries + 1))
        log "Authentication attempt $retries failed, retrying in 5 seconds..."
        sleep 5
    done
    
    log "ERROR: Failed to authenticate with qBittorrent after $MAX_RETRIES attempts"
    return 1
}

# Function to extract port from natpmpc output
extract_port() {
    local output="$1"
    # Look for "Mapped public port XXXXX protocol" pattern
    echo "$output" | grep -oE "Mapped public port [0-9]+" | head -1 | grep -oE "[0-9]+"
}

# Function to set qBittorrent listening port
set_qbt_port() {
    local port="$1"
    
    if ! get_qbt_cookie; then
        return 1
    fi
    
    log "Setting qBittorrent listening port to $port"

    curl -k -s -b /tmp/qbt_cookie.txt -X POST \
        -d "json={\"random_port\": false}" \
        "$QBITTORRENT_URL/api/v2/app/setPreferences" 2>/dev/null || echo "FAILED"

    local response=$(curl -k -s -b /tmp/qbt_cookie.txt -X POST \
        -d "json={\"listen_port\": $port}" \
        "$QBITTORRENT_URL/api/v2/app/setPreferences" 2>/dev/null || echo "FAILED")
    
    if [ $? -eq 0 ]; then
        log "Successfully set qBittorrent port to $port"
        return 0
    else
        log "ERROR: Failed to set qBittorrent port to $port"
        return 1
    fi
}

# Function to get current qBittorrent listening port
get_current_qbt_port() {
    if ! get_qbt_cookie; then
        echo "0"
        return
    fi
    
    local prefs=$(curl -k -s -b /tmp/qbt_cookie.txt "$QBITTORRENT_URL/api/v2/app/preferences" 2>/dev/null)
    echo "$prefs" | grep -oE '"listen_port":[0-9]+' | grep -oE '[0-9]+' || echo "0"
}

# Wait for qBittorrent to be ready
wait_for_qbittorrent() {
    log "Waiting for qBittorrent to be ready..."
    local retries=0
    while [ $retries -lt 30 ]; do
        if curl -k -s "$QBITTORRENT_URL/api/v2/app/version" >/dev/null 2>&1; then
            log "qBittorrent is ready"
            return 0
        fi
        retries=$((retries + 1))
        sleep 5
    done
    log "ERROR: qBittorrent did not become ready in time"
    return 1
}

# Main execution
main() {
    log "Starting qBittorrent Dynamic Port Updater"
    
    # Wait for qBittorrent to be ready
    if ! wait_for_qbittorrent; then
        exit 1
    fi
    
    # Track the last known port to minimize API calls
    last_forwarded_port=""
    
    # Main loop
    while true; do
        log "Attempting to get forwarded port via natpmpc..."
        
        # Run natpmpc commands
        udp_output=$(natpmpc -a 1 0 udp 60 -g "$GATEWAY_IP" 2>&1)
        tcp_output=$(natpmpc -a 1 0 tcp 60 -g "$GATEWAY_IP" 2>&1)
        
        if [ $? -eq 0 ]; then
            # Extract port from output (try UDP first, then TCP)
            forwarded_port=$(extract_port "$udp_output")
            if [ -z "$forwarded_port" ]; then
                forwarded_port=$(extract_port "$tcp_output")
            fi
            
            if [ -n "$forwarded_port" ] && [ "$forwarded_port" -gt 0 ]; then
                # Always check current port and update if it doesn't match forwarded port
                current_port=$(get_current_qbt_port)
                
                if [ "$forwarded_port" != "$current_port" ]; then
                    log "Port mismatch: forwarded port is $forwarded_port, current port is $current_port"
                    if set_qbt_port "$forwarded_port"; then
                        log "Port update successful"
                        last_forwarded_port="$forwarded_port"
                    else
                        log "Port update failed"
                    fi
                else
                    # Only log if this is a new forwarded port or first time seeing this port
                    if [ "$forwarded_port" != "$last_forwarded_port" ]; then
                        log "Port already set correctly ($forwarded_port)"
                        last_forwarded_port="$forwarded_port"
                    else
                        log "Port unchanged and correct ($forwarded_port)"
                    fi
                fi
            else
                log "ERROR: Could not extract valid port from natpmpc output"
                log "UDP output: $udp_output"
                log "TCP output: $tcp_output"
            fi
        else
            log "ERROR: natpmpc command failed"
            log "UDP output: $udp_output"
            log "TCP output: $tcp_output"
            echo -e "ERROR with natpmpc command \a"
        fi
        
        log "Sleeping for $UPDATE_INTERVAL seconds..."
        sleep "$UPDATE_INTERVAL"
    done
}

# Handle signals gracefully
trap 'log "Received termination signal, shutting down..."; exit 0' SIGTERM SIGINT

# Start the main function
main "$@"
