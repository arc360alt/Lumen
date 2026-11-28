#!/bin/bash
# Turn on the background services Lumen now runs everywhere (power modes, printing, network printers, SSD TRIM,
# package cache cleanup, mirror refresh, systemd-oomd; on laptops the battery charge limit and Intel's thermald).
# New installs get them from the installer; the packages came with this update. See /usr/lib/lumen/enable-services.
set -euo pipefail
bash /usr/lib/lumen/enable-services --now
