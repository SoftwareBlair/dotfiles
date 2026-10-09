# Reset
export Off='\033[0m'               # Text Reset

# RGB palette shared by Bash setup prompts and Zsh helpers.
color_rgb() {
    local hex="${1#\#}" channel="${2:-38}"
    printf '\033[%s;2;%d;%d;%dm' "$channel" "$((16#${hex:0:2}))" "$((16#${hex:2:2}))" "$((16#${hex:4:2}))"
}

export Bold='\033[1m'
export Underline='\033[4m'
export Teal="$(color_rgb '#22C0CD')"
export Gray="$(color_rgb '#A0A5AF')"
export Mint="$(color_rgb '#14D38D')"

# Regular colors, matching the bundled Houston terminal palette.
BlackHex='#17191E'
export Black="$(color_rgb "$BlackHex")"
RedHex='#DC3657'
export Red="$(color_rgb "$RedHex")"
GreenHex='#23D18B'
export Green="$(color_rgb "$GreenHex")"
YellowHex='#FFC368'
export Yellow="$(color_rgb "$YellowHex")"
BlueHex='#2B7ECA'
export Blue="$(color_rgb "$BlueHex")"
PurpleHex='#AD5DCA'
export Purple="$(color_rgb "$PurpleHex")"
CyanHex='#24C0CF'
export Cyan="$(color_rgb "$CyanHex")"
WhiteHex='#EEF0F9'
export White="$(color_rgb "$WhiteHex")"

# Bright colors
export BrBlack="$(color_rgb '#545864')"
export BrRed="$(color_rgb '#F4587E')"
export BrGreen="$(color_rgb '#4BF3C8')"
export BrYellow="$(color_rgb '#FFD493')"
export BrBlue="$(color_rgb '#54B9FF')"
export BrMagenta="$(color_rgb '#CC75F4')"
export BrCyan="$(color_rgb '#00DAEF')"
export BrWhite="$(color_rgb '#FAFAFA')"

# Bold
export BBlack="${Bold}${Black}"
export BRed="${Bold}${Red}"
export BGreen="${Bold}${Green}"
export BYellow="${Bold}${Yellow}"
export BBlue="${Bold}${Blue}"
export BPurple="${Bold}${Purple}"
export BCyan="${Bold}${Cyan}"
export BWhite="${Bold}${White}"

# Underline
export UBlack="${Underline}${Black}"
export URed="${Underline}${Red}"
export UGreen="${Underline}${Green}"
export UYellow="${Underline}${Yellow}"
export UBlue="${Underline}${Blue}"
export UPurple="${Underline}${Purple}"
export UCyan="${Underline}${Cyan}"
export UWhite="${Underline}${White}"

# Background
export BackBlack="$(color_rgb "$BlackHex" 48)"
export BackRed="$(color_rgb "$RedHex" 48)"
export BackGreen="$(color_rgb "$GreenHex" 48)"
export BackYellow="$(color_rgb "$YellowHex" 48)"
export BackBlue="$(color_rgb "$BlueHex" 48)"
export BackPurple="$(color_rgb "$PurpleHex" 48)"
export BackCyan="$(color_rgb "$CyanHex" 48)"
export BackWhite="$(color_rgb "$WhiteHex" 48)"
