#!/usr/bin/env bash
# Claude Code status line — Dracula edition 🧛
# line 1  💧 dir · 🌿 git ↑↓ · 💎 model · ⚡ effort
# line 2  🔥 context · 🔋 5h quota · 📅 7d quota · 🤑 cost · 🔮 churn  (three gauges grouped)
# Git status is cached (GIT_CACHE_SECS, default 10s); branch truncates at BRANCH_MAX_LEN (30).
# Receives session JSON on stdin from Claude Code.
# Schema: https://code.claude.com/docs/en/statusline.md

input=$(cat)

# ---------------------------------------------------------------------------
# Dracula palette → 24-bit truecolor escapes  (https://draculatheme.com)
# ---------------------------------------------------------------------------
cyan=$'\033[38;2;139;233;253m'    # #8be9fd
green=$'\033[38;2;80;250;123m'    # #50fa7b
orange=$'\033[38;2;255;184;108m'  # #ffb86c
pink=$'\033[38;2;255;121;198m'    # #ff79c6
purple=$'\033[38;2;189;147;249m'  # #bd93f9
red=$'\033[38;2;255;85;85m'       # #ff5555
yellow=$'\033[38;2;241;250;140m'  # #f1fa8c
comment=$'\033[38;2;98;114;164m'  # #6272a4
fg=$'\033[38;2;248;248;242m'      # #f8f8f2
dim=$'\033[2m'
bold=$'\033[1m'
reset=$'\033[0m'

sep="${comment}  ${reset}"   # subtle divider between segments

# Format a seconds delta as a short human countdown (e.g. "2h13m", "3d4h").
fmt_countdown() {
    local s=$1
    [ "$s" -lt 0 ] && s=0
    if   [ "$s" -ge 86400 ]; then printf '%dd%dh' $(( s/86400 )) $(( (s%86400)/3600 ))
    elif [ "$s" -ge 3600 ];  then printf '%dh%dm' $(( s/3600 ))  $(( (s%3600)/60 ))
    elif [ "$s" -ge 60 ];    then printf '%dm'    $(( s/60 ))
    else                          printf '<1m'
    fi
}

# Pick a color for "percentage remaining" — a 4-stop Dracula health ramp
# (green plenty → yellow easing → orange low → red critical). More left = cooler.
rem_color() {
    if   [ "$1" -le 10 ]; then printf '%s' "$red"
    elif [ "$1" -le 25 ]; then printf '%s' "$orange"
    elif [ "$1" -le 50 ]; then printf '%s' "$yellow"
    else                       printf '%s' "$green"
    fi
}

# Draw a colored usage gauge for a "used%" value (0-100).
# $1 used%   $2 fill color   $3 cell width (optional, default 10)
# The FILLED portion carries the health color; the empty TRACK is muted (comment)
# so the gauge reads as fill-against-track rather than a solid block.
# Uses eighth-blocks for sub-cell resolution so tiny usage still shows a sliver.
draw_bar() {
    local used=$1 barcol=$2 width=${3:-10}
    local eighths=(▏ ▎ ▍ ▌ ▋ ▊ ▉ █)
    local total8=$(( width * 8 ))
    local filled8=$(( (used * total8 + 50) / 100 ))   # round to nearest eighth
    [ "$filled8" -gt "$total8" ] && filled8=$total8
    [ "$used" -gt 0 ] && [ "$filled8" -lt 1 ] && filled8=1   # show ≥1/8 once any is used
    local full=$(( filled8 / 8 )) rem=$(( filled8 % 8 )) fill="" track="" i
    for ((i=0; i<full; i++)); do fill+="█"; done
    if [ "$full" -lt "$width" ] && [ "$rem" -gt 0 ]; then
        fill+="${eighths[$((rem-1))]}"
        full=$(( full + 1 ))
    fi
    for ((i=full; i<width; i++)); do track+="░"; done
    printf '%s%s%s%s%s' "$barcol" "$fill" "$comment" "$track" "$reset"
}

now=$(date +%s)

# ---------------------------------------------------------------------------
# Config (override via environment)
# ---------------------------------------------------------------------------
GIT_CACHE_SECS=${GIT_CACHE_SECS:-10}   # cache git status this many seconds
BRANCH_MAX_LEN=${BRANCH_MAX_LEN:-30}   # truncate long branch names past this

