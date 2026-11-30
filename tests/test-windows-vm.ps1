# Tests the parts of windows-vm\build-tapevm.ps1 that work without Hyper-V:
# the cloud-init seed disk, the qcow2 converter and the VHD footer.
# Run: powershell -File tests\test-windows-vm.ps1 [-Qcow2Dir <folder>]
# -Qcow2Dir: test disks made by tests/make-qcow2-fixtures.sh (on Linux, with qemu-img).
# When run as administrator it also compares the footer with one that Windows itself writes.
param([string]$Qcow2Dir = '')

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\windows-vm\build-tapevm.ps1')   # loads the functions only
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tapevm-test-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$script:failed = 0

function Assert-That([bool]$Condition, [string]$What) {
    if ($Condition) { Write-Host "PASS  $What" -ForegroundColor Green }
    else { Write-Host "FAIL  $What" -ForegroundColor Red; $script:failed++ }
}
function Get-Footer([string]$Path) {
    $all = [IO.File]::ReadAllBytes($Path)
    return , $all[($all.Length - 512)..($all.Length - 1)]
}
function Read-BigEndian([byte[]]$Bytes, [int]$Offset, [int]$Count) {
    $part = $Bytes[$Offset..($Offset + $Count - 1)]
    [Array]::Reverse($part)
    if ($Count -eq 8) { return [BitConverter]::ToUInt64([byte[]]$part, 0) }
    if ($Count -eq 4) { return [BitConverter]::ToUInt32([byte[]]$part, 0) }
    return [BitConverter]::ToUInt16([byte[]]$part, 0)
}

try {
    # ---- seed disk ----
    $seed = Join-Path $tmp 'seed'
    New-Item -ItemType Directory -Path $seed | Out-Null
    [IO.File]::WriteAllText((Join-Path $seed 'user-data'), "#cloud-config`n")
    [IO.File]::WriteAllText((Join-Path $seed 'meta-data'), "instance-id: test`n")
    $iso = Join-Path $tmp 'seed.iso'
    New-SeedIso -SourceDir $seed -IsoPath $iso
    $b = [IO.File]::ReadAllBytes($iso)
    Assert-That ([Text.Encoding]::ASCII.GetString($b, 32769, 5) -eq 'CD001') 'seed disk is an ISO 9660 image'
    $label = [Text.Encoding]::ASCII.GetString($b, 32808, 32).Trim()
    Assert-That ($label -eq 'CIDATA') "seed disk label is CIDATA (got '$label')"
    $hex = [BitConverter]::ToString($b)
    foreach ($name in 'user-data', 'meta-data') {
        $jolietName = [BitConverter]::ToString([Text.Encoding]::BigEndianUnicode.GetBytes($name))
        Assert-That ($hex.Contains($jolietName)) "seed disk keeps the lower-case name $name (Joliet)"
    }

    # ---- qcow2 converter ----
    if ($Qcow2Dir -and (Test-Path -LiteralPath (Join-Path $Qcow2Dir 'disk.raw'))) {
        $want = (Get-FileHash -LiteralPath (Join-Path $Qcow2Dir 'disk.raw') -Algorithm SHA256).Hash
        foreach ($kind in 'compressed', 'plain') {
            $raw = Join-Path $tmp "$kind.raw"
            [void](ConvertFrom-Qcow2 -Source (Join-Path $Qcow2Dir "$kind.qcow2") -Target $raw)
            Assert-That ((Get-FileHash -LiteralPath $raw -Algorithm SHA256).Hash -eq $want) "qcow2 ($kind) unpacks to exactly the original disk"
        }
    }
    else { Write-Host 'SKIP  qcow2 converter (no test disks; make them with tests/make-qcow2-fixtures.sh)' }
    $bad = Join-Path $tmp 'not-qcow2.img'
    [IO.File]::WriteAllText($bad, 'this is not a disk image')
    $refused = $false
    try { [void](ConvertFrom-Qcow2 -Source $bad -Target (Join-Path $tmp 'bad.raw')) } catch { $refused = $true }
    Assert-That $refused 'qcow2 converter refuses a file that is not qcow2'

    # ---- VHD footer ----
    $size = 64MB
    $vhd = Join-Path $tmp 'disk.vhd'
    $fs = [IO.File]::Create($vhd); $fs.SetLength($size); $fs.Close()
    Add-VhdFooter $vhd
    Assert-That ((Get-Item $vhd).Length -eq $size + 512) 'footer adds exactly 512 bytes'
    $f = Get-Footer $vhd
    Assert-That ([Text.Encoding]::ASCII.GetString($f, 0, 8) -eq 'conectix') 'footer starts with the VHD cookie'
    Assert-That ((Read-BigEndian $f 40 8) -eq $size -and (Read-BigEndian $f 48 8) -eq $size) 'footer holds the disk size'
    Assert-That ((Read-BigEndian $f 60 4) -eq 2) 'footer says fixed disk'
    $sum = 0
    for ($i = 0; $i -lt 512; $i++) { if ($i -lt 64 -or $i -gt 67) { $sum += $f[$i] } }
    Assert-That ((Read-BigEndian $f 64 4) -eq [uint32](4294967295 - $sum)) 'footer checksum is right'
    # 64 MiB by the CHS rules of the VHD specification: 963 cylinders, 8 heads, 17 sectors
    Assert-That ((Read-BigEndian $f 56 2) -eq 963 -and $f[58] -eq 8 -and $f[59] -eq 17) 'footer geometry follows the specification'

    # ---- compare with a VHD that Windows makes itself (needs administrator) ----
    $isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) {
        $ref = Join-Path $tmp 'ref.vhd'
        $dp = Join-Path $tmp 'diskpart.txt'
        [IO.File]::WriteAllText($dp, "create vdisk file=`"$ref`" maximum=64 type=fixed`r`n")
        diskpart.exe /s $dp | Out-Null
        if (Test-Path $ref) {
            $r = Get-Footer $ref
            Assert-That ((Read-BigEndian $r 48 8) -eq (Read-BigEndian $f 48 8)) 'size matches a VHD made by Windows'
            Assert-That (($r[56..59] -join ',') -eq ($f[56..59] -join ',')) "geometry matches a VHD made by Windows ($($r[56..59] -join ','))"
            Assert-That ((Read-BigEndian $r 60 4) -eq (Read-BigEndian $f 60 4)) 'disk type matches a VHD made by Windows'
        }
        else { Write-Host 'SKIP  diskpart could not make a reference VHD' }
    }
    else { Write-Host 'SKIP  comparison with a Windows-made VHD (needs administrator)' }
}
finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

if ($script:failed) { Write-Host "$($script:failed) test(s) failed" -ForegroundColor Red; exit 1 }
Write-Host 'All Windows tests passed' -ForegroundColor Green
