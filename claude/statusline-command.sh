#!/bin/bash
# Minimalistic status line: model name + cwd + git branch + context usage bar (no percentage shown)

input=$(cat)

model=$(echo "$input" | jq -r '.model.display_name')
cwd_raw=$(echo "$input" | jq -r '.workspace.current_dir')
used=$(echo "$input" | jq -r '.context_window.used_percentage // 0')
used_int=$(printf '%.0f' "$used" 2>/dev/null || echo 0)

# current directory: last path component only, "~" if exactly at $HOME
if [ "$cwd_raw" = "$HOME" ]; then
    dir="~"
else
    dir=$(basename "$cwd_raw")
fi

# current git branch, if inside a git repo (silently omitted otherwise)
branch=$(git -C "$cwd_raw" --no-optional-locks branch --show-current 2>/dev/null)

bar_len=10
filled=$(( used_int * bar_len / 100 ))
[ "$filled" -gt "$bar_len" ] && filled=$bar_len
empty=$(( bar_len - filled ))

# color of the filled portion shifts from calm blue -> amber -> red as usage grows
if [ "$used_int" -lt 50 ]; then
    fill_color='\033[38;5;38m'   # teal/blue
elif [ "$used_int" -lt 80 ]; then
    fill_color='\033[38;5;179m'  # amber
else
    fill_color='\033[38;5;167m'  # red
fi
empty_color='\033[38;5;238m'    # dim gray
reset='\033[0m'
model_color='\033[38;5;110m'    # soft blue
dir_color='\033[38;5;109m'      # dim teal
branch_color='\033[38;5;108m'   # dim sage green

filled_bar=""
for ((i = 0; i < filled; i++)); do filled_bar="${filled_bar}━"; done
empty_bar=""
for ((i = 0; i < empty; i++)); do empty_bar="${empty_bar}╌"; done

# colors for the rate-limit headroom segments (same palette as the context bar)
teal_color='\033[38;5;38m'
amber_color='\033[38;5;179m'
red_color='\033[38;5;167m'
bold='\033[1m'
unbold='\033[22m'
divider="   ${empty_color}│${reset}   "

# format a countdown given a number of seconds as "Xd" / "XhYm" / "Xm"
format_countdown() {
    local secs=$1
    [ "$secs" -lt 0 ] && secs=0
    if [ "$secs" -ge 86400 ]; then
        echo "$(( secs / 86400 ))d"
    elif [ "$secs" -ge 3600 ]; then
        echo "$(( secs / 3600 ))h$(( (secs % 3600) / 60 ))m"
    else
        local m=$(( secs / 60 ))
        [ "$m" -lt 1 ] && m=1
        echo "${m}m"
    fi
}

# pick a color by % remaining: teal >=50% left, amber 20-49% left, red <20% left
headroom_color() {
    local left=$1
    if [ "$left" -ge 50 ]; then
        echo "$teal_color"
    elif [ "$left" -ge 20 ]; then
        echo "$amber_color"
    else
        echo "$red_color"
    fi
}

