#!/bin/bash
# cd "$(dirname -- "$0")"
cd /opt/socksdeck-manager/
source /opt/socksdeck-manager/scripts/common/utils.sh

function socksdeck_bashrc_has_autostart() {
    grep -qE '/opt/socksdeck-(manager|config|server)/(scripts/)?menu\.sh|^[[:space:]]*socksdeck[[:space:]]*$' ~/.bashrc 2>/dev/null
}

# A commented `# socksdeck` line means the user turned the menu off. Do not rewrite it.
if socksdeck_bashrc_has_autostart && ! socksdeck_bashrc_menu_disabled; then
    socksdeck_bashrc_enable_menu
fi


if ! grep -rxq "PasswordAuthentication.*no" /etc/ssh/sshd*; then
    # @socksdeck/@iam54r1n4 make a better message with a link to why should disable pass-auth
    WARNING_MSG="Your server is vulnerable to abuses because PasswordAuthentication is enabled. To secure your server, please switch to key authentication mechanism and turn off PasswordAuthentication in your ssh config file."
    whiptail --title "WARNING" --msgbox "$WARNING_MSG" 10 78
fi
#PACKAGE_MODE=$(get_package_mode)
#LATEST_CONFIG_VERSION=$(get_release_version socksdeck-manager)
#LATEST_PANEL_VERSION=$(get_release_version socksdeckpanel)


# if [[ "$PACKAGE_MODE" == "develop" ]] || [[ "$CURRENT_CONFIG_VERSION" == "$LATEST_CONFIG_VERSION" && "$CURRENT_PANEL_VERSION" == "$LATEST_PANEL_VERSION" ]]; then
#     UPDATE_NEED=""
# else
#     UPDATE_NEED="*UPDATE AVAILABLE* Config=v$LATEST_CONFIG_VERSION Panel=v$LATEST_PANEL_VERSION"
# fi


export CURRENT_CONFIG_VERSION=$(get_installed_config_version)
export CURRENT_PANEL_VERSION=$(get_installed_panel_version)

function menu() {
    

    HEIGHT=20
    WIDTH=70
    CHOICE_HEIGHT=12
    BACKTITLE="SocksDeck Manager (Config=v$CURRENT_CONFIG_VERSION Panel=v$CURRENT_PANEL_VERSION)   $UPDATE_NEED  "
    TITLE="SocksDeck Manager $PACKAGE_MODE"
    MENU="Choose one of the following options:"

    OPTIONS=(status "View status of system"
        admin "Show admin link"
        log "view system logs"
        restart "Restart Services without changing the configs"
        install "Reinstall the server"
        update "Update $UPDATE_NEED"
        advanced "Uninstall, Remote Assistant, Downgrade,..."
        Quit ""
    )

    CHOICE=$(whiptail --clear \
        --backtitle "$BACKTITLE" \
        --title "$TITLE" \
        --menu "$MENU" \
        $HEIGHT $WIDTH $CHOICE_HEIGHT \
        "${OPTIONS[@]}" \
        3>&1 1>&2 2>&3)

    if [[ $? != 0 ]]; then
        clear
        exit 1
    fi
    clear
    echo "SocksDeck: Command $CHOICE"
    echo "=========================================="
    NEED_KEY=1
    case $CHOICE in
    "") exit 1 ;;
    "Quit") exit 1 ;;
    'log')
        W=()
        while read -r line; do
            size=$(ls -lah data/log/"$line" | awk -F " " '{print $5}')
            W+=("$line" "$size")
        done < <(ls -1 data/log)
        LOG=$(whiptail --clear \
            --backtitle "$BACKTITLE" \
            --title "$TITLE" \
            --menu "$MENU" \
            $HEIGHT $WIDTH $CHOICE_HEIGHT \
            "${W[@]}" \
            3>&1 1>&2 2>&3)
        clear
        echo -e "\033[0m"
        if [[ $LOG != "" ]]; then
            less -r -P"Press q to exit" +G "data/log/$LOG"
        fi
        NEED_KEY=0
        ;;
    "advanced")
        OPTIONS=(
            warp "Check Warp Status"
            add_remote "Add remote assistant access to this server"
            remove_remote "Remove remote assistant access to this server"
            enable "show this menu on start up"
            disable "disable this menu"
            uninstall "Uninstall socksdeck :("
            purge "Uninstall completely and remove database :("
            Back ""
        )
        CHOICE=$(whiptail --clear --backtitle "$BACKTITLE" --title "$TITLE" --menu "$MENU" $HEIGHT $WIDTH $CHOICE_HEIGHT "${OPTIONS[@]}" 3>&1 1>&2 2>&3)
        case $CHOICE in
        "enable")
            socksdeck_bashrc_enable_menu
            NEED_KEY=0
            ;;
        "disable")
            socksdeck_bashrc_disable_menu
            NEED_KEY=0
            ;;
        "uninstall")
            bash /opt/socksdeck-manager/scripts/uninstall.sh
            ;;
        "purge")
            bash /opt/socksdeck-manager/scripts/uninstall.sh purge
            ;;
        "add_remote")
            bash scripts/common/add_remote_assistant.sh
            ;;
        "remove_remote")
            bash scripts/common/remove_remote_assistant.sh
            ;;
        "warp")
            (
                cd services/warp/
                bash status.sh | less -r -P"Press q to exit" +G
            )
            NEED_KEY=0
            ;;
        *) NEED_KEY=0 ;;
        esac
        ;;

    "update")
        OPTIONS=(default "Based on the configuration in panel"
                release "stable (suggested) $UPDATE_NEED"
                beta "pre-release version - may have bugs"
                Back ""
        )
        CHOICE=$(whiptail --clear --backtitle "$BACKTITLE" --title "$TITLE" --menu "$MENU" $HEIGHT $WIDTH $CHOICE_HEIGHT "${OPTIONS[@]}" 3>&1 1>&2 2>&3)
        case $CHOICE in
        "default")
            bash /opt/socksdeck-manager/scripts/update.sh
            ;;
        "release")
            bash /opt/socksdeck-manager/scripts/update.sh release
            ;;
        "beta")
            bash /opt/socksdeck-manager/scripts/update.sh beta
            ;;
        *) NEED_KEY=0 ;;
        esac
        export CURRENT_CONFIG_VERSION=$(get_installed_config_version)
        export CURRENT_PANEL_VERSION=$(get_installed_panel_version)

        ;;
    "admin")
        source /opt/socksdeck-manager/scripts/common/utils.sh
        check_socksdeck_panel
        echo "Hint: socksdeck admin    |    socksdeck reset-password"
        read -p "Press 'r' to reset admin password or press any other key to return to the main menu: " -n 1 key
        echo  # This adds a newline for better output readability
        if [[ "$key" == 'r' ]]; then
            echo "resetting owner password..."
            socksdeck-panel-cli reset-owner-password
            # The reset looks silent otherwise: the password is stored empty and the user must
            # sign in on an admin link above with an empty password, then set a new one.
            success "The owner password has been reset. Sign in on one of the links above with an EMPTY password, then set a new password on the Admins page."
            NEED_KEY=1
        fi
        NEED_KEY=0
        ;;
    "status")
        bash /opt/socksdeck-manager/scripts/status.sh | less -r -P"Press q to exit" +G
        NEED_KEY=0
        ;;
    *)
        bash "/opt/socksdeck-manager/scripts/${CHOICE}.sh"
        ;;
    esac

    if [[ $NEED_KEY == 1 ]]; then
        read -p "Press any key to return to menu" -n 1 key
    fi

    menu
}
menu
