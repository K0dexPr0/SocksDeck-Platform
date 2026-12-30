#!/bin/bash
# Turning FakeTLS off must succeed even when units were never installed
# (otherwise run_parallel paints "FakeTLS Proxy" red on a healthy install).
systemctl stop socksdeck-ss-v2ray.service >/dev/null 2>&1 || true
systemctl stop socksdeck-ss-faketls.service >/dev/null 2>&1 || true

systemctl disable --now ss-v2ray.service >/dev/null 2>&1 || true
systemctl disable --now ss-faketls.service >/dev/null 2>&1 || true

systemctl disable --now socksdeck-ss-v2ray.service >/dev/null 2>&1 || true
systemctl disable --now socksdeck-ss-faketls.service >/dev/null 2>&1 || true
rm -f ss-faketls.service ss-faketls.service.* >/dev/null 2>&1 || true
exit 0
