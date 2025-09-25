#!/bin/bash
#
# BTWifiSet Service Installer
# Installs and configures the BTWifiSet service for Raspberry Pi WiFi configuration via Bluetooth
#

set -e  # Exit on any error

# ============================================================================
# Utility Functions
# ============================================================================

# Exit with error message
exit_with_error() {
    echo -e "ERROR: $1" >&2
    exit 1
}

# Ask yes/no question
ask_yes_no() {
    local prompt="$1"
    local answer
    echo -n "$prompt [y/N]? "
    read answer < /dev/tty
    case "$answer" in
        y*|Y*) return 0 ;;
        *) return 1 ;;
    esac
}

# Ask for input with default value
ask_with_default() {
    local prompt="$1"
    local var_name="$2"
    local default_value="$3"
    local user_input
    
    echo -n "$prompt [Default: $default_value]: "
    read user_input < /dev/tty
    
    # Use default if user didn't provide input
    if [ -z "$user_input" ]; then
        user_input="$default_value"
    fi
    
    # Set the variable dynamically
    eval "${var_name}=\"${user_input}\""
}

# Get and validate WiFi country code
get_country_code() {
    local current_country=""
    
    # Try to get existing country code from wpa_supplicant.conf
    if [ -f "$WPA_SUPPLICANT_CONF" ]; then
        if $SUDO grep -q "country=" "$WPA_SUPPLICANT_CONF" >/dev/null 2>&1; then
            current_country=$($SUDO grep "country=" "$WPA_SUPPLICANT_CONF" | cut -d'=' -f2)
        fi
    fi
    
    # Default to US if no country found
    if [ -z "$current_country" ]; then
        current_country="US"
    fi
    
    # Loop until valid country code is provided
    while true; do
        echo "> BTWifiSet needs your WiFi country code"
        ask_with_default "Enter your country code" country "$current_country"
        
        # Convert to uppercase and limit to 2 characters
        country=${country:0:2}
        country=${country^^}
        
        # Validate country code exists in ISO3166 table
        if ! grep -q "^$country" /usr/share/zoneinfo/iso3166.tab; then
            echo "WARNING: '$country' is not a recognized country code in /usr/share/zoneinfo/iso3166.tab"
        else
            break
        fi
    done
}

# ============================================================================
# Package Management Functions
# ============================================================================

# Check if an apt package exists in repositories
package_exists() {
    local package_name="$1"
    [ "$($SUDO apt-cache showpkg "$package_name" 2>/dev/null)" != "" ]
}

# Check if a package is installed via apt
is_package_installed() {
    local package_name="$1"
    local install_info
    
    install_info=$($SUDO apt-cache policy "$package_name" | grep "Installed:" 2>/dev/null)
    
    if [ -z "$install_info" ]; then
        return 1
    else
        [[ "$install_info" =~ "(none)" ]] && return 1 || return 0
    fi
}

# Get package version from apt (installed or candidate)
get_apt_version() {
    local package_name="$1"
    local version_type="$2"  # 'installed' or 'candidate'
    local search_string
    
    case "$version_type" in
        installed) search_string="Installed:" ;;
        candidate) search_string="Candidate:" ;;
    esac
    
    while IFS= read -r line; do
        if [[ "$line" =~ $search_string ]] && [[ ! "$line" =~ "(none)" ]]; then
            local version="${line#*: }"
            echo "$version"
            return
        fi
    done < <($SUDO apt policy "$package_name" 2>/dev/null)
    
    echo ""
}

# Get package version from pip3
get_pip_version() {
    local package_name="$1"
    
    if [ -z "$(command -v pip3)" ]; then
        echo ""
        return
    fi
    
    $SUDO pip3 list 2>/dev/null | grep "$package_name" | awk '{print $2}'
}

# Install package via pip3 in virtual environment
install_via_pip() {
    local package_name="$1"
    local venv_pip3="$2"
    
    echo "> Installing '$package_name' in BTWifiSet venv via pip3"
    
    if ! $SUDO "$venv_pip3" install --ignore-installed "$package_name"; then
        exit_with_error "Failed to install '$package_name' via pip3"
    fi
}

