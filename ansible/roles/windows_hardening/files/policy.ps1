param([bool]$Apply)
$Ansible.Changed = $false
if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) { throw 'Requires a stand-alone server' }
$guest = Get-LocalUser | Where-Object { $_.SID.Value -match '-501$' }
if (!$guest) { throw 'Guest account was not identified' }
$base = 'HKLM:\SYSTEM\CurrentControlSet\Services'
$rules = @(
  @('ServerSigning', "$base\LanmanServer\Parameters", 'RequireSecuritySignature', 1),
  @('ClientSigning', "$base\LanmanWorkstation\Parameters", 'RequireSecuritySignature', 1),
  @('PlaintextSMB', "$base\LanmanWorkstation\Parameters", 'EnablePlainTextPassword', 0),
  @('AnonymousSAM', 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa', 'RestrictAnonymousSAM', 1),
  @('AnonymousShares', 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa', 'RestrictAnonymous', 1),
  @('LMHash', 'HKLM:\SYSTEM\CurrentControlSet\Control\Lsa', 'NoLMHash', 1),
  @('InsecureGuest', 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\LanmanWorkstation', 'AllowInsecureGuestAuth', 0)
)
function Read-Policy {
  $state = @{ GuestEnabled = (Get-LocalUser -SID $guest.SID).Enabled }
  foreach ($r in $rules) {
    $state[$r[0]] = Get-ItemPropertyValue -Path $r[1] -Name $r[2] -ErrorAction SilentlyContinue
  }
  return $state
}
$before = Read-Policy
$expected = @{ GuestEnabled = $false }
foreach ($r in $rules) {
  $expected[$r[0]] = $r[3]
  if ($Apply -and $before[$r[0]] -ne $r[3]) {
    if (!(Test-Path $r[1])) { New-Item -Path $r[1] -Force | Out-Null }
    New-ItemProperty -Path $r[1] -Name $r[2] -PropertyType DWord -Value $r[3] -Force | Out-Null
    $Ansible.Changed = $true
  }
}
if ($Apply -and $guest.Enabled) {
  Disable-LocalUser -SID $guest.SID
  $Ansible.Changed = $true
}
$Ansible.Result = @{ before = $before; after = (Read-Policy); expected = $expected }
