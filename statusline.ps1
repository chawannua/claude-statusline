#Requires -Version 5.1
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

try {
    $rawInput = [Console]::In.ReadToEnd()
    if (-not $rawInput -and $input) { $rawInput = $input | Out-String }
    if ([string]::IsNullOrWhiteSpace($rawInput)) { exit 0 }
    $payload = $rawInput | ConvertFrom-Json
} catch { exit 0 }

# --- Vivid High-Contrast Palette (matte black friendly, no pastels) ---
$ESC      = [char]27
$RESET    = "$ESC[0m"
$BOLD     = "$ESC[1m"
$C_CLAUDE = "$ESC[38;2;0;229;255m"    # Vivid cyan (primary, ctx bar)
$C_FROST  = "$ESC[38;2;58;141;255m"   # Vivid blue (5h bar)
$C_SLATE  = "$ESC[38;2;255;140;0m"    # Vivid orange (folder, git, 7d bar)
$C_MUTED  = "$ESC[38;2;150;150;150m"  # Neutral gray (labels, separators)
$C_DARK   = "$ESC[38;2;55;55;55m"     # Empty bar segments
$C_WHITE  = "$ESC[38;2;255;255;255m"  # Pure white
$C_WARN   = "$ESC[38;2;255;214;10m"   # Vivid yellow (cost, >=65%)
$C_ALERT  = "$ESC[38;2;255;59;78m"    # Vivid red (>=85%)
$C_GREEN  = "$ESC[38;2;43;224;74m"    # Vivid green (+lines)
$C_RED    = "$ESC[38;2;255;59;78m"    # Vivid red (-lines)
$C_SESSION = "$ESC[38;2;0;229;255m"   # Session name (vivid cyan)

$GLYPH_CLAUDE = [char]0x25C6  # ◆
$GLYPH_SEP    = [char]0x00B7  # ·
$GLYPH_BAR    = [char]0x2501  # ━
$GLYPH_GIT    = [char]0x2387  # ⎇

$C_SEP = " ${C_MUTED}${GLYPH_SEP}${RESET} "

function Format-Number($num) {
    if ($null -eq $num -or $num -le 0) { return "0" }
    if ($num -ge 1000000) { return "$([math]::Round($num / 1000000.0, 1))M" }
    elseif ($num -ge 1000) { return "$([math]::Round($num / 1000.0, 1))k" }
    else { return "$num" }
}

function Get-ResetTimeStrs([int64]$unixSeconds, [bool]$is7Day) {
    if (-not $unixSeconds) { return @{ Abs = ""; Rel = "" } }
    $target = [DateTimeOffset]::FromUnixTimeSeconds($unixSeconds)
    $now = [DateTimeOffset]::UtcNow
    $diff = $target - $now
    
    $localTime = $target.ToLocalTime()
    $absFmt = if ($is7Day) { 'ddd HH:mm' } else { 'HH:mm' }
    $timeAbs = $localTime.ToString($absFmt)
    
    $timeRel = ""
    if ($diff.TotalSeconds -le 0) { 
        $timeRel = "now" 
    } elseif ($diff.TotalMinutes -lt 1) { 
        $timeRel = "in <1m" 
    } else {
        $parts = @()
        if ($diff.Days -gt 0) {
            $parts += "$($diff.Days)d"
            if ($diff.Hours -gt 0) { $parts += "$($diff.Hours)h" }
        } elseif ($diff.Hours -gt 0) {
            $parts += "$($diff.Hours)h"
            if ($diff.Minutes -gt 0) { $parts += "$($diff.Minutes)m" }
        } else {
            $parts += "$($diff.Minutes)m"
        }
        $timeRel = "in " + ($parts -join ' ')
    }
    
    return @{ Abs = $timeAbs; Rel = $timeRel }
}