# ============================================================================
# Main Installation Script
# ============================================================================

# Configuration variables
if [ $EUID -eq 0 ]; then
    SUDO=""
else
    SUDO="sudo"
fi

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_INSTALL_DIR="/usr/local/btwifiset"
WPA_SUPPLICANT_CONF="/etc/wpa_supplicant/wpa_supplicant.conf"

echo "
===============================================
BTWifiSet Installer
Configure WiFi via Bluetooth on Raspberry Pi
===============================================
"

# Get installation directory from user
echo "> Configuring BTWifiSet installation location"
ask_with_default "BTWifiSet install directory" btwifiset_dir "$DEFAULT_INSTALL_DIR"
$SUDO mkdir -p "$btwifiset_dir"

# Set up Bluetooth encryption password
crypto_file="$btwifiset_dir/crypto"
default_password=$(hostname)

if [[ ! -f "$crypto_file" ]] || [[ ! -s "$crypto_file" ]]; then
    echo "> Configuring Bluetooth encryption"
    $SUDO rm -f "$crypto_file"
    ask_with_default "Bluetooth password (encryption key)" bluetooth_password "$default_password"
    echo "$bluetooth_password" | $SUDO tee "$crypto_file" > /dev/null
fi

# Get WiFi country code
country=""
get_country_code

# Copy BTWifiSet files from local repository
echo "> Copying BTWifiSet files to $btwifiset_dir"
files_to_copy=("btwifiset.py" "btpassword.py" "passwordREADME.txt")

for file in "${files_to_copy[@]}"; do
    source_file="$SCRIPT_DIR/$file"
    
    if [ ! -f "$source_file" ]; then
        exit_with_error "Required file '$file' not found in repository"
    fi
    
    echo "  - Copying $file"
    if ! $SUDO cp "$source_file" "$btwifiset_dir/$file"; then
        exit_with_error "Failed to copy $file to $btwifiset_dir"
    fi
    
    # Set appropriate permissions
    if [[ "$file" =~ \.txt$ ]]; then
        $SUDO chmod 644 "$btwifiset_dir/$file"
    else
        $SUDO chmod 755 "$btwifiset_dir/$file"
    fi
done

# Configure wpa_supplicant.conf
echo "> Configuring wpa_supplicant.conf"

if [ -f "$WPA_SUPPLICANT_CONF" ]; then
    # Update existing file
    if ! $SUDO grep -q "update_config=1" "$WPA_SUPPLICANT_CONF" >/dev/null 2>&1; then
        echo "  - Adding 'update_config=1' to $WPA_SUPPLICANT_CONF"
        $SUDO sed -i "1 a update_config=1" "$WPA_SUPPLICANT_CONF"
    fi
    
    if ! $SUDO grep -q "country=" "$WPA_SUPPLICANT_CONF" >/dev/null 2>&1; then
        echo "  - Adding 'country=$country' to $WPA_SUPPLICANT_CONF"
        $SUDO sed -i "1 a country=$country" "$WPA_SUPPLICANT_CONF"
    fi
else
    # Create new file
    echo "  - Creating new $WPA_SUPPLICANT_CONF"
    $SUDO tee "$WPA_SUPPLICANT_CONF" > /dev/null <<EOF
ctrl_interface=DIR=/var/run/wpa_supplicant GROUP=netdev
country=$country
update_config=1
EOF
fi


# ============================================================================
# Python Dependencies Setup
# ============================================================================

# Get Python version information
python_version=$(python3 --version | awk '{print $2}')
python_major_minor=${python_version%.*}  # e.g., "3.11"
python_major=${python_major_minor%.*}    # e.g., "3"

echo "> Analyzing Python dependencies (Python $python_version)"

# Determine basic Python components needed
python_components=""
basic_packages=(
    "python${python_major}-gi"
    "libdbus-glib-1-dev"
    "libpython${python_major_minor}-dev"
)

for package in "${basic_packages[@]}"; do
    if ! is_package_installed "$package"; then
        python_components="$python_components $package"
    fi
