# Print Rocket League Tracker Network profile URLs for every player in a replay.
#
# Windows version. Needs only the PowerShell that comes with Windows. Start it through
# tracker_urls.cmd, which works from any shell and whatever the execution policy is.
# tracker_urls.sh is the Linux version: keep the behaviour of the two the same.

$ErrorActionPreference = 'Stop'

$Usage = @'
usage: tracker_urls [replay] [--json] [--open] [--demos <folder>]

  replay            path, file name or replay ID; the first characters are enough
                    if only one replay matches (default: the newest replay)
  --json            print JSON
  --open            also open the profiles in the default browser
  --demos <folder>  folder with the replays
'@

# Platform name in the replay -> tracker slug, label. "Dingo" is Xbox's internal name
# and "NNX" is the Switch's.
$Platforms = @{
    Steam  = 'steam', 'Steam'
    Epic   = 'epic', 'Epic'
    PS4    = 'psn', 'PlayStation'
    PS5    = 'psn', 'PlayStation'
    Dingo  = 'xbl', 'Xbox'
    NNX    = 'switch', 'Switch'
    OldNNX = 'switch', 'Switch'
    Switch = 'switch', 'Switch'
}

# --- Reading the replay header ---------------------------------------------------------

function Step-Bytes([long]$n) {
    # Returns the current position and moves past the next n bytes.
    if ($n -lt 0 -or $script:Pos + $n -gt $script:Data.Length) {
        throw "unexpected data at byte $($script:Pos)"
    }
    $at = $script:Pos
    $script:Pos += $n
    $at
}

function Read-Int { [BitConverter]::ToInt32($script:Data, (Step-Bytes 4)) }

function Read-Text {
    [long]$n = Read-Int
    if ($n -eq 0) { return '' }
    if ($n -gt 0) { return $script:Ansi.GetString($script:Data, (Step-Bytes $n), $n - 1) }
    $n = -2 * $n  # a negative length means UTF-16
    [Text.Encoding]::Unicode.GetString($script:Data, (Step-Bytes $n), $n - 2)
}

function Read-Props([int]$depth) {
    if ($depth -gt 50) { throw 'data is nested too deeply' }
    $out = New-Object Collections.Hashtable ([StringComparer]::Ordinal)
    while ($true) {
        $key = Read-Text
        if ($key -ceq 'None' -or $key -eq '') { return $out }
        $kind = Read-Text
        $size = Read-Int
        $index = Read-Int
        if ($index) { $key = "$key[$index]" }  # fixed-size arrays repeat the key
        $out[$key] = Read-Value $kind $size $depth
    }
}

function Read-Value($kind, $size, $depth) {
    switch -CaseSensitive ($kind) {
        'IntProperty' { return Read-Int }
        'QWordProperty' { return [BitConverter]::ToUInt64($script:Data, (Step-Bytes 8)) }
        'StrProperty' { return Read-Text }
        'NameProperty' { return Read-Text }
        'BoolProperty' { return [bool]$script:Data[(Step-Bytes 1)] }
        'FloatProperty' { [void](Step-Bytes 4); return $null }
        'ByteProperty' {
            $enum = Read-Text
            if ($enum -ceq 'None') { return [int]$script:Data[(Step-Bytes 1)] }
            # Some older replays store the value directly, without the enum type in front.
            if ('OnlinePlatform_Steam', 'OnlinePlatform_PS4' -ccontains $enum) { return $enum }
            return Read-Text
        }
        'ArrayProperty' {
            $count = Read-Int
            $items = New-Object Collections.ArrayList
            for ($i = 0; $i -lt $count; $i++) { [void]$items.Add((Read-Props ($depth + 1))) }
            return , $items
        }
        'StructProperty' { [void](Read-Text); return Read-Props ($depth + 1) }
        default { [void](Step-Bytes $size); return $null }
    }
}

function Read-Header($path) {
    $script:Data = [IO.File]::ReadAllBytes($path)
    $script:Pos = 0
    [void](Step-Bytes 8)  # header size, checksum
    $engine = Read-Int
    $licensee = Read-Int
    if ($engine -ge 866 -and $licensee -ge 18) { [void](Read-Int) }  # net version
    if (-not (Read-Text).StartsWith('TAGame.Replay')) { throw 'not a Rocket League replay' }
    Read-Props 0
}

# --- Players and links -----------------------------------------------------------------

function Get-Url($slug, $id) {
    # Percent-encode everything but plain characters, so that spaces, symbols and
    # non-Latin names survive.
    $safe = -join ([Text.Encoding]::UTF8.GetBytes([string]$id) | ForEach-Object {
            $c = [char]$_
            if ($_ -lt 128 -and $c -cmatch '[A-Za-z0-9_.~-]') { $c } else { '%{0:X2}' -f $_ }
        })
    "https://rocketleague.tracker.network/rocket-league/profile/$slug/$safe/overview"
}

function Get-PsnId($id) {
    # The PlayStation online ID stored in the replay, or '' (not every replay has it).
    $handle = $null
    if ($id['NpId']) { $handle = $id['NpId']['Handle'] }
    if (-not $handle) { return '' }
    $bytes = [BitConverter]::GetBytes([uint64]$handle['Data']) +
        [BitConverter]::GetBytes([uint64]$handle['Data[1]'])
    (-join ($bytes | Where-Object { $_ -lt 128 } | ForEach-Object { [char]$_ })).TrimEnd([char]0)
}

