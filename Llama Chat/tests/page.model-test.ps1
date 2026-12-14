# =====================================================================
#  Llama Chat's real window: the page starts, gets the config folder's
#  values (/api/config: limits.json and the model port), and talks to the
#  model at the address from config\app.json. No chat is saved.
#
#  The page saves its choices in config\settings.json: the test keeps the
#  user's file and puts it back. Loads the smallest model once.
#  Close Llama Chat (and any app window started with DevTools) first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Chat\tests\page.model-test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$userSettings = Save-AppSettings 'Llama Chat'
$limits = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\config\limits.json')) | ConvertFrom-Json
$window = $null

try {
    $window = Start-TestWindow 'Llama Chat'

    Write-Output '--- The config folder, as the page sees it'
    # The page's own copy of config.js (the same module main.js loaded)
    $seen = Wait-PageValue $window "(async () => { const c = await import('./js/config.js'); try { return c.limit('compactAt') + '|' + c.limit('maxToolRounds') + '|' + c.modelUrl(); } catch (e) { return 'not yet: ' + e.message; } })()" { param($v) $v -notlike 'not yet*' } 15
    Test-Check 'limits.json reaches the page' ($seen -like "$($limits.compactAt)|$($limits.maxToolRounds)|*") $seen
    Test-Check 'the model address comes from config\app.json (8080)' ($seen -like '*|http://127.0.0.1:8080') $seen
    $typo = Invoke-PageScript $window "(async () => { const c = await import('./js/config.js'); try { c.limit('noSuchName'); return 'no error'; } catch (e) { return e.message; } })()"
    Test-Check 'a name not in limits.json is an error, not a silent default' ($typo -like '*has no "noSuchName"*') $typo

    Write-Output '--- An answer through modelUrl()'
    $loadJs = ConvertTo-Json (New-TestLoad (Find-TestModel)) -Compress
    Invoke-PageScript $window "(async () => { const { callControl } = await import('./js/api.js'); await callControl('/api/load', $loadJs); return 1; })()" | Out-Null
    $ready = Wait-PageValue $window "(async () => { const { callControl } = await import('./js/api.js'); const s = await callControl('/api/status'); return String(s.ready || s.crashed); })()" { param($v) $v -eq 'True' -or $v -eq 'true' } 240
    Test-Check 'the model is loaded' ($ready -in 'True', 'true') $ready
    $answer = Invoke-PageScript $window @"
(async () => {
  const { streamChat } = await import('./js/model-api.js');
  let text = '';
  await streamChat({ messages: [{ role: 'user', content: 'Say OK.' }], max_tokens: 10,
                     chat_template_kwargs: { enable_thinking: false } }, undefined,
    (piece) => { const delta = piece.choices && piece.choices[0] && piece.choices[0].delta; if (delta && delta.content) text += delta.content; });
  return text || '(empty)';
})()
"@
    Test-Check 'the model answered on its port' ($answer -and $answer -ne '(empty)' -and $answer -notlike 'JS ERROR*') $answer
} finally {
    Stop-TestWindow $window   # closing the window ejects the model
    Restore-AppSettings $userSettings
}
Start-Sleep 2
Test-Check 'clean at the end: no llama-server' (@(Get-LlamaServers).Count -eq 0)

Complete-Test
