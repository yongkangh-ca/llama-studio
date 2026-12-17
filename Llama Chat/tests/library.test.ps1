# =====================================================================
#  The offline library (server\Library.ps1), through Llama Chat's server:
#  the status without a folder, searching, reading a page, refusing links
#  that are not book pages, and kiwix-serve stopping when the app closes.
#
#  Needs a real library folder with kiwix-tools and at least the DevDocs
#  Babel book (devdocs_en_babel_*.zim). Give its path with -LibraryFolder;
#  without one the library parts are skipped.
#  The user's settings and the library list files in data\ are put back.
# =====================================================================

param([string]$LibraryFolder = 'E:\Offline Library')
. (Join-Path $PSScriptRoot '..\..\tests\TestHelpers.ps1')

# Puts one value into the page settings, keeping the others (the server saves "page" whole)
function Set-PageSetting($server, [string]$name, $value) {
    $page = (Invoke-AppApi $server '/api/pagesettings').settings
    $settings = @{}
    if ($page) { foreach ($field in $page.PSObject.Properties) { $settings[$field.Name] = $field.Value } }
    $settings[$name] = $value
    Invoke-AppApi $server '/api/pagesettings' $settings | Out-Null
}

$kept = @(
    (Save-AppSettings 'Llama Chat'),
    (Save-AppSettings 'Llama Chat' 'data\library.xml'),
    (Save-AppSettings 'Llama Chat' 'data\library-books.txt')
)
$chat = $null
try {
    $chat = Start-TestServer 'Llama Chat'

    Write-Output '--- No library folder'
    Set-PageSetting $chat 'libraryFolder' ''
    $status = Invoke-AppApi $chat '/api/library/status'
    Test-Check 'status says no folder is set' ($status.problem -match 'No library folder') $status.problem
    $answer = Invoke-AppApi $chat '/api/library/search' @{ query = 'babel'; collection = 'everything' }
    Test-Check 'search explains how to set it up' ($answer.error -match 'Settings') $answer.error

    Write-Output '--- A folder that is not there'
    Set-PageSetting $chat 'libraryFolder' 'Z:\No Such Library'
    $status = Invoke-AppApi $chat '/api/library/status'
    Test-Check 'status says the folder is missing' ($status.problem -match "can't be found") $status.problem

    $hasBabel = (Test-Path (Join-Path $LibraryFolder 'kiwix-tools\kiwix-serve.exe')) -and
                @(Get-ChildItem (Join-Path $LibraryFolder 'zim') -Filter 'devdocs_en_babel_*.zim' -ErrorAction SilentlyContinue).Count -gt 0
    if (-not $hasBabel) {
        Write-Output "SKIP  the library parts: no kiwix-tools or Babel book in $LibraryFolder"
    } else {
        Write-Output "--- The real library: $LibraryFolder"
        Set-PageSetting $chat 'libraryFolder' $LibraryFolder
        $status = Invoke-AppApi $chat '/api/library/status'
        Test-Check 'status finds books, no problem' ($status.books -gt 0 -and -not $status.problem) "$($status.books) books, $($status.problem)"

        $answer = Invoke-AppApi $chat '/api/library/search' @{ query = 'babel preset env'; collection = 'programming' }
        $results = @($answer.results)
        Test-Check 'a programming search finds pages' ($results.Count -gt 0) $answer.error
        Test-Check 'results have title, link, book and plain snippet' (
            $results[0].title -and $results[0].link -like '/content/*' -and $results[0].book -and $results[0].snippet -notmatch '<b>')
        Test-Check 'at most libraryResults results' ($results.Count -le 8) "$($results.Count)"

        $babelLink = ($results | Where-Object { $_.book -eq 'Babel Docs' } | Select-Object -First 1).link
        $page = Invoke-AppApi $chat '/api/library/read' @{ link = $babelLink }
        Test-Check 'a result link can be read' ($page.html -match '<html' -and $page.html -match 'preset') $page.error

        $answer = Invoke-AppApi $chat '/api/library/search' @{ query = 'babel'; collection = 'everything' }
        Test-Check 'an "everything" search works' (@($answer.results).Count -gt 0) $answer.error
        $answer = Invoke-AppApi $chat '/api/library/search' @{ query = 'babel'; collection = 'cookbooks' }
        Test-Check 'an unknown collection is refused, naming the right ones' ($answer.error -match 'programming') $answer.error
        $answer = Invoke-AppApi $chat '/api/library/search' @{ query = '   '; collection = 'everything' }
        Test-Check 'empty search words are refused' ($answer.error -match 'No search words') $answer.error

        Write-Output '--- Only book pages can be read'
        foreach ($badLink in '/catalog/v2/entries', '/content/../catalog/v2/entries', 'http://example.com/', '/content/x?y=1') {
            $page = Invoke-AppApi $chat '/api/library/read' @{ link = $badLink }
            Test-Check "refused: $badLink" ($page.error -match 'Not a library link') $page.error
        }
        $page = Invoke-AppApi $chat '/api/library/read' @{ link = ($babelLink -replace '/[^/]+$', '/no-such-page') }
        Test-Check 'a missing page says so' ($page.error -match 'not in the library') $page.error

        Write-Output '--- kiwix-serve stops with the app'
        Test-Check 'kiwix-serve runs now' ((Invoke-AppApi $chat '/api/library/status').running)
        Stop-TestServer $chat
        $chat = $null
        Start-Sleep -Milliseconds 500
        $stillThere = $true
        try { Invoke-WebRequest "http://127.0.0.1:8790/" -UseBasicParsing -TimeoutSec 2 | Out-Null } catch { $stillThere = $false }
        Test-Check 'kiwix-serve is gone after the app closed' (-not $stillThere)
    }
} finally {
    if ($chat) { Stop-TestServer $chat }
    foreach ($file in $kept) { Restore-AppSettings $file }
}
Complete-Test
