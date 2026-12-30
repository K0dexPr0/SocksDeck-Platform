#!/bin/bash
cd /opt/socksdeck-manager
DO_NOT_INSTALL=true /opt/socksdeck-manager/scripts/install.sh apply_configs $@
#DO_NOT_INSTALL=true /opt/socksdeck-manager/scripts/install.sh
