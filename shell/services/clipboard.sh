#!/bin/sh
case "$1" in
    c|v|x) key=$1 ;;
    *) exit 2 ;;
esac

PATH="$PATH:$HOME/.local/bin"
window=$(niri msg -j focused-window) || exit 1
app=$(printf '%s' "$window" | jq -r '(.app_id // "") | ascii_downcase') || exit 1
case "$app" in
    *ghostty*|*alacritty*|*wezterm*|kitty|foot|footclient|*terminal*|*konsole|org.gnome.console|org.gnome.ptyxis|org.gnome.kgx|*tilix)
        [ "$key" = x ] && exit 0
        exec wtype -M ctrl -M shift -k "$key" -m shift -m ctrl ;;
    *)
        exec wtype -M ctrl -k "$key" -m ctrl ;;
esac
