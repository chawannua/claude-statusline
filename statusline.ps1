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
$GLYPH_UP     = [char]0x2191  # up arrow (commits ahead)
$GLYPH_DOWN   = [char]0x2193  # down arrow (commits behind)
$GLYPH_TIMER  = [char]0x23F1  # stopwatch (session time)
$GLYPH_WARN   = [char]0x26A0  # warning sign (7d quota >= 85%)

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

# 3. Git Status (cached for a few seconds per directory; git is the slowest part)
$gitCacheTtl = 3
if (-not [string]::IsNullOrEmpty($env:CLAUDE_STATUSLINE_GIT_TTL)) {
    $ttlParsed = 0
    $gitCacheTtl = if ([int]::TryParse($env:CLAUDE_STATUSLINE_GIT_TTL, [ref]$ttlParsed) -and $ttlParsed -ge 0) { $ttlParsed } else { 0 }
}

function Get-GitInfo([string]$dir) {
    # Returns @(inRepo, branch, hash, dirty, ahead, behind) as strings
    # Cast to string: when git prints nothing, "$null -notmatch" would be falsy
    $isGit = [string](git -C $dir rev-parse --is-inside-work-tree 2>$null)
    if ($isGit -notmatch "true") { return @("0", "", "", "0", "", "") }
    $branch = (git -C $dir symbolic-ref --short -q HEAD 2>$null | Out-String).Trim()
    if (-not $branch) { $branch = "detached" }
    $hash = (git -C $dir rev-parse --short HEAD 2>$null | Out-String).Trim()
    $status = (git -C $dir status --porcelain 2>$null | Out-String).Trim()
    $dirty = if ($status) { "1" } else { "0" }
    $ahead = ""; $behind = ""
    # "behind<TAB>ahead" relative to the upstream branch, if one is set
    $counts = (git -C $dir rev-list --left-right --count '@{upstream}...HEAD' 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -eq 0 -and $counts -match '^(\d+)\s+(\d+)$') {
        $behind = $matches[1]; $ahead = $matches[2]
    }
    return @("1", $branch, $hash, $dirty, $ahead, $behind)
}

function Get-GitCacheDir {
    # Per-user location only (never a shared temp folder)
    $base = $env:LOCALAPPDATA
    if (-not $base) { $base = $env:XDG_CACHE_HOME }
    if (-not $base -and $HOME) { $base = Join-Path $HOME ".cache" }
    if (-not $base) { return $null }
    $dir = Join-Path $base "claude-statusline"
    try {
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force -ErrorAction Stop | Out-Null }
        $item = Get-Item -LiteralPath $dir -Force -ErrorAction Stop
        # Refuse anything that is not a plain directory (symlink / junction / file)
        if (-not $item.PSIsContainer) { return $null }
        if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { return $null }
        # pwsh on Linux/macOS: keep the folder private (Windows LOCALAPPDATA is already per-user)
        if ((Get-Variable IsWindows -ErrorAction SilentlyContinue) -and -not $IsWindows) { chmod 700 $dir 2>$null }
        return $dir
    } catch { return $null }
}

function Get-GitInfoCached([string]$dir) {
    if ($gitCacheTtl -le 0) { return Get-GitInfo $dir }
    $cacheDir = Get-GitCacheDir
    if (-not $cacheDir) { return Get-GitInfo $dir }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $keyBytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($dir.ToLowerInvariant()))
    $key = -join ($keyBytes[0..7] | ForEach-Object { $_.ToString("x2") })
    $cacheFile = Join-Path $cacheDir "git-$key"
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $sepChar = [char]0x1F
    try {
        if (Test-Path -LiteralPath $cacheFile -PathType Leaf) {
            $fi = Get-Item -LiteralPath $cacheFile -Force
            if (-not ($fi.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                $lines = @([System.IO.File]::ReadAllLines($cacheFile, [System.Text.Encoding]::UTF8))
                $ts = [int64]0
                if ($lines.Count -eq 2 -and $lines[0] -match '^\d{1,12}$' -and [int64]::TryParse($lines[0], [ref]$ts)) {
                    $age = $now - $ts
                    $fields = $lines[1].Split($sepChar)
                    if ($age -ge 0 -and $age -lt $gitCacheTtl -and $fields.Count -eq 6) { return $fields }
                }
            }
        }
    } catch {}
    $info = Get-GitInfo $dir
    try {
        $tmp = Join-Path $cacheDir (".tmp." + [guid]::NewGuid().ToString("N"))
        [System.IO.File]::WriteAllText($tmp, "$now`n$($info -join $sepChar)`n", (New-Object System.Text.UTF8Encoding($false)))
        [System.IO.File]::Copy($tmp, $cacheFile, $true)
        [System.IO.File]::Delete($tmp)
    } catch {
        if ($tmp -and (Test-Path -LiteralPath $tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
    return $info
}

$gitPart = ""
if ($workDir -and (Test-Path -LiteralPath $workDir)) {
    try {
        $g = Get-GitInfoCached $workDir
        if ($g[0] -eq "1") {
            $dirtyMark = if ($g[3] -eq "1") { "${C_WARN}*${RESET}" } else { "" }
            $gitPart = "${C_SLATE}${GLYPH_GIT} $($g[1])${dirtyMark}${RESET}"
            if ($g[4] -match '^\d+$' -and [int]$g[4] -gt 0) { $gitPart += " ${C_GREEN}${GLYPH_UP}$($g[4])${RESET}" }
            if ($g[5] -match '^\d+$' -and [int]$g[5] -gt 0) { $gitPart += " ${C_ALERT}${GLYPH_DOWN}$($g[5])${RESET}" }
            if ($g[2]) { $gitPart += " ${C_MUTED}($($g[2]))${RESET}" }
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

# 5b. Session time & burn rate ($/h shown once the session is at least 5 minutes old)
$timePart = ""
if ($payload.cost -and $null -ne $payload.cost.total_duration_ms) {
    $durMs = 0.0
    if ([double]::TryParse([string]$payload.cost.total_duration_ms, [System.Globalization.NumberStyles]::Float, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$durMs) -and $durMs -gt 0) {
        $totalMin = [int][math]::Floor($durMs / 60000)
        $h = [int][math]::Floor($totalMin / 60); $m = $totalMin % 60
        $durFmt = if ($h -gt 0) { "${h}h ${m}m" } elseif ($m -gt 0) { "${m}m" } else { "<1m" }
        $timePart = "${C_MUTED}${GLYPH_TIMER} ${C_WHITE}${durFmt}${RESET}"
        if ($durMs -ge 300000 -and $payload.cost.total_cost_usd -and [double]$payload.cost.total_cost_usd -gt 0) {
            $rate = [double]$payload.cost.total_cost_usd / ($durMs / 3600000.0)
            $rateFmt = $rate.ToString("0.00", [System.Globalization.CultureInfo]::InvariantCulture)
            $timePart += " ${C_MUTED}${GLYPH_SEP}${RESET} ${C_WARN}`$${rateFmt}/h${RESET}"
        }
    }
}

# Build Line 1
$line1Parts = @($modelPart, $dirPart, $gitPart)
if ($sessionPart) { $line1Parts += $sessionPart }
if ($costPart) { $line1Parts += $costPart }
if ($timePart) { $line1Parts += $timePart }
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
    $warn7 = if ($pct -ge 85.0) { "${C_ALERT}${BOLD}${GLYPH_WARN}${RESET} " } else { "" }
    $line2Parts += "${warn7}${C_MUTED}7d:${RESET} ${bar} ${cVal}$([math]::Round($pct, 1))%${RESET}${resetStr}"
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
