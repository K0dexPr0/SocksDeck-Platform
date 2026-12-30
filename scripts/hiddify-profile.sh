# Source socksdeck CLI completion for interactive bash shells.
if [ -n "${BASH_VERSION:-}" ] && [[ $- == *i* ]] && [ -f /opt/socksdeck-manager/scripts/socksdeck-completion.bash ]; then
    . /opt/socksdeck-manager/scripts/socksdeck-completion.bash
fi
