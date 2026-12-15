# =====================================================================
#  The Model part of Llama Code's real window, clicked as a user would:
#  no model picked at first, pick one, Load, Ready, an answer on the Dashboard,
#  the Connection part (address, model name, context length),
#  Eject, a model that fails (the log shows), and closing the window with a
#  model loaded (it is ejected).
#
#  The page saves its choices in Llama Code\config\settings.json, and the
#  dashboard's answers in data\requests.json: the test keeps the user's files
#  and puts them back at the end. Loads the smallest model twice.
#  Close Llama Code (and any app window started with DevTools) first.
#  Run:  powershell -NoProfile -ExecutionPolicy Bypass -File "Llama Code\tests\page.model-test.ps1"
# =====================================================================

. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

if (@(Get-LlamaServers).Count -gt 0) { throw 'A model is running. Eject it first.' }
$modelPath = Find-TestModel
$badModel = Join-Path $env:TEMP 'llama-code-test-not-a-model.gguf'
$userSettings = Save-AppSettings 'Llama Code'
$userRequests = Save-AppSettings 'Llama Code' 'data\requests.json'
$window = $null

# JavaScript pieces. JSON.stringify(...) puts a PowerShell path into the code safely.
$pathInJs = ConvertTo-Json $modelPath
$readState = "(() => document.getElementById('modelState').textContent)()"
$readButton = "(() => document.getElementById('loadButton').textContent + '|' + document.getElementById('loadButton').disabled)()"

