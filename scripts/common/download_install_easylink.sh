#!/bin/sh

export CREATE_EASYSETUP_LINK="true"
bash -c "$(curl -Lfo- https://raw.githubusercontent.com/socksdeck/socksdeck-manager/main/scripts/common/download_install.sh)"