function Get-Bar([double]$pct, [int]$width = 10, $activeColor = $C_CLAUDE) {
    $p = [math]::Max(0, [math]::Min(100, $pct))
    $filled = [int][math]::Round(($p / 100.0) * $width)
    if ($filled -gt $width) { $filled = $width }
    if ($filled -lt 0) { $filled = 0 }
    $empty = $width - $filled
    
    $col = if ($p -ge 85.0) { $C_ALERT } elseif ($p -ge 65.0) { $C_WARN } else { $activeColor }
    $fStr = [string]$GLYPH_BAR * $filled
    $eStr = [string]$GLYPH_BAR * $empty
    return "${col}${fStr}${C_DARK}${eStr}${RESET}"
}

# 1. Model & Reasoning Effort
$modelName = "Claude"
if ($payload.model -is [string]) {
    $modelName = $payload.model
} elseif ($payload.model) {
    if ($payload.model.display_name) { $modelName = $payload.model.display_name }
    elseif ($payload.model.id) { $modelName = $payload.model.id }
}

function Get-EffortString($val) {
    if ($null -eq $val) { return "" }
    if ($val -is [string]) {
        if ($val -match 'level=([^;}]+)') { return $matches[1].Trim() }
        return $val.Trim()
    }
    if ($val -is [psobject] -or $val -is [hashtable]) {
        if ($val.level) { return [string]$val.level }
        if ($val.Level) { return [string]$val.Level }
        if ($val.effort) { return [string]$val.effort }
        if ($val.effortLevel) { return [string]$val.effortLevel }
    }
    return ""
}

# Extract Effort Level from payload or settings.json
$effort = ""
if ($payload.effort) { $effort = Get-EffortString $payload.effort }
elseif ($payload.model -is [psobject] -and $payload.model.effort) { $effort = Get-EffortString $payload.model.effort }
elseif ($payload.model -is [psobject] -and $payload.model.effort_level) { $effort = Get-EffortString $payload.model.effort_level }

$homeDir = $env:USERPROFILE
if (-not $effort -and $homeDir) {
    try {
        $settingsPath = Join-Path $homeDir ".claude\settings.json"
        if (Test-Path $settingsPath) {
            $sData = Get-Content -Raw $settingsPath | ConvertFrom-Json
            if ($sData.modelSettings) {
                foreach ($prop in $sData.modelSettings.PSObject.Properties) {
                    if ($prop.Value.effortLevel) {
                        $effort = [string]$prop.Value.effortLevel
                        break
                    }
                }
            }
        }
    } catch {}
}

$paramText = ""
if ($payload.model -is [psobject] -and $payload.model.param_summary) {
    $paramText = [string]$payload.model.param_summary
}

$summaryItems = @()
if ($paramText) { $summaryItems += $paramText }
if ($effort) {
    $capEffort = (Get-Culture).TextInfo.ToTitleCase($effort.ToLower())
    if ($paramText -notmatch $capEffort) {
        $summaryItems += $capEffort
    }
}

$modelSummary = ""
if ($summaryItems.Count -gt 0) {
    $modelSummary = " ${C_MUTED}($($summaryItems -join " $GLYPH_SEP "))${RESET}"
}
$modelPart = "${C_CLAUDE}${GLYPH_CLAUDE} ${C_WHITE}${BOLD}${modelName}${RESET}${modelSummary}"

# 2. Workspace Directory
$workDir = ""
if ($payload.workspace -and $payload.workspace.current_dir) { $workDir = $payload.workspace.current_dir }
elseif ($payload.cwd) { $workDir = $payload.cwd }

$dirDisplay = "workspace"
if ($workDir) {
    if ($homeDir -and $workDir.StartsWith($homeDir, [System.StringComparison]::OrdinalIgnoreCase)) {
        $sub = $workDir.Substring($homeDir.Length)
        $dirDisplay = if ([string]::IsNullOrWhiteSpace($sub)) { "~" } else { "~" + $sub }
    } else {
        try { $dirDisplay = Split-Path -Path $workDir -Leaf } catch { $dirDisplay = $workDir }
    }
}
$dirPart = "${C_SLATE}${dirDisplay}${RESET}"

