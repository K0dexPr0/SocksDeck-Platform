#!/bin/bash
rm -rf SocksDeckCli webui clash.db tmp VERSION
systemctl stop socksdeck-cli.service > /dev/null 2>&1
systemctl disable socksdeck-cli.service > /dev/null 2>&1