<#
.SYNOPSIS
    Builds a Hyper-V virtual machine with Ubuntu, ready to receive a USB video grabber that
    Windows passes in with usbipd-win.

.DESCRIPTION
    Downloads the official Ubuntu cloud image, turns it into a Hyper-V disk, makes a small
    first-boot disk (cloud-init) with your SSH key, then creates and starts the VM.
    Uses only what Windows already has: Hyper-V, curl, ssh and .NET. No qemu-img needed.

    WARNING: with the Envivo / cx231xx grabber this VM gets the PICTURE but NO SOUND.
    For real tape recording use a Linux computer (see the README).

.EXAMPLE
    .\build-tapevm.ps1 -DryRun
    Checks everything and shows each step without building anything.

.EXAMPLE
    .\build-tapevm.ps1
    Builds and starts the VM "tapevm".
#>
[CmdletBinding()]
param(
    [string]$Name = 'tapevm',
    [string]$Folder = '',
    [int]$DiskGB = 40,
    [int]$MemoryGB = 4,
    [int]$Cpus = 4,
    [string]$Switch = 'Default Switch',
    [string]$UbuntuVersion = '26.04',
    [string]$UserName = 'capture',
    [string]$SshKey = (Join-Path $HOME '.ssh\tapevm_ed25519'),
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
if (-not $Folder) { $Folder = Join-Path $HOME "Hyper-V\$Name" }
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$template = Join-Path $here 'cloud-init\user-data.template'
$baseUrl = "https://cloud-images.ubuntu.com/releases/$UbuntuVersion/release"
# The .img is a qcow2 disk image with partitions and a boot loader. (The .tar.gz next to it
# holds only the root file system: a disk made from that does not boot.)
$imageFile = "ubuntu-$UbuntuVersion-server-cloudimg-amd64.img"
$downloads = Join-Path $Folder 'download'
$vhdx = Join-Path $Folder "$Name.vhdx"
$seedIso = Join-Path $Folder 'seed.iso'
$knownHosts = '~/.ssh/tapevm_known_hosts'
$script:step = 0
$script:problems = 0

function Write-Step([string]$Text) {
    $script:step++
    Write-Host ''
    Write-Host ('[{0}] {1}' -f $script:step, $Text) -ForegroundColor Cyan
}
function Write-Plan([string]$Text) { Write-Host "    dry run, would: $Text" -ForegroundColor DarkGray }
function Write-Ok([string]$Text) { Write-Host "    OK  $Text" -ForegroundColor Green }
function Write-Note([string]$Text) { Write-Host "    NOTE  $Text" -ForegroundColor Yellow }
function Write-Problem([string]$Text) {
    if (-not $DryRun) { throw $Text }
    Write-Host "    PROBLEM  $Text" -ForegroundColor Yellow
    $script:problems++
}

# Native tools write progress to stderr. Windows PowerShell 5.1 can turn that into an error
# when $ErrorActionPreference is Stop, so run them with Continue and check the exit code.
function Invoke-Native([scriptblock]$Block) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { & $Block } finally { $ErrorActionPreference = $old }
}

function Get-BigEndianBytes($Value, [string]$Type) {
    $bytes = [BitConverter]::GetBytes(($Value -as [type]$Type))
    if ([BitConverter]::IsLittleEndian) { [Array]::Reverse($bytes) }
    return , $bytes
}

