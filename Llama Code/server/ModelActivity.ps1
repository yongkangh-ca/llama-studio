# =====================================================================
#  ModelActivity: what the loaded model is doing right now  (loaded by Server.ps1)
#
#  Asks llama-server's /slots address. A "slot" is one conversation the model
#  can work on. llama-server opens 4 by default; they share one context (its
#  memory for conversations), and a request (from a coding agent, for example) goes to
#  any of them. So all slots are looked at: the one working now, or else the
#  one that worked last.
# =====================================================================

# @{ working; phase; contextUsed; contextSize; written }, or $null if llama-server
# does not answer (still loading, or not running).
#   phase       'reading' (the request) or 'writing' (the answer) while working; '' when idle
#   contextUsed tokens of the current (or last) conversation: the request, and the answer so far
#   written     tokens written so far for the request being worked on
function Get-ModelActivity {
    try {
        $request = [Net.HttpWebRequest]::Create("http://127.0.0.1:$ModelPort/slots")
        $request.Timeout = 800   # the page asks every 2 seconds: never wait long
        $response = $request.GetResponse()
        $reader = New-Object IO.StreamReader($response.GetResponseStream())
        # Assign first: in PowerShell 5.1, @(... | ConvertFrom-Json) on a JSON list
        # would give a list that holds the whole list as one item
        $parsed = $reader.ReadToEnd() | ConvertFrom-Json
        $slots = @($parsed)
        $response.Close()
    } catch { return $null }
    if ($slots.Count -eq 0) { return $null }

    # The slot working now; else the one with the newest task (a higher task number is newer)
    $slot = $slots | Where-Object { $_.is_processing } | Select-Object -First 1
    if (-not $slot) {
        $slot = $slots | Where-Object { $null -ne $_.id_task } | Sort-Object { [int]$_.id_task } -Descending | Select-Object -First 1
    }
    if (-not $slot) { $slot = $slots[0] }

    $written = 0
    if ($slot.next_token) { $written = [int]@($slot.next_token)[0].n_decoded }
    $working = [bool]$slot.is_processing
    $phase = ''
    if ($working) { $phase = $(if ($written -gt 0) { 'writing' } else { 'reading' }) }

    return @{
        working     = $working
        phase       = $phase
        contextUsed = [int]$slot.n_prompt_tokens + $(if ($working) { $written } else { 0 })
        contextSize = [int]$slot.n_ctx
        written     = $written
    }
}
