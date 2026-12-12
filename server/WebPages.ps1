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

# Only public web sites may be opened - never this computer or your home network.
# (Otherwise a web page could trick the model into opening e.g. http://127.0.0.1:8787/api/quit)
# Stops with a clear message if the address is not allowed or can't be found.
function Assert-PublicUrl($url) {
    $uri = $null
    if (-not [Uri]::TryCreate($url, 'Absolute', [ref]$uri) -or ($uri.Scheme -ne 'http' -and $uri.Scheme -ne 'https')) {
        throw "Not a web address (it must start with http:// or https://): $url"
    }
    try { $addresses = [Net.Dns]::GetHostAddresses($uri.DnsSafeHost) } catch { throw "Could not find the site $($uri.Host)" }

    foreach ($ip in $addresses) {
        $b = $ip.GetAddressBytes()
        $isPrivate = [Net.IPAddress]::IsLoopback($ip) -or $ip.IsIPv6LinkLocal -or $ip.IsIPv6SiteLocal -or
                     ($b.Length -eq 4 -and (
                         $b[0] -eq 0 -or $b[0] -eq 10 -or $b[0] -eq 127 -or
                         ($b[0] -eq 169 -and $b[1] -eq 254) -or
                         ($b[0] -eq 172 -and $b[1] -ge 16 -and $b[1] -le 31) -or
                         ($b[0] -eq 192 -and $b[1] -eq 168)))
        if ($isPrivate) { throw "Only public web sites can be opened, not addresses on this computer or network: $url" }
    }
}

# Downloads a page and returns { status, url, type, html }.
# "$form" (optional) is sent as a form, like pressing "Search" on a web page.
function Get-WebPage($url, $form) {
    for ($redirects = 0; $redirects -lt 5; $redirects++) {
        Assert-PublicUrl $url

        # Build the request: a form POST if there is a form, otherwise a normal GET
        if ($form) {
            $request = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Post, $url)
            $fields = New-Object 'System.Collections.Generic.Dictionary[string,string]'
            foreach ($field in $form.PSObject.Properties) { $fields[$field.Name] = [string]$field.Value }
            $request.Content = New-Object System.Net.Http.FormUrlEncodedContent($fields)
        } else {
            $request = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, $url)
        }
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
