y#!/bin/bash
#
# Raspberry Pi Zero W Bluetooth Audio Receiver Setup Script
# For use with Pirate Audio HAT
#
# Usage: curl -sSL https://raw.githubusercontent.com/YOUR_REPO/setup-bt-receiver.sh | bash
# Or: bash setup-bt-receiver.sh
#

set -e

echo "================================================"
echo "Bluetooth Audio Receiver Setup"
echo "For Raspberry Pi Zero W with Pirate Audio HAT"
echo "================================================"
echo ""

# Check if running as root
if [[ $EUID -eq 0 ]]; then
   echo "Please do not run this script as root/sudo"
   echo "Run it as: bash setup-bt-receiver.sh"
   exit 1
fi

# Update system
echo "[1/9] Updating system packages..."
sudo apt-get update
sudo apt-get upgrade -y

# Install Pirate Audio drivers
echo "[2/9] Installing Pirate Audio HAT drivers..."
if [ ! -f /usr/bin/speaker-test ]; then
    curl -sSL https://get.pimoroni.com/audio | bash -s -- -y
else
    echo "Audio drivers already installed, skipping..."
fi

# Install Bluetooth and audio packages
echo "[3/9] Installing Bluetooth and PulseAudio packages..."
sudo apt-get install -y \
    bluez \
    pulseaudio \
    pulseaudio-module-bluetooth \
    python3-pip \
    python3-dbus

# Add user to bluetooth group
echo "[4/9] Adding user to bluetooth group..."
sudo usermod -a -G bluetooth $USER

# Configure Bluetooth
echo "[5/9] Configuring Bluetooth..."
sudo tee -a /etc/bluetooth/main.conf > /dev/null <<EOF

[General]
Class = 0x41C
DiscoverableTimeout = 0
PairableTimeout = 0

[Policy]
AutoEnable=true
EOF

# Configure PulseAudio
echo "[6/9] Configuring PulseAudio..."
mkdir -p ~/.config/pulse

cat > ~/.config/pulse/client.conf <<EOF
autospawn = yes
daemon-binary = /usr/bin/pulseaudio
EOF

cat > ~/.config/pulse/default.pa <<EOF
#!/usr/bin/pulseaudio -nF

# Load audio drivers
.include /etc/pulse/default.pa

# Automatically switch to newly-connected devices
load-module module-switch-on-connect

# Set default sample rate and format for better quality
default-sample-format = s16le
default-sample-rate = 44100
alternate-sample-rate = 48000
EOF

# Configure PulseAudio system-wide for Bluetooth
echo "[7/9] Configuring system audio..."
sudo sed -i 's/#load-module module-switch-on-connect/load-module module-switch-on-connect/' /etc/pulse/default.pa

# Create Bluetooth auto-discovery script
echo "[8/9] Creating Bluetooth discovery service..."
sudo tee /usr/local/bin/bt-speaker-init.sh > /dev/null <<'EOF'
#!/bin/bash

# Wait for Bluetooth to be ready
sleep 5

# Unblock Bluetooth in case it's soft blocked
rfkill unblock bluetooth
sleep 2

# Set device name first
hciconfig hci0 name "BT-Audio-Receiver" 2>/dev/null || true

# Configure Bluetooth using dbus directly for persistent settings
bluetoothctl power on
bluetoothctl discoverable on
bluetoothctl pairable on
bluetoothctl agent NoInputNoOutput
bluetoothctl default-agent

echo "Bluetooth audio receiver is ready and discoverable!"

# Keep the script running to maintain the service
while true; do
    sleep 60
done
EOF

sudo chmod +x /usr/local/bin/bt-speaker-init.sh

# Create systemd service
sudo tee /etc/systemd/system/bt-audio-receiver.service > /dev/null <<'EOF'
[Unit]
Description=Bluetooth Audio Receiver
After=bluetooth.service sound.target pulseaudio.service
Requires=bluetooth.service

[Service]
Type=simple
User=root
ExecStartPre=/bin/sleep 3
ExecStart=/usr/local/bin/bt-speaker-init.sh
Restart=always
RestartSec=10
KillMode=process

[Install]
WantedBy=multi-user.target
EOF

# Enable and start PulseAudio
echo "[9/9] Enabling services..."
systemctl --user enable pulseaudio
pulseaudio --kill 2>/dev/null || true
pulseaudio --start

# Enable Bluetooth services
sudo systemctl enable bluetooth
sudo systemctl restart bluetooth
sudo systemctl enable bt-audio-receiver.service
sudo systemctl start bt-audio-receiver.service

echo ""
echo "================================================"
echo "✓ Setup Complete!"
echo "================================================"
echo ""
echo "Your Raspberry Pi is now configured as a Bluetooth audio receiver."
echo ""
echo "To connect:"
echo "1. Search for 'BT-Audio-Receiver' on your phone/device"
echo "2. Pair with it (no PIN required)"
echo "3. Play audio - it will output through the Pirate Audio HAT"
echo ""
echo "Useful commands:"
echo "  - Check Bluetooth status: sudo systemctl status bluetooth"
echo "  - Check receiver service: sudo systemctl status bt-audio-receiver"
echo "  - View paired devices: bluetoothctl devices"
echo "  - Make discoverable again: bluetoothctl discoverable on"
echo ""
echo "A reboot is recommended to ensure all changes take effect."
echo "Reboot now? (y/n)"
read -r response
if [[ "$response" =~ ^([yY][eE][sS]|[yY])$ ]]; then
    sudo reboot
else
    echo "Please reboot manually when ready: sudo reboot"
fi
EOF
