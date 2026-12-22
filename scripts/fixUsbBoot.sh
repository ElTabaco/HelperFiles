#!/bin/bash

echo "Fix booting USB 3.0 device"
# https://forums.raspberrypi.com/viewtopic.php?t=285806 


lsusb && lsusb -t

cat <<'EOF'
Find the USB-SATA adapter in the list above, for example:
  Bus 001 Device 003: ID 152d:0578 JMicron Technology Corp. / JMicron USA Technology Corp. JMS567 SATA 6Gb/s bridge
Add its ID with ":u" (UAS off) at the start of the one line in /boot/firmware/cmdline.txt (older systems:
/boot/cmdline.txt) and reboot, for example:
  usb-storage.quirks=152d:0578:u ...
  usb-storage.quirks=1058:2642:u ...
EOF

echo "Chekck read speed"
sudo hdparm -tT /dev/sda
sudo hdparm -tT --direct /dev/sda