# Resolve a "resets_at" value to a Unix epoch (seconds), echoed on stdout.
# Accepts either a bare epoch number or an ISO 8601 UTC timestamp
# (e.g. "2026-08-30T23:00:00Z" or "...+00:00", with optional fractional seconds).
# Prints nothing and returns non-zero if the value can't be parsed as either shape;
# all failures are silent (no stderr leakage from date/arithmetic).
parse_reset_epoch() {
    local val="$1"
    [ -z "$val" ] && return 1

    if [[ "$val" =~ ^[0-9]+$ ]]; then
        echo "$val"
        return 0
    fi

    # normalize: drop fractional seconds, map a "+00:00" offset to "Z"
    local clean
    clean=$(printf '%s' "$val" | sed -E 's/\.[0-9]+//; s/\+00:00$/Z/')

    local epoch
    epoch=$(TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%SZ" "$clean" +%s 2>/dev/null)
    # GNU date (Linux) has no -j; fall back to -d
    [ -z "$epoch" ] && epoch=$(date -d "$clean" +%s 2>/dev/null)
    if [ -z "$epoch" ] || ! [[ "$epoch" =~ ^[0-9]+$ ]]; then
        return 1
    fi
    echo "$epoch"
    return 0
}

now_epoch=$(date +%s)

# Claude subscription rate limits (5-hour and 7-day rolling windows). These fields
# are only present for subscribers after the first API response, so every value is
# read defensively and the whole segment is omitted if its data is missing.
five_used=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
five_reset=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
week_used=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
week_reset=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')

five_segment=""
if [ -n "$five_used" ]; then
    five_left=$(awk -v u="$five_used" 'BEGIN{v=100-u; if (v<0) v=0; printf "%.0f", v}')
    five_color=$(headroom_color "$five_left")
    five_str="${five_left}% left"
    five_reset_epoch=$(parse_reset_epoch "$five_reset")
    if [ -n "$five_reset_epoch" ]; then
        five_cd=$(format_countdown $(( five_reset_epoch - now_epoch )) 2>/dev/null)
        [ -n "$five_cd" ] && five_str="${five_str} · ${five_cd}"
    fi
    five_segment="${bold}${five_color}5h:${unbold}${five_color} ${five_str}${reset}"
fi

week_segment=""
if [ -n "$week_used" ]; then
    week_left=$(awk -v u="$week_used" 'BEGIN{v=100-u; if (v<0) v=0; printf "%.0f", v}')
    week_color=$(headroom_color "$week_left")
    week_str="${week_left}% left"
    week_reset_epoch=$(parse_reset_epoch "$week_reset")
    if [ -n "$week_reset_epoch" ]; then
        week_cd=$(format_countdown $(( week_reset_epoch - now_epoch )) 2>/dev/null)
        [ -n "$week_cd" ] && week_str="${week_str} · ${week_cd}"
    fi
    week_segment="${bold}${week_color}7d:${unbold}${week_color} ${week_str}${reset}"
fi

# Fable weekly window: not in the statusline JSON, only in the usage API's limits[].
# Cached for 5 min and refreshed in the background so rendering never waits on the network.
fable_cache="$HOME/.claude/cache/statusline-usage.json"
fable_age=$(( now_epoch - $(stat -c %Y "$fable_cache" 2>/dev/null || echo 0) ))
if [ "$fable_age" -gt 300 ]; then
    (
        tok=$(jq -r '.claudeAiOauth.accessToken // empty' "$HOME/.claude/.credentials.json" 2>/dev/null)
        [ -z "$tok" ] && exit 0
        tmp="${fable_cache}.$$"
        if curl -sf -m 10 https://api.anthropic.com/api/oauth/usage \
            -H "Authorization: Bearer $tok" -H "anthropic-beta: oauth-2025-04-20" \
            -o "$tmp" && jq -e . "$tmp" >/dev/null 2>&1; then
            mv "$tmp" "$fable_cache"
        else
            rm -f "$tmp"; touch "$fable_cache"  # back off 5 min on failure
        fi
    ) >/dev/null 2>&1 &
    disown 2>/dev/null
fi

fable_segment=""
fable_row=$(jq -c '[.limits[]? | select(.scope.model.display_name == "Fable")][0] // empty' "$fable_cache" 2>/dev/null)
if [ -n "$fable_row" ]; then
    fable_used=$(echo "$fable_row" | jq -r '.percent // empty')
    fable_reset=$(echo "$fable_row" | jq -r '.resets_at // empty')
fi
if [ -n "$fable_used" ]; then
    fable_left=$(awk -v u="$fable_used" 'BEGIN{v=100-u; if (v<0) v=0; printf "%.0f", v}')
    fable_color=$(headroom_color "$fable_left")
    fable_str="${fable_left}% left"
    fable_reset_epoch=$(parse_reset_epoch "$fable_reset")
    if [ -n "$fable_reset_epoch" ]; then
        fable_cd=$(format_countdown $(( fable_reset_epoch - now_epoch )) 2>/dev/null)
        [ -n "$fable_cd" ] && fable_str="${fable_str} · ${fable_cd}"
    fi
    fable_segment="${bold}${fable_color}Fable:${unbold}${fable_color} ${fable_str}${reset}"
fi

line="${dir_color}[${dir}]${reset}"
[ -n "$branch" ] && line="${line}  ${branch_color}(${branch})${reset}"
line="${line}  ${model_color}${model}${reset}"
line="${line}  ${fill_color}${filled_bar}${empty_color}${empty_bar}${reset}"
[ -n "$five_segment" ] && line="${line}${divider}${five_segment}"
[ -n "$week_segment" ] && line="${line}${divider}${week_segment}"
[ -n "$fable_segment" ] && line="${line}${divider}${fable_segment}"

printf "%b\n" "$line"