# 3. Git Status
$gitPart = ""
if ($workDir -and (Test-Path $workDir)) {
    try {
        $isGit = git -C $workDir rev-parse --is-inside-work-tree 2>$null
        if ($isGit -match "true") {
            $branch = (git -C $workDir branch --show-current 2>$null | Out-String).Trim()
            $hash = (git -C $workDir rev-parse --short HEAD 2>$null | Out-String).Trim()
            $status = (git -C $workDir status --porcelain 2>$null | Out-String).Trim()
            $dirtyMark = if ($status) { "${C_WARN}*${RESET}" } else { "" }
            $gitPart = "${C_SLATE}${GLYPH_GIT} ${branch}${dirtyMark}${RESET}"
            if ($hash) { $gitPart += " ${C_MUTED}(${hash})${RESET}" }
        }
    } catch {}
}
if (-not $gitPart) {
    $gitPart = "${C_MUTED}(local)${RESET}"
}

# 4. Session Name
$sessionPart = ""
if ($payload.session_name) {
    $sessionPart = "${C_SESSION}[$($payload.session_name)]${RESET}"
}

# 5. Cost
$costPart = ""
if ($payload.cost -and $null -ne $payload.cost.total_cost_usd) {
    $costVal = [double]$payload.cost.total_cost_usd
    if ($costVal -gt 0) {
        $costPart = "${C_WARN}`$$([math]::Round($costVal, 3))${RESET}"
    }
}

# 6. Diffs
$diffPart = ""
if ($payload.cost -and ($null -ne $payload.cost.total_lines_added -or $null -ne $payload.cost.total_lines_removed)) {
    $add = if ($payload.cost.total_lines_added) { $payload.cost.total_lines_added } else { 0 }
    $rem = if ($payload.cost.total_lines_removed) { $payload.cost.total_lines_removed } else { 0 }
    if ($add -gt 0 -or $rem -gt 0) {
        $diffPart = "${C_GREEN}+$add${RESET}${C_MUTED}/${RESET}${C_RED}-$rem${RESET}"
    }
}

# Build Line 1 (Time removed per user request)
$line1Parts = @($modelPart, $dirPart, $gitPart)
if ($sessionPart) { $line1Parts += $sessionPart }
if ($costPart) { $line1Parts += $costPart }
if ($diffPart) { $line1Parts += $diffPart }
$line1 = ($line1Parts -join $C_SEP)

# --- LINE 2: Context Window & Rate Limits ---
$line2Parts = @()

# Context Window
if ($payload.context_window) {
    $ctxUsed = 0.0
    $inTok = $null
    $maxTok = $null
    if ($payload.context_window -is [double] -or $payload.context_window -is [int]) {
        $ctxUsed = [double]$payload.context_window
    } elseif ($payload.context_window -is [psobject]) {
        if ($null -ne $payload.context_window.used_percentage) {
            $ctxUsed = [double]$payload.context_window.used_percentage
        }
        $inTok = $payload.context_window.total_input_tokens
        $maxTok = $payload.context_window.context_window_size
    }
    $bar = Get-Bar -pct $ctxUsed -width 10 -activeColor $C_CLAUDE
    $cVal = if ($ctxUsed -ge 85.0) { $C_ALERT } elseif ($ctxUsed -ge 65.0) { $C_WARN } else { $C_CLAUDE }
    
    $tokStr = ""
    if ($null -ne $inTok -and $null -ne $maxTok) {
        $tokStr = " ${C_MUTED}(In: ${C_CLAUDE}$(Format-Number $inTok)${C_MUTED} / $(Format-Number $maxTok))${RESET}"
    }
    $line2Parts += "${C_MUTED}ctx:${RESET} ${bar} ${cVal}$([math]::Round($ctxUsed, 1))%${RESET}${tokStr}"
}