done
# Analyze cryptography and dbus package versions
# BTWifiSet requires specific minimum versions for these critical components
install_crypto_via_pip=false
install_dbus_via_pip=false

echo "> BTWifiSet requires specific minimum versions for cryptography and dbus modules"

# ---- Cryptography Analysis ----
echo "  - Analyzing cryptography package"
crypto_version=$(get_pip_version "cryptography")

if [ -n "$crypto_version" ]; then
    # Check if pip-installed version is too old (< 3.0)
    if [[ ${crypto_version:0:1} -lt 3 ]]; then
        install_crypto_via_pip=true
    fi
else
    # Check apt-installed version
    crypto_version=$(get_apt_version "python${python_major}-cryptography" "installed")
    if [ -n "$crypto_version" ]; then
        # If installed apt version is too old, use pip
        if [[ ${crypto_version:0:1} -lt 3 ]]; then
            install_crypto_via_pip=true
        fi
    fi
fi

# If not installed, decide between apt and pip based on candidate version
if [ "$install_crypto_via_pip" = false ]; then
    if ! is_package_installed "python${python_major}-cryptography"; then
        crypto_candidate=$(get_apt_version "python${python_major}-cryptography" "candidate")
        if [ -n "$crypto_candidate" ]; then
            if [[ ${crypto_candidate:0:1} -ge 3 ]]; then
                python_components="$python_components python${python_major}-cryptography"
            else
                install_crypto_via_pip=true
            fi
        fi
    fi
fi

if [ "$install_crypto_via_pip" = true ]; then
    echo "    → Will install cryptography via pip3 in virtual environment"
else
    echo "    → Will use apt-installed cryptography (or already installed)"
fi

# ---- D-Bus Analysis ----
echo "  - Analyzing dbus package"
dbus_version=$(get_pip_version "dbus")

if [ -n "$dbus_version" ]; then
    # Check if pip-installed version is too old (< 1.3)
    if [[ "${dbus_version:0:3}" < "1.3" ]]; then
        install_dbus_via_pip=true
    fi
else
    # Check apt-installed version
    dbus_version=$(get_apt_version "python${python_major}-dbus" "installed")
    if [ -n "$dbus_version" ]; then
        # If installed apt version is too old, use pip
        if [[ "${dbus_version:0:3}" < "1.3" ]]; then
            install_dbus_via_pip=true
        fi
    fi
fi

# If not installed, decide between apt and pip based on candidate version
if [ "$install_dbus_via_pip" = false ]; then
    if ! is_package_installed "python${python_major}-dbus"; then
        dbus_candidate=$(get_apt_version "python${python_major}-dbus" "candidate")
        if [ -n "$dbus_candidate" ]; then
            if [[ "${dbus_candidate:0:3}" < "1.3" ]]; then
                install_dbus_via_pip=true
            else
                python_components="$python_components python${python_major}-dbus"
            fi
        fi
    fi
fi

if [ "$install_dbus_via_pip" = true ]; then
    echo "    → Will install dbus-python via pip3 in virtual environment"
else
    echo "    → Will use apt-installed dbus (or already installed)"
fi

# Add pip and venv if we need to install packages via pip
if [ "$install_dbus_via_pip" = true ] || [ "$install_crypto_via_pip" = true ]; then
    if ! is_package_installed "python${python_major}-pip"; then
        python_components="$python_components python${python_major}-pip"
    fi
    if ! is_package_installed "python${python_major}-venv"; then
        python_components="$python_components python${python_major}-venv"
    fi
fi

# Install apt packages
if [ -n "$python_components" ]; then
    echo "> Installing required Python components via apt:$python_components"
    if ! $SUDO apt install $python_components --yes --no-install-recommends; then
        exit_with_error "Failed to install Python components via apt"
    fi
fi

# Create virtual environment and install pip packages if needed
if [ "$install_dbus_via_pip" = true ] || [ "$install_crypto_via_pip" = true ]; then
    venv_dir="$btwifiset_dir/venv"
    venv_pip3="$venv_dir/bin/pip3"
    
    echo "> Creating Python virtual environment at $venv_dir"
    $SUDO python3 -m venv --system-site-packages "$venv_dir"
    
    # Install packages via pip in the virtual environment
    if [ "$install_crypto_via_pip" = true ]; then
        install_via_pip "cryptography" "$venv_pip3"
    fi
    
    if [ "$install_dbus_via_pip" = true ]; then
        install_via_pip "dbus-python" "$venv_pip3"
    fi