# Turns a raw disk image into a fixed-size VHD by adding the 512-byte VHD footer
# (layout from Microsoft's "Virtual Hard Disk Image Format Specification").
function Add-VhdFooter([string]$Path) {
    $size = [uint64](Get-Item -LiteralPath $Path).Length
    if ($size % 512 -ne 0) { throw 'the disk image size is not a multiple of 512 bytes' }
    $total = [math]::Min([double]($size / 512), 65535 * 16 * 255)
    if ($total -ge 65535 * 16 * 63) {
        $spt = 255; $heads = 16; $cth = [math]::Floor($total / $spt)
    }
    else {
        $spt = 17; $cth = [math]::Floor($total / $spt)
        $heads = [math]::Max(4, [math]::Floor(($cth + 1023) / 1024))
        if ($cth -ge $heads * 1024 -or $heads -gt 16) { $spt = 31; $heads = 16; $cth = [math]::Floor($total / $spt) }
        if ($cth -ge $heads * 1024) { $spt = 63; $heads = 16; $cth = [math]::Floor($total / $spt) }
    }
    $cyl = [math]::Floor($cth / $heads)
    $footer = New-Object byte[] 512
    $ascii = [Text.Encoding]::ASCII
    $parts = @(
        @(0, $ascii.GetBytes('conectix')),
        @(8, (Get-BigEndianBytes 2 'UInt32')),                       # features (reserved bit)
        @(12, (Get-BigEndianBytes 0x00010000 'UInt32')),             # format version 1.0
        @(16, (Get-BigEndianBytes ([UInt64]::MaxValue) 'UInt64')),   # data offset: none (fixed disk)
        @(24, (Get-BigEndianBytes ([DateTime]::UtcNow - [DateTime]'2000-01-01').TotalSeconds 'UInt32')),
        @(28, $ascii.GetBytes('tcap')),                              # creator application
        @(32, (Get-BigEndianBytes 0x00010000 'UInt32')),             # creator version
        @(36, $ascii.GetBytes('Wi2k')),                              # creator host: Windows
        @(40, (Get-BigEndianBytes $size 'UInt64')),                  # original size
        @(48, (Get-BigEndianBytes $size 'UInt64')),                  # current size
        @(56, (Get-BigEndianBytes $cyl 'UInt16')),
        @(58, [byte[]]@([byte]$heads, [byte]$spt)),
        @(60, (Get-BigEndianBytes 2 'UInt32')),                      # disk type: fixed
        @(68, [Guid]::NewGuid().ToByteArray())
    )
    foreach ($p in $parts) { [Array]::Copy($p[1], 0, $footer, $p[0], $p[1].Length) }
    $sum = 0
    foreach ($b in $footer) { $sum += $b }
    $check = Get-BigEndianBytes (4294967295 - $sum) 'UInt32'         # one's complement of the byte sum
    [Array]::Copy($check, 0, $footer, 64, 4)
    $fs = [IO.File]::Open($Path, [IO.FileMode]::Append)
    try { $fs.Write($footer, 0, 512) } finally { $fs.Close() }
}

