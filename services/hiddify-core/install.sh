source /opt/socksdeck-manager/scripts/common/utils.sh
source /opt/socksdeck-manager/scripts/common/package_manager.sh
rm -rf configs/*.template

# latest= #$(get_release_version socksdeck-socksdeck-core)
version="" #use specific version if needed otherwise it will use the latest



# packages.db (data/) outlives services/: force the download when the binary is gone, otherwise download_package says
# "already downloaded" and the tar below has no archive to unpack.
force=""
is_installed ./socksdeck-core || force=force
if download_package socksdeck-core sb.tar.gz "$version" $force; then
    tar -xzf sb.tar.gz  || exit 1
    cp -rf socksdeck-core-*/. . || exit 2  # -r: the archive has a lib/ folder too
    # The archive too (~29 MB): the recorded version (set_installed_version below), not the file, skips the next download.
    # (This line removed a nonexistent sb.zip and failed on every run: no symlink, no recorded version, no tor.)
    rm -rf sb.tar.gz socksdeck-core-*/ || exit 3
    chown root:root socksdeck-core || exit 4
    chmod +x socksdeck-core || exit 5
    ln -sf /opt/socksdeck-manager/services/socksdeck-core/socksdeck-core /usr/bin/socksdeck-core || exit 6
    rm geosite.db 2>/dev/null 
    set_installed_version socksdeck-core $version
elif ! is_installed ./socksdeck-core; then
    error "socksdeck-core could not be downloaded (see above)"
    exit 1
fi

# socksdeck-core starts this program itself for the Tor outbound.
install_package tor
systemctl disable --now tor 2>/dev/null || true