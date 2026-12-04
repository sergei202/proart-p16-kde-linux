#!/bin/sh
# Install the battery charge-limit service. Run as root with an absolute path:
#   pkexec "$PWD/install-charge-limit.sh"
# An existing /etc/proart-charge-limit is left as it is.
set -eu

here=$(cd "$(dirname "$0")" && pwd)

[ "$(id -u)" = 0 ] || {
	echo "run as root, for example: pkexec \"$here/install-charge-limit.sh\"" >&2
	exit 1
}

install -m 755 "$here/proart-charge-limit" /usr/local/sbin/proart-charge-limit
ln -sfn /usr/local/sbin/proart-charge-limit /usr/lib/systemd/system-sleep/proart-charge-limit
if [ ! -e /etc/proart-charge-limit ]; then
	install -m 644 "$here/proart-charge-limit.conf" /etc/proart-charge-limit
fi
install -m 644 "$here/proart-charge-limit.service" /etc/systemd/system/proart-charge-limit.service
systemctl daemon-reload
systemctl enable --now proart-charge-limit.service

echo "charge limit: $(cat /sys/class/power_supply/BAT0/charge_control_end_threshold)%"