# Unpacks a qcow2 disk image (the format of Ubuntu's cloud images) into a raw disk image.
# Handles qcow2 version 2 and 3 with zlib-compressed and plain clusters; refuses what it
# cannot read (backing files, encryption, zstd, external data, extended L2 tables).
function ConvertFrom-Qcow2([string]$Source, [string]$Target) {
    if (-not ('TapeVm.Qcow2' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.IO.Compression;

namespace TapeVm {
    public static class Qcow2 {
        static ulong Be64(byte[] b, int o) { ulong v = 0; for (int i = 0; i < 8; i++) v = (v << 8) | b[o + i]; return v; }
        static uint Be32(byte[] b, int o) { uint v = 0; for (int i = 0; i < 4; i++) v = (v << 8) | b[o + i]; return v; }

        static int ReadAt(FileStream f, long pos, byte[] buf, int count) {
            f.Position = pos;
            int n = 0;
            while (n < count) { int r = f.Read(buf, n, count - n); if (r <= 0) break; n += r; }
            return n;
        }

        public static long ToRaw(string source, string target) {
            using (var src = new FileStream(source, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 20))
            using (var dst = new FileStream(target, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 20)) {
                byte[] h = new byte[104];
                if (ReadAt(src, 0, h, h.Length) < 72 || Be32(h, 0) != 0x514649FB) throw new InvalidDataException("not a qcow2 disk image");
                uint version = Be32(h, 4);
                if (Be64(h, 8) != 0) throw new InvalidDataException("qcow2 images with a backing file are not supported");
                int bits = (int)Be32(h, 20);
                if (bits < 9 || bits > 21) throw new InvalidDataException("unexpected qcow2 cluster size");
                if (Be32(h, 32) != 0) throw new InvalidDataException("encrypted qcow2 images are not supported");
                if (version >= 3 && (Be64(h, 72) & ~1UL) != 0) throw new InvalidDataException("this qcow2 image uses zstd, external data or extended L2 tables, which this script cannot read");
                long cs = 1L << bits;
                long size = (long)Be64(h, 24);
                int l1n = (int)Be32(h, 36);
                byte[] l1 = new byte[l1n * 8];
                ReadAt(src, (long)Be64(h, 40), l1, l1.Length);
                long perL2 = cs / 8;
                byte[] l2 = new byte[cs], data = new byte[cs], packed = new byte[cs * 2 + 512];
                const ulong OffsetMask = 0x00fffffffffffe00UL;
                int shift = 62 - (bits - 8);
                ulong packedOffsetMask = (1UL << shift) - 1, packedSectorMask = (1UL << (bits - 8)) - 1;
                dst.SetLength(size);
                for (int i = 0; i < l1n; i++) {
                    long l2o = (long)(Be64(l1, i * 8) & OffsetMask);
                    if (l2o == 0) continue;
                    ReadAt(src, l2o, l2, (int)cs);
                    for (long j = 0; j < perL2; j++) {
                        long pos = (i * perL2 + j) * cs;
                        if (pos >= size) break;
                        int len = (int)Math.Min(cs, size - pos);
                        ulong e = Be64(l2, (int)(j * 8));
                        if ((e & (1UL << 62)) != 0) {
                            long at = (long)(e & packedOffsetMask);
                            int count = (int)((long)(((e >> shift) & packedSectorMask) + 1) * 512 - (at & 511));
                            int got = ReadAt(src, at, packed, count);
                            using (var z = new DeflateStream(new MemoryStream(packed, 0, got), CompressionMode.Decompress)) {
                                int n = 0;
                                while (n < len) { int r = z.Read(data, n, (int)cs - n); if (r <= 0) break; n += r; }
                                if (n < len) throw new InvalidDataException("a compressed block in the image is damaged");
                            }
                        }
                        else {
                            long at = (long)(e & OffsetMask);
                            if (at == 0 || (e & 1UL) != 0) continue;   // never written, or all zeros
                            if (ReadAt(src, at, data, len) < len) throw new InvalidDataException("the image file is cut short");
                        }
                        dst.Position = pos;
                        dst.Write(data, 0, len);
                    }
                }
                return size;
            }
        }
    }
}
'@
    }
    return [TapeVm.Qcow2]::ToRaw($Source, $Target)
}

# Builds the cloud-init seed disk with Windows' own disc-image writer (IMAPI2).
function New-SeedIso([string]$SourceDir, [string]$IsoPath) {
    if (-not ('TapeVm.IsoWriter' -as [type])) {
        Add-Type -TypeDefinition @'
namespace TapeVm {
    public static class IsoWriter {
        public static void Save(object comStream, string path, int blockSize, int totalBlocks) {
            var stream = (System.Runtime.InteropServices.ComTypes.IStream)comStream;
            var buffer = new byte[blockSize];
            using (var file = System.IO.File.Create(path)) {
                for (int i = 0; i < totalBlocks; i++) {
                    stream.Read(buffer, blockSize, System.IntPtr.Zero);
                    file.Write(buffer, 0, blockSize);
                }
            }
        }
    }
}
'@
    }
    $image = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $image.FileSystemsToCreate = 3   # ISO 9660 + Joliet, so the file names stay lower case
    $image.VolumeName = 'CIDATA'     # the label cloud-init looks for
    $image.Root.AddTree($SourceDir, $false)
    $result = $image.CreateResultImage()
    if (Test-Path -LiteralPath $IsoPath) { Remove-Item -LiteralPath $IsoPath -Force }
    [TapeVm.IsoWriter]::Save($result.ImageStream, $IsoPath, $result.BlockSize, $result.TotalBlocks)
}

function Get-VmAddress([string]$VmName) {
    (Get-VMNetworkAdapter -VMName $VmName).IPAddresses |
        Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | Select-Object -First 1
}

# Loaded with ". .\build-tapevm.ps1" (the tests do that): define the functions, build nothing.
if ($MyInvocation.InvocationName -eq '.') { return }

try {
    if ($DryRun) { Write-Host 'DRY RUN: nothing is downloaded or created in Hyper-V. A test seed disk goes to your TEMP folder.' -ForegroundColor Yellow }

    # ---------------------------------------------------------------------------------------
    Write-Step 'Checking this computer'
    if (-not (Get-Command New-VM -ErrorAction SilentlyContinue)) {
        Write-Problem 'Hyper-V is not turned on. See step 1 of the Windows VM part of the README.'
    }
    else {
        $me = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
        $isAdmin = $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        $isHvAdmin = $me.IsInRole([Security.Principal.SecurityIdentifier]'S-1-5-32-578')  # Hyper-V Administrators
        if ($isAdmin -or $isHvAdmin) { Write-Ok 'you may manage Hyper-V' }
        else { Write-Problem 'you may not manage Hyper-V. Run this in a PowerShell opened as administrator, or join the group "Hyper-V Administrators" (then sign out and in).' }
        if (Get-VM -Name $Name -ErrorAction SilentlyContinue) { Write-Problem "a VM named '$Name' already exists. Pick another name with -Name, or remove the old VM first." }
        else { Write-Ok "no VM named '$Name' yet" }
        if (Get-VMSwitch -Name $Switch -ErrorAction SilentlyContinue) { Write-Ok "network switch '$Switch' found" }
        else { Write-Problem "network switch '$Switch' not found. Get-VMSwitch lists the ones you have." }
    }
    foreach ($tool in 'curl.exe', 'ssh.exe', 'ssh-keygen.exe') {
        if (Get-Command $tool -ErrorAction SilentlyContinue) { Write-Ok "$tool found" }
        else { Write-Problem "$tool not found. It comes with Windows 10 (1803) and Windows 11; for ssh turn on the optional feature 'OpenSSH Client'." }
    }
    if (-not (Test-Path -LiteralPath $template)) { Write-Problem "template missing: $template. Keep the whole windows-vm folder together." }
    if ($UserName -eq 'tape' -or $UserName -cnotmatch '^[a-z_][a-z0-9_-]{0,31}$') {
        Write-Problem "user name '$UserName' cannot be used: lower case letters, digits, - and _ only, and never 'tape' (Ubuntu has a system group with that name)."
    }
    $drive = Split-Path -Qualifier $Folder
    $freeGB = [math]::Floor((Get-PSDrive $drive.TrimEnd(':')).Free / 1GB)
    if ($freeGB -lt 12) { Write-Problem "only $freeGB GB free on $drive; the build needs about 12 GB while it runs." }
    else { Write-Ok "$freeGB GB free on $drive" }
    if (Get-Command usbipd -ErrorAction SilentlyContinue) { Write-Ok 'usbipd-win found' }
    else { Write-Note 'usbipd-win is not installed yet. You need it after the build: winget install usbipd' }

    # ---------------------------------------------------------------------------------------
    Write-Step 'SSH key for logging in to the VM'
    $pub = "$SshKey.pub"
    if (Test-Path -LiteralPath $pub) { Write-Ok "using $pub" }
    elseif ($DryRun) { Write-Plan "create a new key $SshKey (no passphrase, only for this VM)" }
    else {
        New-Item -ItemType Directory -Force -Path (Split-Path $SshKey) | Out-Null
        $p = Start-Process ssh-keygen.exe -ArgumentList "-q -t ed25519 -C $Name -N `"`" -f `"$SshKey`"" -NoNewWindow -Wait -PassThru
        if ($p.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $pub)) { throw 'ssh-keygen could not create the key' }
        Write-Ok "created $SshKey"
    }
    $keyText = if (Test-Path -LiteralPath $pub) { (Get-Content -LiteralPath $pub -Raw).Trim() } else { 'ssh-ed25519 AAAA-dry-run-placeholder' }

    # ---------------------------------------------------------------------------------------
    Write-Step 'First-boot disk (cloud-init seed)'
    $seedRoot = if ($DryRun) { Join-Path $env:TEMP "$Name-dryrun" } else { $Folder }
    $seedDir = Join-Path $seedRoot 'seed'
    $isoOut = Join-Path $seedRoot 'seed.iso'
    New-Item -ItemType Directory -Force -Path $seedDir | Out-Null
    if (Test-Path -LiteralPath $template) {
        $userData = (Get-Content -LiteralPath $template -Raw).Replace("`r`n", "`n").
            Replace('__HOSTNAME__', $Name).Replace('__USER__', $UserName).Replace('__SSH_KEY__', $keyText)
        $metaData = "instance-id: $Name-$(Get-Date -Format yyyyMMddHHmmss)`nlocal-hostname: $Name`n"
        $utf8 = New-Object Text.UTF8Encoding $false   # no BOM: cloud-init must see "#cloud-config" first
        [IO.File]::WriteAllText((Join-Path $seedDir 'user-data'), $userData, $utf8)
        [IO.File]::WriteAllText((Join-Path $seedDir 'meta-data'), $metaData, $utf8)
        New-SeedIso -SourceDir $seedDir -IsoPath $isoOut
        Write-Ok "$isoOut ($((Get-Item -LiteralPath $isoOut).Length) bytes, label CIDATA)"
        if ($DryRun) { Write-Plan "put this seed disk in $seedIso" }
    }

    # ---------------------------------------------------------------------------------------
    Write-Step "Ubuntu $UbuntuVersion cloud image"
    $sums = Invoke-Native { curl.exe -sSfL "$baseUrl/SHA256SUMS" }
    $line = $sums | Where-Object { $_ -match "[ *]$([regex]::Escape($imageFile))$" } | Select-Object -First 1
    if (-not $line) { Write-Problem "Ubuntu's list at $baseUrl/SHA256SUMS has no $imageFile (no internet, or a wrong -UbuntuVersion)." }
    else {
        $expected = ($line -split '\s+')[0]
        Write-Ok "Ubuntu lists $imageFile, SHA256 $expected"
        $imgPath = Join-Path $downloads $imageFile
        if ($DryRun) { Write-Plan "download $baseUrl/$imageFile (about 0.9 GB) to $downloads and check that SHA256" }
        else {
            New-Item -ItemType Directory -Force -Path $downloads | Out-Null
            if ((Test-Path -LiteralPath $imgPath) -and (Get-FileHash -LiteralPath $imgPath -Algorithm SHA256).Hash -eq $expected) {
                Write-Ok 'already downloaded earlier'
            }
            else {
                Invoke-Native { curl.exe -fL --progress-bar -o $imgPath "$baseUrl/$imageFile" }
                if ($LASTEXITCODE -ne 0) { throw 'download failed. Run the script again to retry.' }
                $got = (Get-FileHash -LiteralPath $imgPath -Algorithm SHA256).Hash
                if ($got -ne $expected) { Remove-Item -LiteralPath $imgPath; throw "the download is damaged (SHA256 $got). It was deleted; run the script again." }
                Write-Ok "downloaded, SHA256 matches Ubuntu's list"
            }
        }
    }

    # ---------------------------------------------------------------------------------------
    Write-Step "Hyper-V disk ($DiskGB GB, takes space only as it fills)"
    if ($DryRun) { Write-Plan "unpack Ubuntu's qcow2 disk to a raw disk, add a VHD footer, convert it to $vhdx and grow it to $DiskGB GB" }
    else {
        if (Test-Path -LiteralPath $vhdx) {
            $user = Get-VM | Get-VMHardDiskDrive | Where-Object { $_.Path -eq $vhdx }
            if ($user) { throw "$vhdx belongs to VM '$($user.VMName)'. Use another -Folder." }
            Write-Note 'removing an unfinished disk from an earlier try'
            Remove-Item -LiteralPath $vhdx -Force
        }
        $work = Join-Path $Folder 'work'
        if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
        New-Item -ItemType Directory -Path $work | Out-Null
        $vhd = Join-Path $work 'disk.vhd'
        Write-Host '    unpacking the qcow2 disk (about 3.5 GB)...'
        [void](ConvertFrom-Qcow2 -Source $imgPath -Target $vhd)
        Add-VhdFooter $vhd
        Write-Host '    converting to VHDX...'
        Convert-VHD -Path $vhd -DestinationPath $vhdx -VHDType Dynamic
        Resize-VHD -Path $vhdx -SizeBytes ([int64]$DiskGB * 1GB)
        Remove-Item -LiteralPath $work -Recurse -Force
        Write-Ok $vhdx
    }

    # ---------------------------------------------------------------------------------------
    Write-Step "Virtual machine '$Name'"
    if ($DryRun) { Write-Plan "create a Generation 2 VM in $Folder with $Cpus CPUs, $MemoryGB GB memory, switch '$Switch', Secure Boot for Linux, the seed disk in its DVD drive, and start it" }
    else {
        $vm = New-VM -Name $Name -Generation 2 -MemoryStartupBytes ([int64]$MemoryGB * 1GB) -VHDPath $vhdx -SwitchName $Switch -Path $Folder
        Set-VMMemory -VM $vm -DynamicMemoryEnabled $false
        Set-VMProcessor -VM $vm -Count $Cpus
        Set-VMFirmware -VM $vm -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority
        Add-VMDvdDrive -VM $vm -Path $seedIso
        Set-VMFirmware -VM $vm -FirstBootDevice (Get-VMHardDiskDrive -VM $vm)
        Set-VM -VM $vm -AutomaticCheckpointsEnabled $false
        Start-VM -VM $vm
        Write-Ok 'created and started'
    }

    # ---------------------------------------------------------------------------------------
    Write-Step 'First boot: installing ffmpeg and drivers inside the VM (often 5 to 15 minutes)'
    if ($DryRun) { Write-Plan 'wait until Hyper-V shows the VM address, then log in with ssh and wait until cloud-init is done' }
    else {
        $ip = $null
        $deadline = (Get-Date).AddMinutes(25)
        while (-not $ip -and (Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 15
            $ip = Get-VmAddress $Name
        }
        if (-not $ip) {
            Write-Note "the VM has not shown its address after 25 minutes. Open Hyper-V Manager, select '$Name', and look at the Networking tab, or connect to its screen."
        }
        else {
            Write-Ok "VM address $ip"
            Write-Host '    waiting until the installs inside the VM are done (on a slow connection this can take half an hour)...'
            Invoke-Native { ssh-keygen.exe -R $ip -f "$HOME\.ssh\tapevm_known_hosts" 2>$null | Out-Null }
            Invoke-Native {
                ssh.exe -i $SshKey -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=$knownHosts -o ConnectTimeout=20 "$UserName@$ip" `
                    'cloud-init status --wait >/dev/null; cloud-init status; echo kernel: $(uname -r); if modinfo cx231xx >/dev/null 2>&1; then echo cx231xx driver: present; else echo cx231xx driver: MISSING; fi; command -v usbip >/dev/null && echo usbip: present || echo usbip: MISSING'
            }
        }
    }

    # ---------------------------------------------------------------------------------------
    Write-Step 'What to do next'
    Write-Host @"
    1. Log in to the VM:         .\connect-tapevm.ps1
    2. Share the grabber (PowerShell as administrator, once):
                                 usbipd list
                                 usbipd bind --busid <BUSID of the grabber, for example 1-2>
    3. In the VM:                attach-grabber <BUSID>
    4. Test 10 s of picture:     ffmpeg -f v4l2 -standard PAL -video_size 720x576 -i /dev/video0 -t 10 test.mkv
    5. When you are done:        usbipd unbind --busid <BUSID>
       (while a device is bound, usbipd offers it to your whole network)
    Remember: sound from the grabber does not work inside this VM. See the README.
"@
    if ($DryRun) {
        if ($script:problems) { Write-Host "`nDry run found $($script:problems) problem(s), see PROBLEM above. Fix them, then run without -DryRun." -ForegroundColor Yellow; exit 1 }
        Write-Host "`nDry run OK. Run the script again without -DryRun to build the VM." -ForegroundColor Green
    }
}
catch {
    Write-Host ''
    Write-Host "STOPPED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