function Get-Player($stats) {
    $id = $stats['PlayerID']
    if (-not $id) { $id = @{} }
    $raw = $stats['Platform']
    if (-not $raw) { $raw = $id['Platform'] }
    $raw = ([string]$raw).Replace('OnlinePlatform_', '')
    $slug, $label = $Platforms[$raw]
    if (-not $slug) { $label = if ($raw) { $raw } else { 'unknown' } }
    $onlineId = $stats['OnlineID']
    if (-not $onlineId) { $onlineId = $id['Uid'] }

    $p = [ordered]@{
        name = [string]$stats['Name']; team = $stats['Team']; platform = $label
        url = $null; note = $null
    }
    if ($slug -eq 'epic') {
        $p.epic_account_id = if ($id['EpicAccountId']) { $id['EpicAccountId'] } else { $null }
    }
    $psn = if ($slug -eq 'psn') { Get-PsnId $id } else { '' }

    if ($stats['bBot']) { $p.platform = 'Bot'; $p.note = 'bot, no profile' }
    elseif (-not $slug) { $p.note = "unsupported platform: $label" }
    elseif ($id['SplitscreenID']) { $p.note = 'split-screen guest, no profile of their own' }
    elseif ($slug -eq 'steam') {
        if ($onlineId) { $p.url = Get-Url $slug $onlineId } else { $p.note = 'no Steam ID in the replay' }
    }
    elseif ($psn) {
        # More reliable than the name, which the game's profanity filter may have censored.
        $p.name = $psn
        $p.url = Get-Url $slug $psn
    }
    elseif ($p.name -match '^\*+$') {
        $p.note = 'name was censored by the game, so there is no name to look up'
    }
    elseif ($p.name) { $p.url = Get-Url $slug $p.name }  # the tracker looks these up by name
    else { $p.note = 'no name in the replay' }
    $p
}

# --- Command line ----------------------------------------------------------------------

function Find-Replay($wanted, $demos) {
    if ($wanted) {
        foreach ($path in $wanted, "$demos\$wanted", "$demos\$wanted.replay") {
            if ([IO.File]::Exists($path) -or (Test-Path -LiteralPath $path -PathType Leaf)) {
                return (Resolve-Path -LiteralPath $path).ProviderPath
            }
        }
    }
    $all = @()
    if (Test-Path -LiteralPath $demos -PathType Container) {
        $all = @(Get-ChildItem -LiteralPath $demos -File | Where-Object { $_.Extension -eq '.replay' })
    }
    if (-not $wanted) {
        if (-not $all) { throw "no .replay files in $demos" }
        return ($all | Sort-Object LastWriteTimeUtc -Descending)[0].FullName
    }
    $hits = @($all | Where-Object { $_.Name.StartsWith($wanted, 'OrdinalIgnoreCase') })
    if ($hits.Count -eq 1) { return $hits[0].FullName }
    if ($hits) { throw "$wanted matches several replays: $($hits.Name -join ', ')" }
    throw "replay not found: $wanted (also looked in $demos)"
}

function Format-Plain($text) { [string]$text -replace '[\x00-\x1f\x7f]', '?' }

function Invoke-Main($argv) {
    # GetFolderPath also finds a Documents folder that was moved, for example into OneDrive.
    $demos = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\Rocket League\TAGame\Demos'
    $wanted = ''
    $json = $open = $false
    for ($i = 0; $i -lt $argv.Count; $i++) {
        $a = [string]$argv[$i]
        if ($a -eq '--json') { $json = $true }
        elseif ($a -eq '--open') { $open = $true }
        elseif ($a -eq '--demos') {
            $i++
            if ($i -ge $argv.Count) { throw '--demos needs a folder' }
            $demos = ([string]$argv[$i]).TrimEnd('\', '/')
        }
        elseif ($a -eq '--help' -or $a -eq '-h') { return $Usage }
        elseif ($a.StartsWith('-') -or $wanted) { throw "unexpected argument: $a`n$Usage" }
        else { $wanted = $a }
    }

    $file = Find-Replay $wanted $demos
    $head = Read-Header $file
    $players = @($head['PlayerStats'] | Where-Object { $_ } | ForEach-Object { Get-Player $_ })
    if (-not $players) { throw "$(Split-Path $file -Leaf) lists no players" }
    $blue = [int]$head['Team0Score']
    $orange = [int]$head['Team1Score']

    if ($json) {
        [ordered]@{
            file = $file; name = $head['ReplayName']; date = $head['Date']
            type = $head['MatchType']; map = $head['MapName']
            score = @($blue, $orange); players = $players
        } | ConvertTo-Json -Depth 5
    }
    else {
        '{0}  |  {1}  |  {2}  |  Blue {3} - {4} Orange' -f (Split-Path $file -Leaf),
            (Format-Plain $head['Date']), (Format-Plain $head['MatchType']), $blue, $orange
        # Spectators of private matches are stored with team -1.
        foreach ($title in 'Blue', 'Orange', 'Spectators') {
            $group = @($players | Where-Object {
                    $title -eq $(switch ($_.team) { 0 { 'Blue' } 1 { 'Orange' } default { 'Spectators' } })
                })
            if ($group) { ''; $title }
            foreach ($p in $group) {
                $result = if ($p.url) { $p.url } else { $p.note }
                '  {0} ({1}): {2}' -f (Format-Plain $p.name), (Format-Plain $p.platform), (Format-Plain $result)
            }
        }
    }
    if ($open) { $players | Where-Object { $_.url } | ForEach-Object { Start-Process $_.url } }
}

$before = $null
try {
    try {
        $before = [Console]::OutputEncoding
        [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
    }
    catch { }  # no console attached
    $Ansi = [Text.Encoding]::GetEncoding(1252)
    Invoke-Main $args
    $code = 0
}
catch {
    [Console]::Error.WriteLine("error: $($_.Exception.Message)")
    $code = 1
}
finally {
    if ($before) { try { [Console]::OutputEncoding = $before } catch { } }
}
exit $code
