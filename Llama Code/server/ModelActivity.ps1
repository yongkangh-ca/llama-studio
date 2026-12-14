# =====================================================================
#  ModelActivity: what the loaded model is doing right now  (loaded by Server.ps1)
#
#  Asks llama-server's /slots address. A "slot" is one conversation the model
#  can work on; Llama Code's llama-server has one. It says whether the model
#  is working on a request (from Cline, for example), and how much of its
#  context (its memory for one conversation) the last request filled.
# =====================================================================

# @{ working = $true/$false; contextUsed = tokens; contextSize = tokens },
# or $null if llama-server does not answer (still loading, or not running).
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

    $slot = $slots[0]
    return @{
        working     = [bool]$slot.is_processing
        contextUsed = [int]$slot.n_prompt_tokens   # 0 until the first request
        contextSize = [int]$slot.n_ctx
    }
}
