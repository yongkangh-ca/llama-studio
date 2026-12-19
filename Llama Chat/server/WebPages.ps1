# =====================================================================
#  Web pages: downloads pages for the model's "web search" and
#  "open web page" tools. The chat page can't do this itself,
#  because browsers don't let a page read other web sites.
#  (loaded by Server.ps1)
# =====================================================================

Add-Type -AssemblyName System.Net.Http

$webHandler = New-Object System.Net.Http.HttpClientHandler
$webHandler.AutomaticDecompression = [System.Net.DecompressionMethods]'GZip, Deflate'
$webHandler.AllowAutoRedirect = $false     # we follow redirects ourselves, checking each address
$Web = New-Object System.Net.Http.HttpClient($webHandler)
$Web.Timeout = [TimeSpan]::FromSeconds(20)
$Web.MaxResponseContentBufferSize = 5MB

# The "User-Agent" tells a site what program is asking.
# Wikipedia's robot policy asks programs to say honestly who they are,
# and blocks requests that pretend to be a normal browser, so it gets the honest name
# ($HonestAgent, set in Server.ps1).
$BrowserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'

function Get-UserAgent($url) {
    $site = ([Uri]$url).Host
    if ($site -like '*.wikipedia.org' -or $site -like '*.wikimedia.org') { return $HonestAgent }
    return $BrowserAgent
}

# ---------- Only public web sites ----------
# Never this computer or your home network. Otherwise a web page could trick the
# model into opening e.g. http://127.0.0.1:8787/api/quit, or a router's settings page.

# Address ranges that are not the public internet, as "first address/prefix length"
# (the number after "/" says how many bits at the start must match)
$NonPublicNetworks = @(
    '0.0.0.0/8'        # "this network"
    '10.0.0.0/8'       # home and office networks
    '100.64.0.0/10'    # shared by internet providers; also VPNs like Tailscale
    '127.0.0.0/8'      # this computer
    '169.254.0.0/16'   # a device with no address from the router
    '172.16.0.0/12'    # home and office networks
    '192.0.0.0/24'     # reserved for special uses
    '192.168.0.0/16'   # home networks
    '198.18.0.0/15'    # reserved for testing networks
    '224.0.0.0/3'      # multicast, reserved and broadcast (224 and up)
    '::/128'           # "no address" (IPv6)
    '::1/128'          # this computer (IPv6)
    'fc00::/7'         # home and office networks (IPv6)
    'fe80::/10'        # the local network only (IPv6)
    'fec0::/10'        # old local network addresses (IPv6)
    'ff00::/8'         # multicast (IPv6)
)

# True when the address is inside one of the networks above
function Test-NonPublicAddress([Net.IPAddress]$ip) {
    # "::ffff:127.0.0.1" is an IPv4 address written as IPv6: check it as IPv4
    if ($ip.IsIPv4MappedToIPv6) { $ip = $ip.MapToIPv4() }
    $addressBytes = $ip.GetAddressBytes()
    foreach ($network in $NonPublicNetworks) {
        $networkText, $prefixText = $network -split '/'
        $networkBytes = ([Net.IPAddress]::Parse($networkText)).GetAddressBytes()
        if ($networkBytes.Length -ne $addressBytes.Length) { continue }   # IPv4 against IPv6
        if (Test-SameLeadingBits $addressBytes $networkBytes ([int]$prefixText)) { return $true }
    }
    return $false
}

# True when the first $bitCount bits of the two byte lists are the same
function Test-SameLeadingBits([byte[]]$first, [byte[]]$second, [int]$bitCount) {
    $bitsPerByte = 8
    for ($index = 0; $bitCount -gt 0; $index++) {
        $bitsHere = [Math]::Min($bitCount, $bitsPerByte)
        $mask = (0xFF -shl ($bitsPerByte - $bitsHere)) -band 0xFF   # e.g. 3 bits -> 11100000
        if (($first[$index] -band $mask) -ne ($second[$index] -band $mask)) { return $false }
        $bitCount -= $bitsHere
    }
    return $true
}

