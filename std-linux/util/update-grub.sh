#!/bin/bash
#
# Script to run after /etc/default/grub has been modified
#

cp -a /boot/grub2/grub.cfg{,.orig}

# Rocky 9 and newer keep the kernel command line in the BLS entries. Without
# this option a changed GRUB_CMDLINE_LINUX has no effect on installed kernels.
if grub2-mkconfig --help | grep -q update-bls-cmdline
then
    grub2-mkconfig -o /boot/grub2/grub.cfg --update-bls-cmdline
else
    grub2-mkconfig -o /boot/grub2/grub.cfg
fi

# eof