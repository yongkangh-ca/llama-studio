# =====================================================================
#  The web tools open only public web sites (server\WebPages.ps1):
#  addresses on this computer or the home network are refused, also when
#  written in a tricky way (IPv4 inside IPv6, VPN ranges...). http requests
#  go to the IP address that was checked ("DNS rebinding" protection).
#  No server, no model, no internet: it loads WebPages.ps1 on its own.
#
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Chat\tests\web-addresses.test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

$HonestAgent = 'LlamaStudio test'   # WebPages.ps1 expects it from Server.ps1
. (Join-Path $PSScriptRoot '..\server\WebPages.ps1')

Write-Output '--- Addresses that are not the public internet'
$nonPublicAddresses = @(
    '127.0.0.1', '10.1.2.3', '172.16.0.1', '172.31.255.255', '192.168.1.1', '169.254.169.254',
    '100.64.0.1', '100.127.255.255', '0.0.0.0', '255.255.255.255', '224.0.0.1',
    '::1', '::', '::ffff:127.0.0.1', '::ffff:192.168.1.1', 'fd12:3456::1', 'fe80::1', 'ff02::1'
)
foreach ($address in $nonPublicAddresses) {
    Test-Check "$address is refused" (Test-NonPublicAddress ([Net.IPAddress]::Parse($address)))
}

Write-Output '--- Public addresses'
$publicAddresses = @('8.8.8.8', '1.1.1.1', '172.15.0.1', '172.32.0.1', '100.63.0.1', '100.128.0.1', '::ffff:8.8.8.8', '2606:4700::1111')
foreach ($address in $publicAddresses) {
    Test-Check "$address is allowed" (-not (Test-NonPublicAddress ([Net.IPAddress]::Parse($address))))
}

Write-Output '--- Whole web addresses'
foreach ($url in 'http://localhost:8787/api/quit', 'http://[::ffff:127.0.0.1]/', 'https://192.168.1.1/', 'file:///C:/Windows/win.ini') {
    $refused = $false
    try { Assert-PublicUrl $url | Out-Null } catch { $refused = $true }
    Test-Check "$url is refused" $refused
}

Write-Output '--- Where the request goes'
$checkedIp = [Net.IPAddress]::Parse('93.184.215.14')
$httpTarget = Get-AddressToConnect 'http://some.site/page?q=1' $checkedIp
Test-Check 'http goes to the checked IP address' ($httpTarget.AbsoluteUri -eq 'http://93.184.215.14/page?q=1') "$httpTarget"
$httpsTarget = Get-AddressToConnect 'https://some.site/page' $checkedIp
Test-Check 'https keeps the site name (for its certificate)' ($httpsTarget.AbsoluteUri -eq 'https://some.site/page') "$httpsTarget"
$ipv6Address = [Net.IPAddress]::Parse('2606:4700::1111')
$ipv6Target = Get-AddressToConnect 'http://some.site:8000/' $ipv6Address
# .NET Framework may write the address in its long form (2606:4700:0000:...), so compare the address itself
$isSameIpv6 = $ipv6Target.HostNameType -eq 'IPv6' -and ([Net.IPAddress]::Parse($ipv6Target.Host.Trim('[', ']'))).Equals($ipv6Address)
Test-Check 'an IPv6 address is used, with the port' ($isSameIpv6 -and $ipv6Target.Port -eq 8000) "$ipv6Target"

Complete-Test
