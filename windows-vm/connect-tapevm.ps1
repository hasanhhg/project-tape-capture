<#
.SYNOPSIS
    Logs in to the tape VM with ssh. Starts the VM first if it is off.

.EXAMPLE
    .\connect-tapevm.ps1
.EXAMPLE
    .\connect-tapevm.ps1 v4l2-ctl --list-devices
    Runs one command in the VM and shows its output.
#>
param(
    [string]$Name = 'tapevm',
    [string]$UserName = 'capture',
    [string]$SshKey = (Join-Path $HOME '.ssh\tapevm_ed25519')
)

$ErrorActionPreference = 'Stop'
$vm = Get-VM -Name $Name -ErrorAction SilentlyContinue
if (-not $vm) { Write-Host "No VM named '$Name'. Build it first with .\build-tapevm.ps1" -ForegroundColor Red; exit 1 }
if ($vm.State -ne 'Running') {
    Write-Host "Starting '$Name'..."
    Start-VM -VM $vm
}
# Hyper-V learns the address from the VM itself; that takes a little while after a start.
$ip = $null
$deadline = (Get-Date).AddMinutes(3)
while (-not $ip -and (Get-Date) -lt $deadline) {
    $ip = (Get-VMNetworkAdapter -VMName $Name).IPAddresses |
        Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | Select-Object -First 1
    if (-not $ip) { Start-Sleep -Seconds 5 }
}
if (-not $ip) { Write-Host "'$Name' shows no address yet. Wait a minute and try again." -ForegroundColor Red; exit 1 }
Write-Host "Connecting to $UserName@$ip (type exit to leave)"
& ssh.exe -i $SshKey -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=~/.ssh/tapevm_known_hosts "$UserName@$ip" @args
