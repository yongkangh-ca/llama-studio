# =====================================================================
#  Offline library: searches and reads the books in the offline library
#  for the model's library tools   (loaded by Server.ps1)
#
#  The books are .zim files from Kiwix (an offline Wikipedia, dictionaries,
#  programming docs...). The library folder (Settings, "libraryFolder") holds:
#    kiwix-tools\kiwix-serve.exe   Kiwix's own program that searches .zim files
#    kiwix-tools\kiwix-manage.exe  makes the book list kiwix-serve reads
#    zim\*.zim                     the books
#
#  kiwix-serve is started the first time the model searches, listens only on
#  this computer (127.0.0.1, port "libraryPort" in config\app.json), and is
#  stopped when the app closes (whenClosing: Stop-Library).
#  Nothing here goes on the internet.
# =====================================================================

$LibraryAddress  = "http://127.0.0.1:$([int]$App.libraryPort)"
$LibraryListFile = Join-Path $DataDir 'library.xml'         # the book list for kiwix-serve
$LibraryListKey  = Join-Path $DataDir 'library-books.txt'   # the books library.xml was made from
$Library = @{ Process = $null; Folder = ''; Languages = @() }

# The collections the model can choose from, and the Kiwix tags of their books.
# Each book in the Kiwix catalog has tags; these were read from it on 2026-12-16.
$LibraryCollections = [ordered]@{
    encyclopedia = @('wikipedia')
    dictionary   = @('wiktionary')
    programming  = @('devdocs', 'stack_exchange', 'wikibooks', 'freeCodeCamp', 'archlinux', 'gentoo')
}

# Its own web client: WebPages.ps1's refuses addresses on this computer, on purpose
$LibraryClient = New-Object System.Net.Http.HttpClient
$LibraryClient.Timeout = [TimeSpan]::FromSeconds(30)