# ---------------------------------------------------------------------------
# Git info — branch, dirty flag, ahead/behind — computed in one pass and
# cached to a temp file so we don't shell out to git on every render.
# Output: TAB-separated  branch<TAB>dirty(0|1)<TAB>ahead<TAB>behind  (empty if not a repo)
# ---------------------------------------------------------------------------
git_info() {
    local dir=$1
    git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
    local branch dirty=0 ahead=0 behind=0 upstream ab
    branch=$(git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null) \
        || branch=$(git -C "$dir" rev-parse --short HEAD 2>/dev/null)   # detached HEAD → short sha
    [ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ] && dirty=1
    if upstream=$(git -C "$dir" rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' 2>/dev/null); then
        ab=$(git -C "$dir" rev-list --left-right --count "HEAD...${upstream}" 2>/dev/null)
        ahead=${ab%%[[:space:]]*}; behind=${ab##*[[:space:]]}
    fi
    printf '%s\t%s\t%s\t%s' "$branch" "$dirty" "${ahead:-0}" "${behind:-0}"
}

cached_git_info() {
    local dir=$1
    local cache_dir="${TMPDIR:-/tmp}/claude-statusline-$(id -u)"
    mkdir -p "$cache_dir" 2>/dev/null
    local hash; hash=$(printf '%s' "$dir" | cksum | awk '{print $1}')
    local cache_file="$cache_dir/git-$hash"
    local mtime; mtime=$(stat -c %Y "$cache_file" 2>/dev/null || stat -f %m "$cache_file" 2>/dev/null || echo 0)
    if [ -f "$cache_file" ] && [ $(( now - mtime )) -lt "$GIT_CACHE_SECS" ]; then
        cat "$cache_file"; return
    fi
    local info; info=$(git_info "$dir")
    printf '%s' "$info" > "$cache_file"
    printf '%s' "$info"
}

# ---------------------------------------------------------------------------
# Pull fields from the status JSON
# ---------------------------------------------------------------------------
cur_dir=$(jq -r '.workspace.current_dir // .cwd // empty' <<<"$input")
model=$(jq -r '.model.display_name // empty' <<<"$input")
effort=$(jq -r '.effort.level // empty' <<<"$input")
cost=$(jq -r '.cost.total_cost_usd // empty' <<<"$input")
added=$(jq -r '.cost.total_lines_added // 0' <<<"$input")
removed=$(jq -r '.cost.total_lines_removed // 0' <<<"$input")

# Context window (native fields; null before first API call).
# Percentages may arrive as floats — floor them to ints so integer math/regex work.
ctx_used=$(jq -r '(.context_window.used_percentage // empty) | floor' <<<"$input" 2>/dev/null)
ctx_size=$(jq -r '(.context_window.context_window_size // empty) | floor' <<<"$input" 2>/dev/null)
ctx_in=$(jq -r '(.context_window.total_input_tokens // empty) | floor' <<<"$input" 2>/dev/null)

# Rate limits (Pro/Max only; absent until first API response).
u5=$(jq -r '(.rate_limits.five_hour.used_percentage // empty) | floor' <<<"$input" 2>/dev/null)
r5=$(jq -r '(.rate_limits.five_hour.resets_at // empty) | floor' <<<"$input" 2>/dev/null)
u7=$(jq -r '(.rate_limits.seven_day.used_percentage // empty) | floor' <<<"$input" 2>/dev/null)
r7=$(jq -r '(.rate_limits.seven_day.resets_at // empty) | floor' <<<"$input" 2>/dev/null)

# ---------------------------------------------------------------------------
# 💧 Directory
# ---------------------------------------------------------------------------
dir_seg="${cyan}${bold}💧 $(basename "$cur_dir")${reset}"

# ---------------------------------------------------------------------------
# 🌿 Git branch + dirty state + ↑ahead/↓behind upstream
# ---------------------------------------------------------------------------
git_seg=""
IFS=$'\t' read -r gbranch gdirty gahead gbehind <<<"$(cached_git_info "$cur_dir")"
if [ -n "$gbranch" ]; then
    # Truncate over-long branch names with an ellipsis so the line stays tidy.
    if [ "${#gbranch}" -gt "$BRANCH_MAX_LEN" ]; then gbranch="${gbranch:0:$((BRANCH_MAX_LEN-1))}…"; fi
    if [ "$gdirty" = "1" ]; then
        git_seg="${sep}${pink}🌿 ${gbranch} ${orange}✚${reset}"
    else
        git_seg="${sep}${green}🌿 ${gbranch} ✓${reset}"
    fi
    # Divergence from upstream (only shown when non-zero).
    [ "${gahead:-0}" -gt 0 ] 2>/dev/null && git_seg+=" ${green}↑${gahead}${reset}"
    [ "${gbehind:-0}" -gt 0 ] 2>/dev/null && git_seg+=" ${orange}↓${gbehind}${reset}"
fi

# ---------------------------------------------------------------------------
# 💎 Model
# ---------------------------------------------------------------------------
model_seg="${sep}${purple}💎 ${model}${reset}"

# ---------------------------------------------------------------------------
# 🎚️ Effort level  (escalating color: low → max)
# ---------------------------------------------------------------------------
effort_seg=""
if [ -n "$effort" ]; then
    case "$effort" in
        low)    ecol=$comment ;;
        medium) ecol=$cyan ;;
        high)   ecol=$green ;;
        xhigh)  ecol=$orange ;;
        max)    ecol=$pink ;;
        *)      ecol=$fg ;;
    esac
    effort_seg="${sep}${ecol}⚡ ${effort}${reset}"
