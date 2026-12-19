# =====================================================================
#  Http: reading requests and sending replies, and the security rules
#  for both  (loaded by Server.ps1; shared by every app)
# =====================================================================

# Which file types the pages may load, and how to label them
$ContentTypes = @{
    '.html'  = 'text/html; charset=utf-8'
    '.css'   = 'text/css; charset=utf-8'
    '.js'    = 'text/javascript; charset=utf-8'
    '.woff2' = 'font/woff2'
    '.svg'   = 'image/svg+xml'
    '.ico'   = 'image/x-icon'
    '.bcmap' = 'application/octet-stream'   # helper files for reading Chinese/Japanese/Korean PDFs
}

# ---------- Requests ----------

# Addresses under /api/ read and change things, so only this app's own pages may
# use them. They always send a POST with the header "X-Llama-Studio: 1".
# A picture or link in a model's answer, or another web site, cannot do that.
function Test-FromApp($request) {
    $origin = $request.Headers['Origin']
    return $request.HttpMethod -eq 'POST' -and
           $request.Headers['X-Llama-Studio'] -eq '1' -and
           (-not $origin -or $origin -eq "http://127.0.0.1:$ControlPort")
}

# The text the page sent, if any
function Read-BodyText($context) {
    if (-not $context.Request.HasEntityBody) { return '' }
    $reader = New-Object IO.StreamReader($context.Request.InputStream, [Text.Encoding]::UTF8)
    return $reader.ReadToEnd()
}

# ---------- Replies ----------

function Send-Json($context, $data, $statusCode = 200) {
    Send-JsonText $context ($data | ConvertTo-Json -Depth 6 -Compress) $statusCode
}

# Sends text that is already JSON, such as a chat file, without changing it
function Send-JsonText($context, $jsonText, $statusCode = 200) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($jsonText)
    $context.Response.StatusCode  = $statusCode
    $context.Response.ContentType = 'application/json; charset=utf-8'
    $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
}

# Sends file bytes with their type, e.g. a file the model may read
function Send-Bytes($context, $bytes, $type) {
    $context.Response.ContentType = $type
    $context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
}

# Sends a file for the pages ("/" is the app's start page, from config\app.json).
# It comes from the app's "web" folder, or else from shared\web (files every
# app uses, such as css/base.css). Anything outside those two folders is refused.
function Send-WebFile($context, $urlPath) {
    if ($urlPath -eq '/') { $urlPath = "/$StartPage" }
    $relative = [Uri]::UnescapeDataString($urlPath).TrimStart('/')    # e.g. css/base.css
    $fullPath = Find-WebFile $relative
    $type     = $(if ($fullPath) { $ContentTypes[[IO.Path]::GetExtension($fullPath).ToLower()] })
    if (-not $fullPath -or -not $type) {
        $context.Response.StatusCode = 404
        return
    }

    # Libraries in "vendor" never change, so the browser may keep them for a week.
    # Our own files are checked every time, so changes show up straight away.
    $cache = if ($relative -like 'vendor/*') { 'max-age=604800' } else { 'no-cache' }
    $context.Response.Headers.Add('Cache-Control', $cache)

    $policy = Get-SecurityPolicy $relative $type
    if ($policy) { $context.Response.Headers.Add('Content-Security-Policy', $policy) }

    Send-Bytes $context ([IO.File]::ReadAllBytes($fullPath)) $type
}

# The full path of a page file: in the app's web folder, or else in shared\web.
# $null when it is in neither, or when the path climbs out of them ("..\").
function Find-WebFile([string]$relative) {
    foreach ($folder in $WebDir, $SharedWebDir) {
        $fullPath = [IO.Path]::GetFullPath((Join-Path $folder $relative))
        $isInside = $fullPath.StartsWith($folder + '\', [StringComparison]::OrdinalIgnoreCase)
        if ($isInside -and (Test-Path -LiteralPath $fullPath -PathType Leaf)) { return $fullPath }
    }
    return $null
}

# What a page (or the calculator) may load and talk to ("Content-Security-Policy")
function Get-SecurityPolicy($relative, $type) {
    # The calculator's sandbox may only compute: no network requests, no other
    # scripts (see Llama Chat/web/js/tools/calculator-worker.js)
    if ($relative -eq 'js/tools/calculator-worker.js') {
        return "default-src 'none'; script-src 'unsafe-eval'"
    }
    # Our pages may load things only from this app and talk only to this app and
    # (Llama Chat) the model. So nothing in a model's answer or a model card (a picture, a
    # style...) can quietly send your data to a web site. Web pages for the
    # tools are downloaded by this server (WebPages.ps1).
    if ($type -like 'text/html*') {
        return (@(
            "default-src 'self'"
            "script-src 'self'"
            "style-src 'self' 'unsafe-inline'"
            "img-src 'self' data: blob:"
            "font-src 'self' data:"
            "connect-src 'self'" + (@($PageMayConnectTo | ForEach-Object { " $_" }) -join '')   # Llama Chat: also the model (config\app.json)
            "worker-src 'self' blob:"
            "object-src 'none'"
            "frame-src 'none'"
            "base-uri 'none'"
            "form-action 'none'"
        ) -join '; ')
    }
    return $null
}