# Checks that a web address is a public site and returns the IP address that was
# checked. Stops with a clear message if it is not allowed or can't be found.
function Assert-PublicUrl($url) {
    $uri = $null
    if (-not [Uri]::TryCreate($url, 'Absolute', [ref]$uri) -or ($uri.Scheme -ne 'http' -and $uri.Scheme -ne 'https')) {
        throw "Not a web address (it must start with http:// or https://): $url"
    }
    try { $addresses = @([Net.Dns]::GetHostAddresses($uri.DnsSafeHost)) } catch { throw "Could not find the site $($uri.Host)" }
    if ($addresses.Count -eq 0) { throw "Could not find the site $($uri.Host)" }

    # Every address must be public: the connection could use any of them
    foreach ($ip in $addresses) {
        if (Test-NonPublicAddress $ip) { throw "Only public web sites can be opened, not addresses on this computer or network: $url" }
    }
    return $addresses[0]
}

# The address to connect to. A site's name could point to a public address when it
# is checked and to a home address a moment later ("DNS rebinding"). For http the
# request therefore goes straight to the checked IP address. For https that is
# not possible (the site's certificate names the site, not its IP), but there
# the certificate check stops the trick: a device at home has no certificate
# for the trickster's site name.
function Get-AddressToConnect([string]$url, [Net.IPAddress]$checkedIp) {
    $uri = [Uri]$url
    if ($uri.Scheme -ne 'http') { return $uri }
    $pinned = New-Object UriBuilder($uri)
    $pinned.Host = $(if ($checkedIp.AddressFamily -eq 'InterNetworkV6') { "[$checkedIp]" } else { "$checkedIp" })
    return $pinned.Uri
}

# Downloads a page and returns { status, url, type, html }.
# "$form" (optional) is sent as a form, like pressing "Search" on a web page.
function Get-WebPage($url, $form) {
    for ($redirects = 0; $redirects -lt 5; $redirects++) {
        $checkedIp = Assert-PublicUrl $url
        $connectTo = Get-AddressToConnect $url $checkedIp

        # Build the request: a form POST if there is a form, otherwise a normal GET
        if ($form) {
            $request = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Post, $connectTo)
            $fields = New-Object 'System.Collections.Generic.Dictionary[string,string]'
            foreach ($field in $form.PSObject.Properties) { $fields[$field.Name] = [string]$field.Value }
            $request.Content = New-Object System.Net.Http.FormUrlEncodedContent($fields)
        } else {
            $request = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, $connectTo)
        }
        # When connecting by IP address, still tell the site which site we want
        $request.Headers.Host = ([Uri]$url).Authority
        $request.Headers.UserAgent.ParseAdd((Get-UserAgent $url))
        $response = $Web.SendAsync($request).GetAwaiter().GetResult()

        # Redirect: go to the new address (as a normal GET) and check it again
        $code = [int]$response.StatusCode
        if ($code -ge 300 -and $code -lt 400 -and $response.Headers.Location) {
            $url = (New-Object Uri([Uri]$url, $response.Headers.Location)).AbsoluteUri
            $form = $null
            continue
        }

        # Only text-like pages are useful to the model
        $type = "$($response.Content.Headers.ContentType.MediaType)"
        if ($type -and $type -notmatch 'html|text|xml|json') {
            return @{ status = $code; url = $url; type = $type; html = '' }
        }

        # Turn the bytes into text using the page's character set (UTF-8 if unknown)
        $bytes = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
        $charset = $response.Content.Headers.ContentType.CharSet
        if (-not $charset) {
            $start = [Text.Encoding]::ASCII.GetString($bytes, 0, [Math]::Min(4096, $bytes.Length))
            if ($start -match '<meta[^>]+charset=["'']?([\w-]+)') { $charset = $Matches[1] }
        }
        $encoding = [Text.Encoding]::UTF8
        if ($charset) { try { $encoding = [Text.Encoding]::GetEncoding($charset.Trim('"')) } catch {} }

        return @{ status = $code; url = $url; type = $type; html = $encoding.GetString($bytes) }
    }
    throw 'Too many redirects'
}

# Same as Get-WebPage, but returns { error } instead of stopping when something goes wrong
function Get-WebPageSafely($url, $form) {
    try {
        return (Get-WebPage $url $form)
    } catch {
        $problem = $_.Exception.GetBaseException()
        if ($problem -is [Threading.Tasks.TaskCanceledException]) { return @{ error = 'The site took too long to answer' } }
        return @{ error = $problem.Message }
    }
}