fi

# ============================================================================
# SystemD Service Configuration
# ============================================================================

echo "> Configuring systemd services"

# Configure Bluetooth service
# Copy to /etc/systemd/system to override the default service
bluetooth_service_path="/etc/systemd/system/bluetooth.service"
$SUDO rm -f "$bluetooth_service_path"
$SUDO cp /lib/systemd/system/bluetooth.service "$bluetooth_service_path"

# Add --experimental flag if not present
if ! grep -q '\--experimental' "$bluetooth_service_path"; then
    echo "  - Adding --experimental flag to Bluetooth service"
    $SUDO sed -i 's/^ExecStart.*bluetoothd\b/& --experimental/' "$bluetooth_service_path"
fi

# Add -P battery flag if not present
if ! grep -q '\-P battery' "$bluetooth_service_path"; then
    echo "  - Adding -P battery flag to Bluetooth service"
    $SUDO sed -i 's/^ExecStart.*experimental\b/& -P battery/' "$bluetooth_service_path"
fi

# Create BTWifiSet service
btwifiset_service_path="/etc/systemd/system/btwifiset.service"
$SUDO rm -f "$btwifiset_service_path"

# Determine Python executable (venv or system)
if [ "$install_dbus_via_pip" = true ] || [ "$install_crypto_via_pip" = true ]; then
    python_executable="$btwifiset_dir/venv/bin/python3"
else
    python_executable="python3"
fi

echo "  - Creating BTWifiSet systemd service"
$SUDO tee "$btwifiset_service_path" > /dev/null <<EOF
[Unit]
Description=BTWifiSet - Wi-Fi Configuration over Bluetooth
After=bluetooth.target

[Service]
Type=simple
ExecStart=$python_executable $btwifiset_dir/btwifiset.py --syslog

[Install]
WantedBy=multi-user.target
EOF
# Update Bluetooth service symlinks to point to our customized version
bluetooth_target_wants="/etc/systemd/system/bluetooth.target.wants/bluetooth.service"
dbus_bluez_service="/etc/systemd/system/dbus-org.bluez.service"

if [ -f "$bluetooth_target_wants" ]; then
    $SUDO rm -f "$bluetooth_target_wants"
    $SUDO ln -s /etc/systemd/system/bluetooth.service "$bluetooth_target_wants"
fi

if [ -f "$dbus_bluez_service" ]; then
    $SUDO rm -f "$dbus_bluez_service"
    $SUDO ln -s /etc/systemd/system/bluetooth.service "$dbus_bluez_service"
fi

# Configure Bluetooth main.conf
echo "  - Setting ReverseServiceDiscovery to false in Bluetooth configuration"
$SUDO sed -i -E '/^\s*#?\s*ReverseServiceDiscovery\s*=/c\ReverseServiceDiscovery = false' /etc/bluetooth/main.conf

# ============================================================================
# Service Activation
# ============================================================================

echo "> Starting services"

# Reload systemd configuration
$SUDO systemctl daemon-reload

# Enable BTWifiSet service to start on boot
$SUDO systemctl enable btwifiset

# Restart Bluetooth service with new configuration
echo "  - Restarting Bluetooth service"
$SUDO systemctl restart bluetooth

# Brief pause to let Bluetooth settle
sleep 2

# Start BTWifiSet service
echo "  - Starting BTWifiSet service"
$SUDO systemctl start btwifiset

# ============================================================================
# Installation Complete
# ============================================================================

echo "
===============================================
BTWifiSet Installation Complete!
===============================================

The BTWifiSet service is now installed and running.
You can now use the BTBerryWiFi mobile app to configure
WiFi settings on this Raspberry Pi via Bluetooth.

If the service doesn't work immediately, try rebooting
the system to ensure all services start correctly.

Installation directory: $btwifiset_dir
"

exit 0