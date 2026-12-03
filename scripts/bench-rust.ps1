# Development benchmark: measures real transfers of a synthetic tree.
# The script refuses to report a time for a run that did not finish exactly as a successful transfer
# must (exit code 0, ok=true, source is a link, no leftover, no backup, no journal record).
# Not part of the shipped program. ASCII only.
param(
    [string]$Exe = 'rust\target\release\Linkerino.exe',
    [int]$SmallFiles = 4000,
    [int]$LargeFiles = 4,
    [int]$MixedFiles = 0,
    [int]$Runs = 5,
    [switch]$SelfTest
)

$ErrorActionPreference = 'Stop'

# Median of a sample: the middle value, or the average of the two middle values for an even count.
# Averaging before rounding keeps a two-run sample honest.
function Get-SampleMedian([double[]]$values) {
    if ($null -eq $values -or $values.Count -eq 0) { return 0.0 }
    $sorted = @($values | Sort-Object)
    $count = $sorted.Count
    if ($count % 2 -eq 1) {
        return [double]$sorted[[int][Math]::Floor($count / 2)]
    }
    return ([double]$sorted[$count / 2 - 1] + [double]$sorted[$count / 2]) / 2.0
}

if ($SelfTest) {
    $cases = @(
        @{ Values = @(1.0); Expected = 1.0 },
        @{ Values = @(3.0, 1.0); Expected = 2.0 },
        @{ Values = @(3.0, 1.0, 2.0); Expected = 2.0 },
        @{ Values = @(4.0, 1.0, 3.0, 2.0); Expected = 2.5 }
    )
    foreach ($case in $cases) {
        $actual = Get-SampleMedian ([double[]]$case.Values)
        if ([Math]::Abs($actual - [double]$case.Expected) -gt 0.0001) {
            Write-Output ('SELFTEST: FAIL median ' + ($case.Values -join ',') + ' -> ' + $actual)
            exit 1
        }
    }
    Write-Output 'SELFTEST: PASS'
    exit 0
}

if ($Runs -lt 1) { throw 'Runs must be at least 1' }
if ($SmallFiles -lt 0 -or $LargeFiles -lt 0 -or $MixedFiles -lt 0) { throw 'File counts cannot be negative' }
if (-not (Test-Path -LiteralPath $Exe)) { throw ('Executable not found: ' + $Exe) }
$exePath = (Resolve-Path -LiteralPath $Exe).Path

