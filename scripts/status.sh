#!/bin/bash
cd /opt/socksdeck-manager
source /opt/socksdeck-manager/scripts/common/utils.sh

function main(){
    # XRAY_NEW_CONFIG_ERROR=0
    # xray run -test -confdir xray/configs > /dev/null 2>&1
    # XRAY_NEW_CONFIG_ERROR=$?
    
    
    # SINGBOX_NEW_CONFIG_ERROR=0
    # xray run -test -confdir xray/configs > /dev/null 2>&1
    # SINGBOX_NEW_CONFIG_ERROR=$?
    
    
    # systemctl status --no-pager socksdeck-xray socksdeck-core socksdeck-haproxy|cat
    
    if warp_in_use; then
        echo -e "\n--------------------------------------------"
        bash services/warp/status.sh
    fi
    
    echo "--------------------------------------------"
    info "- Global IP:"
    proxy_port=2000 # socksdeck-core local socks5 port
    global_ip=$(curl -s -x socks://127.0.0.1:$proxy_port --connect-timeout 3 --max-time 6 https://www.cloudflare.com/cdn-cgi/trace | sed -n 's/^ip=//p')
    print_ip_place "$global_ip" | sed 's|^|  |'
    echo "--------------------------------------------"
    
    info "- Services Status:"
    
    for s in $(socksdeck_service_units); do
        { [ $s == "wg-quick@warp" ] || [ $s == "socksdeck-warp" ]; } && ! warp_in_use && continue
        
        [ $s == "socksdeck-mysql" ] && [ "$DOCKER_MODE" == "true" ] && continue
        
        (if systemctl is-enabled $s >/dev/null 2>&1 ; then
            status=$(get_pretty_service_status $s 2>&1)
            # narrow enough for a phone (the panel shows this log): the longest unit name is 22 characters
            printf "    %-26s %s\n" "$s" "$status"
        fi)&
    done
    wait
    echo "--------------------------------------------"
    
    # echo "ignoring xray test"
    
    
    # if [ "$XRAY_NEW_CONFIG_ERROR" != "0" ];then
    # 	xray run -test -confdir xray/configs
    # 	echo "There is a big error in xray configuration."
    # fi
    
    # if [ "$SINGBOX_NEW_CONFIG_ERROR" != "0" ];then
    # 	sing-box check -C singbox/configs
    # 	echo "There is a big error in xray configuration."
    # fi
}

mkdir -p /opt/socksdeck-manager/data/log/
main |& tee /opt/socksdeck-manager/data/log/status.log
