# =====================================================================
#  Http: reading requests and sending replies, and the security rules
#  for both  (loaded by Server.ps1)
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

# Sends a file from one of the "web" folders. The address's first part says
# which ($WebFolders in Server.ps1): /chat/css/chat.css is Llama Chat\web\css\chat.css.
# Anything outside those folders is refused.
function Send-WebFile($context, $urlPath) {
    if ($urlPath -eq '/') { $context.Response.Redirect('/chat/chat.html'); return }
    $relative = [Uri]::UnescapeDataString($urlPath).TrimStart('/')    # e.g. chat/css/chat.css
    $folderName, $inFolder = $relative -split '/', 2
    $webDir = $WebFolders[$folderName]
    if (-not $webDir -or -not $inFolder) { $context.Response.StatusCode = 404; return }

    $fullPath = [IO.Path]::GetFullPath((Join-Path $webDir $inFolder))
    $type     = $ContentTypes[[IO.Path]::GetExtension($fullPath).ToLower()]

    $insideWebDir = $fullPath.StartsWith($webDir + '\', [StringComparison]::OrdinalIgnoreCase)
    if (-not $insideWebDir -or -not $type -or -not (Test-Path $fullPath -PathType Leaf)) {
        $context.Response.StatusCode = 404
        return
    }

    # Libraries in "vendor" never change, so the browser may keep them for a week.
    # Our own files are checked every time, so changes show up straight away.
    $cache = if ($relative -like 'shared/vendor/*') { 'max-age=604800' } else { 'no-cache' }
    $context.Response.Headers.Add('Cache-Control', $cache)

    $policy = Get-SecurityPolicy $relative $type
    if ($policy) { $context.Response.Headers.Add('Content-Security-Policy', $policy) }

    Send-Bytes $context ([IO.File]::ReadAllBytes($fullPath)) $type
}

# What a page (or the calculator) may load and talk to ("Content-Security-Policy")
function Get-SecurityPolicy($relative, $type) {
    # The calculator's sandbox may only compute: no network requests, no other
    # scripts (see Llama Chat/web/js/tools/calculator-worker.js)
    if ($relative -eq 'chat/js/tools/calculator-worker.js') {
        return "default-src 'none'; script-src 'unsafe-eval'"
    }
    # Our pages may load things only from this app and talk only to this app and
    # the model. So nothing in a model's answer or a model card (a picture, a
    # style...) can quietly send your data to a web site. Web pages for the
    # tools are downloaded by this server (WebPages.ps1).
    if ($type -like 'text/html*') {
        return (@(
            "default-src 'self'"
            "script-src 'self'"
            "style-src 'self' 'unsafe-inline'"
            "img-src 'self' data: blob:"
            "font-src 'self' data:"
            "connect-src 'self' http://127.0.0.1:$ModelPort"
            "worker-src 'self' blob:"
            "object-src 'none'"
            "frame-src 'none'"
            "base-uri 'none'"
            "form-action 'none'"
        ) -join '; ')
    }
    return $null
}