fi

# ---------------------------------------------------------------------------
# 🔥 Context window — % remaining + tokens left + 10-cell bar
# ---------------------------------------------------------------------------
ctx_seg=""
# Fallback: derive used% from token counts if the percentage field is absent.
if [ -z "$ctx_used" ] && [[ "$ctx_in" =~ ^[0-9]+$ ]] && [[ "$ctx_size" =~ ^[0-9]+$ ]] && [ "$ctx_size" -gt 0 ]; then
    ctx_used=$(( ctx_in * 100 / ctx_size ))
fi
if [[ "$ctx_used" =~ ^[0-9]+$ ]] && [ -n "$ctx_size" ]; then
    [ "$ctx_used" -gt 100 ] && ctx_used=100
    ctx_left=$(( 100 - ctx_used ))
    left_tokens=$(( ctx_size - ${ctx_in:-0} ))
    [ "$left_tokens" -lt 0 ] && left_tokens=0

    # 10-cell gauge, colored by remaining headroom; sub-cell eighth-blocks keep
    # low usage on a huge (1M) window visible instead of an empty bar.
    barcol=$(rem_color "$ctx_left")
    bar=$(draw_bar "$ctx_used" "$barcol" 10)
    if [ "$left_tokens" -ge 1000 ]; then left_h="$(( left_tokens / 1000 ))k"; else left_h="$left_tokens"; fi
    ctx_seg="${sep}${barcol}🔥 ${bar} ${barcol}${ctx_left}% left${comment} ${dim}(${left_h})${reset}"
else
    # No context data yet (pre-first-API-call) — dimmed placeholder keeps the layout stable.
    ctx_seg="${sep}${comment}${dim}🔥 ░░░░░░░░░░ --% left${reset}"
fi

# ---------------------------------------------------------------------------
# 🔋 5-hour quota  /  📅 7-day quota — % of tokens left + reset countdown
# ---------------------------------------------------------------------------
quota_seg() {  # $1 icon  $2 used%  $3 resets_at  $4 bar color (optional; defaults to health ramp)
    local icon=$1 used=$2 resets=$3 barcol=$4
    if ! [[ "$used" =~ ^[0-9]+$ ]]; then
        # Absent until first API response (and Pro/Max-only) — dimmed placeholder.
        printf '%s%s%s%s ░░░░░░░░ --%% left%s' "$sep" "$comment" "$dim" "$icon" "$reset"
        return
    fi
    local left=$(( 100 - used ))
    [ "$left" -lt 0 ] && left=0
    # Whole segment (icon + bar + text) takes its fixed identity color when given;
    # falls back to the health ramp if no color was passed.
    local col; col=${barcol:-$(rem_color "$left")}
    local bar; bar=$(draw_bar "$used" "$col" 8)
    local cd=""
    if [[ "$resets" =~ ^[0-9]+$ ]]; then cd="${comment} ⟳ $(fmt_countdown $(( resets - now )))${reset}"; fi
    printf '%s%s%s %s %s%s%% left%s%s' "$sep" "$col" "$icon" "$bar" "$col" "$left" "$reset" "$cd"
}
rl5_seg=$(quota_seg "🔋" "$u5" "$r5" "$cyan")     # 5h quota bar → cyan (Dracula's blue)
rl7_seg=$(quota_seg "📅" "$u7" "$r7" "$purple")   # 7d quota bar → purple

# ---------------------------------------------------------------------------
# 🤑 Cost  +  🔮 churn
# ---------------------------------------------------------------------------
cost_seg=""
if [ -n "$cost" ]; then
    cost_seg="${sep}${yellow}🤑 \$$(printf '%.2f' "$cost")${reset}"
else
    cost_seg="${sep}${comment}${dim}🤑 \$0.00${reset}"
fi

churn_seg=""
if [ "$added" != "0" ] || [ "$removed" != "0" ]; then
    churn_seg="${sep}🔮 ${green}+${added}${reset}${comment}/${reset}${red}-${removed}${reset}"
else
    churn_seg="${sep}${comment}${dim}🔮 +0/-0${reset}"
fi

# ---------------------------------------------------------------------------
# Render
#   line 1 — identity & config:  💧 dir · 🌿 git · 💎 model · ⚡ effort
#   line 2 — usage gauges + accounting:  🔥 ctx · 🔋 5h · 📅 7d · 🤑 cost · 🔮 churn
# The three gauges sit together so they read as one row of color-coded bars.
# ---------------------------------------------------------------------------
line1="${dir_seg}${git_seg}${model_seg}${effort_seg}"
line2="${ctx_seg}${rl5_seg}${rl7_seg}${cost_seg}${churn_seg}"
line2="${line2#"$sep"}"   # drop the leading separator on the wrapped line

if [ -n "$line2" ]; then
    printf '%s\n%s\n' "$line1" "$line2"
else
    printf '%s\n' "$line1"
fi