# 5-Hour Rate Limit
if ($payload.rate_limits -and $payload.rate_limits.five_hour) {
    $pct = 0.0
    $resetsAt = $null
    if ($payload.rate_limits.five_hour -is [double] -or $payload.rate_limits.five_hour -is [int]) {
        $pct = [double]$payload.rate_limits.five_hour
    } elseif ($payload.rate_limits.five_hour -is [psobject]) {
        if ($null -ne $payload.rate_limits.five_hour.used_percentage) {
            $pct = [double]$payload.rate_limits.five_hour.used_percentage
        }
        $resetsAt = $payload.rate_limits.five_hour.resets_at
    }
    $bar = Get-Bar -pct $pct -width 8 -activeColor $C_FROST
    $cVal = if ($pct -ge 85.0) { $C_ALERT } elseif ($pct -ge 65.0) { $C_WARN } else { $C_FROST }
    $resetStr = ""
    if ($resetsAt) {
        $rStrs = Get-ResetTimeStrs $resetsAt $false
        $resetStr = " ${C_MUTED}($($rStrs.Abs) ${GLYPH_SEP} $($rStrs.Rel))${RESET}"
    }
    $line2Parts += "${C_MUTED}5h:${RESET} ${bar} ${cVal}$([math]::Round($pct, 1))%${RESET}${resetStr}"
}

# 7-Day Rate Limit
if ($payload.rate_limits -and $payload.rate_limits.seven_day) {
    $pct = 0.0
    $resetsAt = $null
    if ($payload.rate_limits.seven_day -is [double] -or $payload.rate_limits.seven_day -is [int]) {
        $pct = [double]$payload.rate_limits.seven_day
    } elseif ($payload.rate_limits.seven_day -is [psobject]) {
        if ($null -ne $payload.rate_limits.seven_day.used_percentage) {
            $pct = [double]$payload.rate_limits.seven_day.used_percentage
        }
        $resetsAt = $payload.rate_limits.seven_day.resets_at
    }
    $bar = Get-Bar -pct $pct -width 8 -activeColor $C_SLATE
    $cVal = if ($pct -ge 85.0) { $C_ALERT } elseif ($pct -ge 65.0) { $C_WARN } else { $C_SLATE }
    $resetStr = ""
    if ($resetsAt) {
        $rStrs = Get-ResetTimeStrs $resetsAt $true
        $resetStr = " ${C_MUTED}($($rStrs.Abs) ${GLYPH_SEP} $($rStrs.Rel))${RESET}"
    }
    $line2Parts += "${C_MUTED}7d:${RESET} ${bar} ${cVal}$([math]::Round($pct, 1))%${RESET}${resetStr}"
}

# Version Badge
$claudeVersion = ""
if ($payload.version) {
    $claudeVersion = [string]$payload.version
} elseif ($payload.claude_version) {
    $claudeVersion = [string]$payload.claude_version
}

$homeDir = $env:USERPROFILE
if (-not $claudeVersion -and $homeDir) {
    try {
        $lastUpdateFile = Join-Path $homeDir ".claude\.last-update-result.json"
        if (Test-Path $lastUpdateFile) {
            $upJson = Get-Content -Raw $lastUpdateFile -ErrorAction SilentlyContinue | ConvertFrom-Json
            if ($upJson.version_to) { $claudeVersion = [string]$upJson.version_to }
        }
    } catch {}
}

if (-not $claudeVersion -and $env:APPDATA) {
    try {
        $pkgFile = Join-Path $env:APPDATA "npm\node_modules\@anthropic-ai\claude-code\package.json"
        if (Test-Path $pkgFile) {
            $pkgJson = Get-Content -Raw $pkgFile -ErrorAction SilentlyContinue | ConvertFrom-Json
            if ($pkgJson.version) { $claudeVersion = [string]$pkgJson.version }
        }
    } catch {}
}

$versionBadge = if ($claudeVersion) { "${C_CLAUDE}claude v${claudeVersion}${RESET}" } else { "${C_CLAUDE}claude${RESET}" }
$line2Parts += $versionBadge
$line2 = ($line2Parts -join $C_SEP)

Write-Output $line1
Write-Output $line2
