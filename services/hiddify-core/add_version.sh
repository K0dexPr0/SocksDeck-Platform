latest=$1
source ../../scripts/common/package_manager.sh
add_package socksdeck-core $latest arm64 https://github.com/socksdeck/socksdeck-core/releases/download/v$latest/socksdeck-core-linux-arm64-glibc.tar.gz
add_package socksdeck-core $latest amd64 https://github.com/socksdeck/socksdeck-core/releases/download/v$latest/socksdeck-core-linux-amd64-glibc.tar.gz