try {
    Remove-Item $userSettings.file -ErrorAction SilentlyContinue   # start as on a new computer
    Remove-Item $userRequests.file -ErrorAction SilentlyContinue
    $window = Start-TestWindow 'Llama Code'

    Write-Output '--- At first: nothing picked, nothing loaded'
    Test-Check 'no model is picked' ((Invoke-PageScript $window "(() => document.getElementById('modelSelect').value)()") -eq '')
    Test-Check 'Load is not possible yet' ((Invoke-PageScript $window $readButton) -eq 'Load|true')
    $state = Wait-PageValue $window $readState { param($v) $v -like 'No model loaded*' } 10
    Test-Check 'the state says no model' ($state -like 'No model loaded*') $state
    $empty = Invoke-PageScript $window "(() => !document.getElementById('dashHistoryEmpty').hidden && document.getElementById('dashHistoryTable').hidden)()"
    Test-Check 'dashboard: no answers yet' ($empty -eq 'True')
    $connection = Invoke-PageScript $window "(() => [document.getElementById('connAddress').textContent, document.getElementById('connModel').textContent, document.getElementById('connModelCopy').disabled].join('|'))()"
    Test-Check 'connection: the address, and no model name yet' ($connection -eq 'http://127.0.0.1:8081/v1|Load a model first|true') $connection

    Write-Output '--- Pick the smallest model, context 16,384'
    Invoke-PageScript $window @"
(() => {
  const select = document.getElementById('modelSelect');
  select.value = $pathInJs;
  select.dispatchEvent(new Event('change'));
  const context = document.getElementById('contextSize');
  context.value = '16384';
  context.dispatchEvent(new Event('change'));
  return select.value;
})()
"@ | Out-Null
    $hint = Invoke-PageScript $window "(() => document.getElementById('memoryHint').textContent)()"
    Test-Check 'the memory hint talks about the model' ($hint -like 'Model *') $hint
    Test-Check 'Load is possible now' ((Invoke-PageScript $window $readButton) -eq 'Load|false')

    Write-Output '--- Load'
    Invoke-PageScript $window "(() => { document.getElementById('loadButton').click(); return 1; })()" | Out-Null
    $state = Wait-PageValue $window $readState { param($v) $v -like 'Ready*' -or $v -like '*stopped*' }
    Test-Check 'the state says Ready' ($state -like 'Ready*') $state
    Test-Check 'the state shows the context size' ($state -like '*of 16,384 tokens*') $state
    Test-Check 'the button says Eject' ((Invoke-PageScript $window $readButton) -eq 'Eject|false')
    Test-Check 'the choices are locked while the model runs' ((Invoke-PageScript $window "(() => document.getElementById('contextSize').disabled)()") -eq 'True')
    $saved = [IO.File]::ReadAllText($userSettings.file) | ConvertFrom-Json
    Test-Check 'the choice is saved for next time' ($saved.page.model -eq $modelPath -and $saved.page.contextSize -eq '16384')

    Write-Output '--- The dashboard: an answer, as Cline would ask for it'
    $dashState = Wait-PageValue $window "(() => document.getElementById('dashState').textContent)()" { param($v) $v -eq 'Idle' } 10
    Test-Check 'dashboard: the model is idle' ($dashState -eq 'Idle') $dashState
    $body = @{ messages = @(@{ role = 'user'; content = 'Say hello in five words.' }); max_tokens = 40
               chat_template_kwargs = @{ enable_thinking = $false } } | ConvertTo-Json -Depth 5
    Invoke-RestMethod 'http://127.0.0.1:8081/v1/chat/completions' -Method Post -Body $body -ContentType 'application/json' | Out-Null
    $rows = Wait-PageValue $window "(() => document.querySelectorAll('#dashHistory tr').length)()" { param($v) [int]$v -ge 1 } 15
    Test-Check 'dashboard: the answer is in the table' ([int]$rows -eq 1) "rows=$rows"
    $speed = Invoke-PageScript $window "(() => document.getElementById('dashWriteSpeed').textContent)()"
    Test-Check 'dashboard: the writing speed is shown' ([double]::TryParse($speed, [ref]$null) -and [double]$speed -gt 0) $speed
    $context = Invoke-PageScript $window "(() => document.getElementById('dashContextValue').textContent)()"
    Test-Check 'dashboard: the conversation size bar has numbers' ($context -like '* of 16,384 tokens') $context
    $sizeWords = Invoke-PageScript $window "(() => [document.querySelector('#dashContextValue').parentElement.querySelector('.tile-label').textContent, document.getElementById('dashContextNote').textContent].join('|'))()"
    Test-Check 'dashboard: the bar is named "Conversation size" and says a new task starts small' ($sizeWords -like 'Conversation size|*a new task starts small') $sizeWords
    # The Cline part's last check follows the model (read every few seconds)
    $loadedLine = Wait-PageValue $window "(() => [...document.querySelectorAll('#clineChecks li')].pop().className)()" { param($v) $v -eq 'cline-check ok' } 15
    Test-Check 'Cline part: "the model is loaded" turns OK' ($loadedLine -eq 'cline-check ok') $loadedLine
    $shortName = [IO.Path]::GetFileNameWithoutExtension($modelPath) -replace '-00001-of-\d{5}$', ''
    $connection = Invoke-PageScript $window "(() => [document.getElementById('connModel').textContent, document.getElementById('connContext').textContent, document.getElementById('connModelCopy').disabled].join('|'))()"
    Test-Check 'connection: the model name and context length' ($connection -eq "$shortName|16384|false") $connection
    $aider = Invoke-PageScript $window "(() => document.getElementById('connAider').textContent)()"
    Test-Check 'connection: the Aider line has the address and model' ($aider -eq "aider --openai-api-base http://127.0.0.1:8081/v1 --openai-api-key local --model openai/$shortName") $aider

    Write-Output '--- Eject'
    Invoke-PageScript $window "(() => { document.getElementById('loadButton').click(); return 1; })()" | Out-Null
    $state = Wait-PageValue $window $readState { param($v) $v -like 'No model loaded*' } 20
    Test-Check 'the state says no model again' ($state -like 'No model loaded*') $state
    Test-Check 'no llama-server left' (@(Get-LlamaServers).Count -eq 0)

    Write-Output '--- A file that is not a model: the log shows'
    [IO.File]::WriteAllText($badModel, 'this is not a model')
    $badInJs = ConvertTo-Json $badModel
    Invoke-PageScript $window @"
(async () => {
  const { callControl } = await import('./js/api.js');
  await callControl('/api/load', { model: $badInJs, ctx: 8192, ngl: '', flashAttn: true, draft: '' });
  return 1;
})()
"@ | Out-Null
    $state = Wait-PageValue $window $readState { param($v) $v -like '*stopped*' } 30
    Test-Check 'the state says the model stopped' ($state -like '*stopped*') $state
    $logShown = Wait-PageValue $window "(() => !document.getElementById('errorLog').hidden && document.getElementById('errorLog').textContent.length > 0)()" { param($v) $v -eq 'True' } 10
    Test-Check 'the log is shown' ($logShown -eq 'True')

    Write-Output '--- Close the window with a model loaded: it is ejected'
    Invoke-PageScript $window "(() => { document.getElementById('loadButton').click(); return 1; })()" | Out-Null
    # Only "Ready" ends the wait: right after the click the old "stopped" may still show
    $state = Wait-PageValue $window $readState { param($v) $v -like 'Ready*' }
    Test-Check 'loaded again after the failed one' ($state -like 'Ready*') $state
    Stop-TestWindow $window
    $window = $null
    Start-Sleep 2
    Test-Check 'the window and its server are closed' (-not (Test-PortListening 8789))
    Test-Check 'its model was ejected' (@(Get-LlamaServers).Count -eq 0)
    Test-Check 'the note is gone' ($null -eq (Read-ModelOwnerFile))
} finally {
    Stop-TestWindow $window
    Restore-AppSettings $userSettings
    Restore-AppSettings $userRequests
    Remove-Item $badModel -ErrorAction SilentlyContinue
}

Complete-Test
