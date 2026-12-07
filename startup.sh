#!/bin/bash
export DEBIAN_FRONTEND=noninteractive
# 1. Refresh the local package index
apt-get update -y
# 2. Install packages silently without interactive prompts
apt-get install -y apache2 php libapache2-mod-php php-mysql
# 3. Enable and restart Apache via systemd
systemctl enable apache2
systemctl restart apache2
