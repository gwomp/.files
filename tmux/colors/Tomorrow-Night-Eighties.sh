# Tomorrow Night Eighties — palette + TUI roles
# http://chriskempson.com
# Hex matches vim/colors/Tomorrow-Night-Eighties.vim. Source this from
# bash TUIs (file tree, menus, hotkey pane). No python.

tn_hex_rgb() {
  local h=${1#\#}
  printf '%d;%d;%d' "$((16#${h:0:2}))" "$((16#${h:2:2}))" "$((16#${h:4:2}))"
}

TN_FOREGROUND=cccccc
TN_BACKGROUND=2d2d2d
TN_SELECTION=515151
TN_LINE=393939
TN_COMMENT=999999
TN_RED=f2777a
TN_ORANGE=f99157
TN_YELLOW=ffcc66
TN_GREEN=99cc99
TN_AQUA=66cccc
TN_BLUE=6699cc
TN_PURPLE=cc99cc
TN_WINDOW=4d5057

TN_FOREGROUND_RGB=$(tn_hex_rgb "$TN_FOREGROUND")
TN_BACKGROUND_RGB=$(tn_hex_rgb "$TN_BACKGROUND")
TN_SELECTION_RGB=$(tn_hex_rgb "$TN_SELECTION")
TN_LINE_RGB=$(tn_hex_rgb "$TN_LINE")
TN_COMMENT_RGB=$(tn_hex_rgb "$TN_COMMENT")
TN_RED_RGB=$(tn_hex_rgb "$TN_RED")
TN_ORANGE_RGB=$(tn_hex_rgb "$TN_ORANGE")
TN_YELLOW_RGB=$(tn_hex_rgb "$TN_YELLOW")
TN_GREEN_RGB=$(tn_hex_rgb "$TN_GREEN")
TN_AQUA_RGB=$(tn_hex_rgb "$TN_AQUA")
TN_BLUE_RGB=$(tn_hex_rgb "$TN_BLUE")
TN_PURPLE_RGB=$(tn_hex_rgb "$TN_PURPLE")
TN_WINDOW_RGB=$(tn_hex_rgb "$TN_WINDOW")

C_RESET=$'\033[0m'
# Directory (NERDTreeDir)
C_DIR=$'\033[1;38;2;'"${TN_BLUE_RGB}"'m'
# Normal
C_FILE=$'\033[38;2;'"${TN_FOREGROUND_RGB}"'m'
# String / links
C_LINK=$'\033[38;2;'"${TN_GREEN_RGB}"'m'
# Visual — background only so Directory/file colors stay on the row
C_SEL=$'\033[48;2;'"${TN_SELECTION_RGB}"'m'
# Title / tree chrome
C_HEAD=$'\033[1;38;2;'"${TN_PURPLE_RGB}"'m'
# Comment
C_HELP=$'\033[38;2;'"${TN_COMMENT_RGB}"'m'
C_SB=$'\033[38;2;'"${TN_PURPLE_RGB}"'m'
# diff / git
C_GIT_M=$'\033[38;2;'"${TN_ORANGE_RGB}"'m'
C_GIT_S=$'\033[38;2;'"${TN_GREEN_RGB}"'m'
C_GIT_Q=$'\033[38;2;'"${TN_COMMENT_RGB}"'m'
C_GIT_D=$'\033[38;2;'"${TN_RED_RGB}"'m'
# Function — key chords
C_KEY=$'\033[1;38;2;'"${TN_BLUE_RGB}"'m'
C_DESC=$'\033[38;2;'"${TN_FOREGROUND_RGB}"'m'
# Collapsed rail (tree header purple fill)
C_RAIL=$'\033[48;2;'"${TN_PURPLE_RGB}"';38;2;'"${TN_BACKGROUND_RGB}"'m'
# PMenu / PMenuSel (reverse)
C_MENU=$'\033[38;2;'"${TN_FOREGROUND_RGB}"';48;2;'"${TN_SELECTION_RGB}"'m'
C_MENU_SEL=$'\033[1;38;2;'"${TN_SELECTION_RGB}"';48;2;'"${TN_FOREGROUND_RGB}"'m'
# VertSplit on PMenu
C_MENU_BORDER=$'\033[38;2;'"${TN_WINDOW_RGB}"';48;2;'"${TN_SELECTION_RGB}"'m'
C_MENU_TITLE=$'\033[1;38;2;'"${TN_PURPLE_RGB}"';48;2;'"${TN_SELECTION_RGB}"'m'
C_MENU_POPUP="bg=#${TN_SELECTION},fg=#${TN_FOREGROUND}"
