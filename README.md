# Rpi-SetWiFi-viaBluetooth

Configure WiFi on a headless Raspberry Pi via Bluetooth using your phone or tablet.

## Overview

This tool solves the problem of configuring WiFi on a Raspberry Pi when you don't have physical access to it (headless setup). 

- Connect to your Pi via Bluetooth
- View available WiFi networks
- Configure WiFi credentials wirelessly
- Verify connection status

## Quick Installation

1. Clone this repository:
```bash
git clone https://github.com/Idrimi/Rpi-SetWiFi-viaBluetooth.git
cd Rpi-SetWiFi-viaBluetooth
```

2. Update your Raspberry Pi:
```bash
sudo apt update && sudo apt upgrade -y && sudo reboot
```

3. Run the installer:
```bash
./install.sh
```

## How It Works

The installer sets up a systemd service that:
- Runs automatically on boot for 15 minutes
- Creates a Bluetooth Low Energy (BLE) service
- Handles WiFi configuration requests from the mobile app
- Works with both Network Manager (Bookworm+) and wpa_supplicant (older systems)

## Verification

Check if the service is running:
```bash
systemctl status btwifiset
```
Look for "Active: active (running)" - if not present, reboot the Pi.

## Compatibility

- **OS**: Raspberry Pi OS (Bullseye, Bookworm), Ubuntu, Armbian
- **Hardware**: Requires `hci0` (Bluetooth) and `wlan0` (WiFi) adapters
- **Networks**: Supports WPA/WPA2 networks with or without passwords

## Additional Resources

- [Detailed Documentation](https://bluepieapps.com/Set-wifi-via-bluetooth/BTBerryWifi-Overview/#sectionTop)
- [Manual Installation Guide](https://bluepieapps.com/Set-wifi-via-bluetooth/Installation-RaspberryPi-manual/#sectionTop)
- [SDM Integration](https://github.com/gitbls/sdm) for custom OS builds

## Premium Features

The BTBerryWifi app offers additional features for supporters:
- Bluetooth data encryption
- Pi access control with password protection  
- Network adapter information (MAC addresses, IP addresses)
- Detailed WiFi signal analysis
- Custom Pi information display

## Development

The `working/` directory contains the source Python files. The main `btwifiset.py` is a combined version of these files. To modify the code:

1. Edit files in the `working/` directory
2. Run `btwifi.py` (imports other modules)
3. Use `makeOneFile.sh` to combine into `btwifiset.py`

## License

See `LICENSE` file for details.
