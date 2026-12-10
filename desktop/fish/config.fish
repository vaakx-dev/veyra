set -g fish_greeting ""

set -gx EDITOR micro
set -gx VISUAL micro
set -gx VEYRA_CONFIG_DIR "$HOME/.config/veyra"

if test -d "$HOME/.local/bin"
    fish_add_path -m "$HOME/.local/bin"
end

function fish_prompt
    set -l last_status $status
    set -l pwd_color (set -q veyra_prompt_pwd_color; and echo $veyra_prompt_pwd_color; or echo 969696)
    set -l err_color (set -q veyra_prompt_error_color; and echo $veyra_prompt_error_color; or echo d96b6b)
    set -l sym_color (set -q veyra_prompt_symbol_color; and echo $veyra_prompt_symbol_color; or echo f2f2f2)
    set_color $pwd_color
    echo -n (prompt_pwd)
    if test $last_status -ne 0
        set_color $err_color
        echo -n " [$last_status]"
    end
    set_color $sym_color
    echo -n " > "
    set_color normal
end

if test -f "$VEYRA_CONFIG_DIR/fish-theme.fish"
    source "$VEYRA_CONFIG_DIR/fish-theme.fish"
end

if test -f "$VEYRA_CONFIG_DIR/fish.fish"
    source "$VEYRA_CONFIG_DIR/fish.fish"
end