$root = Join-Path $env:TEMP ('linkerino-bench-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root -Force | Out-Null
$marker = '.linkerino-bench-owner'
Set-Content -LiteralPath (Join-Path $root $marker) -Value 'benchmark fixture' -Encoding ASCII

# Removes a tree that this script created. It refuses anything outside the test root, and a folder
# without its own marker is treated as someone else's object: the path alone is not proof of identity.
function Remove-TestTree([string]$path) {
    if ([string]::IsNullOrEmpty($path)) { return }
    $full = [IO.Path]::GetFullPath($path)
    $rootFull = ([IO.Path]::GetFullPath($root)).TrimEnd('\') + '\'
    $fullWithSlash = $full.TrimEnd('\') + '\'
    if (-not $fullWithSlash.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
        throw ('Refusing to delete outside the test root: ' + $full)
    }
    if (-not (Test-Path -LiteralPath $full)) { return }
    $item = Get-Item -LiteralPath $full -Force
    if (-not $item.FullName.Equals($full, [StringComparison]::OrdinalIgnoreCase)) {
        throw ('Refusing to delete a different object: ' + $item.FullName)
    }
    if (-not (Test-Path -LiteralPath (Join-Path $full $marker))) {
        throw ('Refusing to delete a folder without the test marker: ' + $full)
    }
    Remove-Item -LiteralPath $full -Recurse -Force
}

function New-Tree([string]$path) {
    New-Item -ItemType Directory -Path $path -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $path $marker) -Value 'benchmark fixture' -Encoding ASCII
    $payload = New-Object byte[] 1024
    for ($i = 0; $i -lt $SmallFiles; $i++) {
        $dir = Join-Path $path ('d{0:d2}' -f ($i % 40))
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        [IO.File]::WriteAllBytes((Join-Path $dir ('f{0:d5}.bin' -f $i)), $payload)
    }
    $big = New-Object byte[] (8 * 1024 * 1024)
    for ($i = 0; $i -lt $LargeFiles; $i++) {
        [IO.File]::WriteAllBytes((Join-Path $path ('big{0}.bin' -f $i)), $big)
    }
    $mixed = New-Object byte[] 4096
    for ($i = 0; $i -lt $MixedFiles; $i++) {
        $file = Join-Path $path ('mix{0:d4}.bin' -f $i)
        [IO.File]::WriteAllBytes($file, $mixed)
        Set-Content -LiteralPath $file -Stream 'Zone.Identifier' -Value '[ZoneTransfer]' -Encoding ASCII
        if ($i % 2 -eq 1) {
            $second = Join-Path $path ('mix{0:d4}-link.bin' -f $i)
            New-Item -ItemType HardLink -Path $second -Target $file | Out-Null
        }
    }
}

# Start-Process joins the argument list with spaces, so a path with a space has to carry its own
# quotes: without them the program sees two arguments and refuses to start.
function Quote([string]$value) { return '"' + $value + '"' }

$results = @()
for ($run = 1; $run -le $Runs; $run++) {
    $case = Join-Path $root ('case{0:d2}' -f $run)
    $src = Join-Path $case 'src\Data'
    $dest = Join-Path $case 'dest'
    # Recovery records stay inside the run: the profile of whoever starts the script is never used.
    $journals = Join-Path $case 'journals'
    New-Item -ItemType Directory -Path $case -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $case $marker) -Value 'benchmark fixture' -Encoding ASCII
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    New-Item -ItemType Directory -Path $journals -Force | Out-Null
    New-Tree $src

    $env:LINKERINO_JOURNAL_DIR = $journals
    $outFile = Join-Path $case 'out.json'
    $errFile = Join-Path $case 'err.txt'
    $arguments = @('--transfer', (Quote $src), (Quote $dest), '--quiet', '--json')
    $watch = [Diagnostics.Stopwatch]::StartNew()
    $process = Start-Process -FilePath $exePath -ArgumentList $arguments -PassThru -Wait `
        -RedirectStandardOutput $outFile -RedirectStandardError $errFile
    $watch.Stop()

    $ok = $false
    $leftover = ''
    try {
        $doc = Get-Content -LiteralPath $outFile -Raw | ConvertFrom-Json
        $ok = [bool]$doc.ok
        $leftover = [string]$doc.leftover
    } catch {
        $ok = $false
    }
    $linkItem = Get-Item -LiteralPath $src -Force -ErrorAction SilentlyContinue
    $link = if ($null -ne $linkItem) { [string]$linkItem.LinkType } else { '' }
    $journalsLeft = @(Get-ChildItem -LiteralPath $journals -Filter 'journal-*.txt' -ErrorAction SilentlyContinue).Count
    $backupLeft = @(Get-ChildItem -LiteralPath (Join-Path $case 'src') -Filter '.linkerino-backup-*' -Force -ErrorAction SilentlyContinue).Count
    $clean = ($process.ExitCode -eq 0) -and $ok -and ($link -eq 'SymbolicLink') -and
             [string]::IsNullOrEmpty($leftover) -and ($journalsLeft -eq 0) -and ($backupLeft -eq 0)

    $results += [pscustomobject]@{
        Run = $run
        Seconds = [Math]::Round($watch.Elapsed.TotalSeconds, 2)
        ExitCode = $process.ExitCode
        Ok = $ok
        LinkType = $link
        Journals = $journalsLeft
        BackupLeft = $backupLeft
        Clean = $clean
    }

    # The source is a link now: remove the link itself, never the folder it points at.
    if ($link -eq 'SymbolicLink') {
        [IO.Directory]::Delete([IO.Path]::GetFullPath($src))
    }
    Remove-TestTree $case
}

$results | Format-Table -AutoSize | Out-String | Write-Output
$bad = @($results | Where-Object { -not $_.Clean })
$size = (Get-Item -LiteralPath $exePath).Length
Write-Output ('EXE_BYTES=' + $size)
Write-Output ('TREE=small:' + $SmallFiles + 'x1KiB,large:' + $LargeFiles + 'x8MiB,mixed:' + $MixedFiles + 'x4KiB')
if ($bad.Count -gt 0) {
    Write-Output ('RESULT: FAIL ' + $bad.Count + ' of ' + $Runs + ' runs did not complete as a clean transfer')
    exit 1
}
$median = [Math]::Round((Get-SampleMedian ([double[]]@($results | ForEach-Object { $_.Seconds }))), 2)
Write-Output ('MEDIAN_SECONDS=' + $median.ToString([System.Globalization.CultureInfo]::InvariantCulture))
Write-Output 'RESULT: PASS'
Remove-TestTree $root
exit 0
