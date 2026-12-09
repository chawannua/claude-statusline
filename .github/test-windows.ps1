param([string]$Exe = "powershell")
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$script = (Resolve-Path "$PSScriptRoot\..\statusline.ps1").Path
$fails = 0

& $Exe -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' | ForEach-Object { Write-Host "Shell: $Exe $_" }

function Invoke-SL([string]$json, [hashtable]$envs = @{}) {
    foreach ($k in $envs.Keys) { Set-Item "env:$k" $envs[$k] }
    $tmpIn = [System.IO.Path]::GetTempFileName()
    [System.IO.File]::WriteAllText($tmpIn, $json)
    $out = cmd /c "$Exe -NoProfile -ExecutionPolicy Bypass -File `"$script`" < `"$tmpIn`""
    foreach ($k in $envs.Keys) { Remove-Item "env:$k" -ErrorAction SilentlyContinue }
    return (($out | Out-String) -replace "$([char]27)\[[0-9;]*m", "").Trim()
}
function Check([string]$name, [string]$text, [string]$pattern, [switch]$Not) {
    $ok = if ($Not) { $text -notmatch $pattern } else { $text -match $pattern }
    if ($ok) { Write-Host "PASS  $name" } else { Write-Host "FAIL  $name`n      pattern: $pattern`n      output : $text"; $script:fails++ }
}

# Test repos: w is 1 ahead and 1 behind its upstream
$root = Join-Path $env:RUNNER_TEMP "sl"
New-Item -ItemType Directory -Force $root | Out-Null
Push-Location $root
git init -q --bare o.git
git clone -q o.git w 2>$null
Push-Location w
git -c user.email=a@b -c user.name=a commit -q --allow-empty -m 1
git push -q origin HEAD 2>$null
git -c user.email=a@b -c user.name=a commit -q --allow-empty -m 2
Pop-Location
git clone -q o.git o2 2>$null
Push-Location o2
git -c user.email=a@b -c user.name=a commit -q --allow-empty -m x
git push -q origin HEAD 2>$null
Pop-Location
Push-Location w; git fetch -q; Pop-Location
New-Item -ItemType Directory -Force (Join-Path $root "plain") | Out-Null
Pop-Location

$w = (Join-Path $root "w") -replace '\\', '\\'
$plain = (Join-Path $root "plain") -replace '\\', '\\'
$base = '{"model":{"display_name":"Opus 5.5"},"workspace":{"current_dir":"DIR"},"session_name":"Demo","version":"2.1.340","cost":{"total_cost_usd":4.49,"total_duration_ms":DUR,"total_lines_added":92,"total_lines_removed":13},"context_window":{"used_percentage":36,"total_input_tokens":143073,"context_window_size":1000000},"rate_limits":{"five_hour":{"used_percentage":18},"seven_day":{"used_percentage":SEVEN,"resets_at":1999999999}}}'
function J($dir, $dur = 2619942, $seven = 94) { $base.Replace("DIR", $dir).Replace("DUR", "$dur").Replace("SEVEN", "$seven") }

$o = Invoke-SL (J $w)
Write-Host "---- sample output ----`n$o`n-----------------------"
Check "ahead/behind arrows" $o ("$([char]0x2191)1 $([char]0x2193)1")
Check "session time + rate" $o ("$([char]0x23F1) 43m .* \`$6\.17/h")
Check "7d warning at 94%" $o ("$([char]0x26A0) 7d:")
Check "version badge" $o "claude v2\.1\.340"
Check "lines diff" $o "\+92/-13"

$cacheDir = Join-Path $env:LOCALAPPDATA "claude-statusline"
Check "cache file in LOCALAPPDATA" ((Get-ChildItem $cacheDir -Filter "git-*" -ErrorAction SilentlyContinue | Measure-Object).Count) "^[1-9]"

$o = Invoke-SL (J $w 180000 50)
Check "short session: no rate" $o '/h' -Not
Check "short session: 3m" $o ("$([char]0x23F1) 3m")
Check "7d 50%: no warning" $o ([string][char]0x26A0) -Not

$o = Invoke-SL (J $plain)
Check "non-repo shows (local)" $o "\(local\)"

# Corrupt / malicious cache entries must not be trusted
Get-ChildItem $cacheDir -Filter "git-*" | ForEach-Object {
    [System.IO.File]::WriteAllText($_.FullName, "x[`$(New-Item $env:RUNNER_TEMP\PWNED)]`nFAKE`n")
}
$o = Invoke-SL (J $w)
Invoke-SL (J $plain) | Out-Null
Check "corrupt cache ignored" $o "FAKE" -Not
Check "corrupt cache: real branch shown" $o ("$([char]0x2191)1")
Check "no code ran from cache" ([string](Test-Path "$env:RUNNER_TEMP\PWNED")) "False"
Check "corrupt cache file was replaced" ((Get-ChildItem $cacheDir -Filter "git-*" | ForEach-Object { [System.IO.File]::ReadAllText($_.FullName) }) -join "|") "FAKE" -Not

# Non-ASCII branch name survives the cache round-trip
$br = "f$([char]0x00EB)at"
Push-Location (Join-Path $root "w"); git checkout -q -b $br; Write-Host "branch now: $(git branch --show-current)"; Pop-Location
Start-Sleep -Seconds 4   # let the 3s cache entry expire
$o1 = Invoke-SL (J $w)
$o2 = Invoke-SL (J $w)
Check "non-ASCII branch (fresh)" $o1 ([regex]::Escape($br))
Check "non-ASCII branch (cached)" $o2 ([regex]::Escape($br))

# Empty TTL keeps the default cache (same as bash)
$o = Invoke-SL (J $w) @{ CLAUDE_STATUSLINE_GIT_TTL = "" }
Check "empty TTL still works" $o ([regex]::Escape($br))

Push-Location (Join-Path $root "w"); git checkout -q --detach; Pop-Location
$o = Invoke-SL (J $w) @{ CLAUDE_STATUSLINE_GIT_TTL = "0" }
Check "detached HEAD" $o "detached"

$o = Invoke-SL ""
Check "empty input prints nothing" "[$o]" '^\[\]$'

$sw = [Diagnostics.Stopwatch]::StartNew(); 1..5 | ForEach-Object { Invoke-SL (J $plain) @{ CLAUDE_STATUSLINE_GIT_TTL = "0" } | Out-Null }; $t0 = $sw.ElapsedMilliseconds
$sw.Restart(); 1..5 | ForEach-Object { Invoke-SL (J $plain) | Out-Null }; $t1 = $sw.ElapsedMilliseconds
Write-Host "Timing (5 runs): no cache ${t0}ms, cache ${t1}ms"

if ($fails -gt 0) { Write-Host "$fails check(s) failed"; exit 1 } else { Write-Host "All checks passed" }