# The library folder from Settings, as a full path ('' if none is set)
function Get-LibraryFolder {
    $folder = ([string](Read-Settings).page.libraryFolder).Trim().Trim('"')
    if (-not $folder -or -not [IO.Path]::IsPathRooted($folder)) { return '' }
    return [IO.Path]::GetFullPath($folder).TrimEnd('\')
}

# The .zim files in the library's zim folder (not the ".zim.part" files still downloading)
function Get-LibraryBooks($folder) {
    $zimFolder = Join-Path $folder 'zim'
    if (-not (Test-Path $zimFolder)) { return @() }
    return @(Get-ChildItem $zimFolder -File | Where-Object { $_.Extension -eq '.zim' } | Sort-Object Name)
}

# What the Settings window shows: is the library there, and how many books it has.
# Only looks at the folder; does not start kiwix-serve.
function Get-LibraryStatus {
    $folder = Get-LibraryFolder
    if (-not $folder) { return @{ folder = ''; problem = 'No library folder is set.' } }
    $problem = Find-LibraryProblem $folder
    $books = $(if ($problem) { @() } else { Get-LibraryBooks $folder })
    return @{ folder = $folder; problem = $problem; books = $books.Count; running = [bool](Test-LibraryRunning) }
}

# Says what is missing in the library folder, or $null if all is there
function Find-LibraryProblem($folder) {
    if (-not (Test-Path $folder)) { return "The library folder $folder can't be found. If it is on a USB drive, plug it in." }
    if (-not (Test-Path (Join-Path $folder 'kiwix-tools\kiwix-serve.exe'))) { return "kiwix-serve.exe is missing: put Kiwix's kiwix-tools folder into $folder." }
    if ((Get-LibraryBooks $folder).Count -eq 0) { return "No books yet: put .zim files into $folder\zim." }
    return $null
}

# True if kiwix-serve answers on the library port
function Test-LibraryRunning {
    try {
        $answer = $LibraryClient.GetStringAsync("$LibraryAddress/catalog/v2/languages").GetAwaiter().GetResult()
        return $answer -match 'opds'
    } catch { return $false }
}

# Makes library.xml again if the books changed since last time (new downloads, removed files).
# kiwix-manage is run with "&", which quotes paths with spaces correctly.
function Update-LibraryList($folder) {
    $books = Get-LibraryBooks $folder
    $key = ($books | ForEach-Object { "$($_.FullName)|$($_.Length)" }) -join "`n"
    if ((Test-Path $LibraryListFile) -and (Test-Path $LibraryListKey) -and
        ([IO.File]::ReadAllText($LibraryListKey) -eq $key)) { return }

    Remove-Item $LibraryListFile -ErrorAction SilentlyContinue
    $manage = Join-Path $folder 'kiwix-tools\kiwix-manage.exe'
    $booksPerCall = 40   # keeps each command line well below Windows' length limit
    for ($start = 0; $start -lt $books.Count; $start += $booksPerCall) {
        $paths = @($books[$start..([Math]::Min($start + $booksPerCall, $books.Count) - 1)].FullName)
        & $manage $LibraryListFile add @paths 2>&1 | Out-Null
    }
    [IO.File]::WriteAllText($LibraryListKey, $key)
}

# Starts kiwix-serve if it is not running yet, and waits until it answers.
# Throws a message the model can pass on if the library can't be used.
function Start-Library {
    $folder = Get-LibraryFolder
    if (-not $folder) { throw 'No offline library is set up. The user can choose its folder in Settings.' }
    $isOurs = $Library.Process -and -not $Library.Process.HasExited
    if ($isOurs -and $Library.Folder -eq $folder) { return }
    if ($isOurs) { Stop-Library }   # the folder changed in Settings

    $problem = Find-LibraryProblem $folder
    if ($problem) { throw $problem }
    Update-LibraryList $folder

    # One left from an earlier run (the app was stopped by force) is used as it is
    if (-not (Test-LibraryRunning)) {
        $serve = Join-Path $folder 'kiwix-tools\kiwix-serve.exe'
        $arguments = "--address=127.0.0.1 --port=$([int]$App.libraryPort) --library ""$LibraryListFile"""
        $Library.Process = Start-Process -FilePath $serve -ArgumentList $arguments -WindowStyle Hidden -PassThru
        $deadline = (Get-Date).AddSeconds([int](Get-Limit 'libraryStartSeconds'))
        while (-not (Test-LibraryRunning)) {
            if ($Library.Process.HasExited) { throw 'kiwix-serve stopped while starting. Is a .zim file broken or still downloading?' }
            if ((Get-Date) -gt $deadline) { throw 'kiwix-serve did not start in time.' }
            Start-Sleep -Milliseconds 300
        }
    }
    $Library.Folder = $folder
    $Library.Languages = @(Get-LibraryLanguages)
}

# Stops kiwix-serve, but only the one this app started
function Stop-Library {
    if ($Library.Process -and -not $Library.Process.HasExited) {
        try { $Library.Process.Kill() } catch {}
    }
    $Library.Process = $null
}

# The languages of the books, e.g. "eng", "zho". kiwix-serve searches several books at
# once only if they are in the same language, so each language is searched on its own.
function Get-LibraryLanguages {
    $catalog = [xml]$LibraryClient.GetStringAsync("$LibraryAddress/catalog/v2/languages").GetAwaiter().GetResult()
    return @($catalog.feed.entry | ForEach-Object { $_.language } | Where-Object { $_ })
}

# Searches the library. $collection: 'everything' or a name in $LibraryCollections.
# Returns a list of { title, link, book, snippet }, mixing the books' answers.
function Search-Library([string]$query, [string]$collection) {
    if (-not $query.Trim()) { throw 'No search words given.' }
    Start-Library

    $tags = @($null)   # $null = no tag: every book in that language
    if ($collection -and $collection -ne 'everything') {
        if (-not $LibraryCollections.Contains($collection)) { throw "Unknown collection ""$collection"". Use: everything, $($LibraryCollections.Keys -join ', ')." }
        $tags = $LibraryCollections[$collection]
    }

    # Chinese, Japanese or Korean writing: search the Chinese books first
    $languages = @($Library.Languages)
    if ($query -match '[\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]') { $languages = @($languages | Sort-Object { $_ -ne 'zho' }) }
    else { $languages = @($languages | Sort-Object { $_ -ne 'eng' }) }

    # A list of lists: PowerShell 5.1 would flatten them if they were simply output
    $answerLists = New-Object System.Collections.ArrayList
    foreach ($language in $languages) {
        foreach ($tag in $tags) { [void]$answerLists.Add(@(Get-LibraryResults $query $language $tag)) }
    }
    return @(Merge-InTurns $answerLists ([int](Get-Limit 'libraryResults')))
}

# One search in kiwix-serve: one language, maybe one tag
function Get-LibraryResults([string]$query, [string]$language, $tag) {
    $address = "$LibraryAddress/search?format=xml&pageLength=$([int](Get-Limit 'libraryResults'))" +
               "&pattern=$([Uri]::EscapeDataString($query))&books.filter.lang=$language"
    if ($tag) { $address += "&books.filter.tag=$([Uri]::EscapeDataString($tag))" }

    $response = $LibraryClient.GetAsync($address).GetAwaiter().GetResult()
    # 400 = no book has this language and tag: nothing to find there
    if (-not $response.IsSuccessStatusCode) { return @() }
    $bytes = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
    $answer = [xml][Text.Encoding]::UTF8.GetString($bytes)

    return @(foreach ($item in @($answer.rss.channel.item)) {
        if (-not $item) { continue }
        @{
            title   = [string]$item.title
            link    = [string]$item.link
            book    = [string]$item.book.title
            # The snippet marks the found words with <b>; the model needs plain text
            snippet = ([string]$item.description -replace '<[^>]+>', '').Trim()
        }
    })
}

# Takes one from each list in turn (first of each, then second of each...), up to $count.
# The books rank their own answers, but not against each other, so each gets a fair turn.
function Merge-InTurns($lists, [int]$count) {
    $merged = New-Object System.Collections.ArrayList
    for ($place = 0; $merged.Count -lt $count; $place++) {
        $tookAny = $false
        foreach ($list in $lists) {
            if ($place -lt $list.Count -and $merged.Count -lt $count) { [void]$merged.Add($list[$place]); $tookAny = $true }
        }
        if (-not $tookAny) { break }
    }
    return $merged
}

# Reads one page of a book, by the link a search gave: { link, html }.
# Only book pages (/content/...) can be read, nothing else kiwix-serve offers.
function Read-LibraryPage([string]$link) {
    if ($link -notmatch '^/content/[^?#]+$' -or $link -match '\.\.') {
        throw "Not a library link. Use a link from search_library, starting with /content/."
    }
    Start-Library
    $response = $LibraryClient.GetAsync("$LibraryAddress$link").GetAwaiter().GetResult()
    if ([int]$response.StatusCode -eq 404) { throw "This page is not in the library: $link" }
    if (-not $response.IsSuccessStatusCode) { throw "kiwix-serve answered with error $([int]$response.StatusCode)." }
    $bytes = $response.Content.ReadAsByteArrayAsync().GetAwaiter().GetResult()
    return @{ link = $link; html = [Text.Encoding]::UTF8.GetString($bytes) }
}
