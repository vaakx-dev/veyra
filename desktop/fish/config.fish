# Veyra default Fish shell configuration

set -g fish_greeting ""

set -gx EDITOR micro
set -gx VISUAL micro
set -gx VEYRA_CONFIG_DIR "$HOME/.config/veyra"

if test -d "$HOME/.local/bin"
    fish_add_path -m "$HOME/.local/bin"
end

function fish_prompt
    set -l last_status $status
    set_color 9aa2ae
    echo -n (prompt_pwd)
    if test $last_status -ne 0
        set_color d96b6b
        echo -n " [$last_status]"
    end
    set_color eceef2
    echo -n " > "
    set_color normal
end

# User overrides
if test -f "$VEYRA_CONFIG_DIR/fish.fish"
    source "$VEYRA_CONFIG_DIR/fish.fish"
end
