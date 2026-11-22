# Checks CheckYourNouns/wwwroot/nouns.json after the word list has been edited. Errors (the script
# exits with 1): a language missing, a gender code the language doesn't have, a word longer than 10
# letters (spaces and hyphens count, the OE ligature counts as two), or one that can't be typed on
# its language's keyboard. Warnings: a word of one letter (the game skips it, like the Danish word for island),
# "a"/"an" that looks wrong, and an English word used twice without a "label" telling the two
# apart. Each message gives the line in nouns.json.
#   powershell -File tools\check-nouns.ps1
# The letter rules mirror Language.LettersOf, KeyFor and CanType in CheckYourNouns/Game/Language.cs.
# Non-ASCII letters are written as \u escapes, because Windows PowerShell 5.1 reads a script without
# a byte order mark as ANSI.
param(
    [string]$Path = (Join-Path $PSScriptRoot "..\CheckYourNouns\wwwroot\nouns.json"),
    [int]$MaxLength = 10
)

function U([string]$s) { [regex]::Unescape($s) }

$nordicDa = "QWERTYUIOP\u00C5", "ASDFGHJKL\u00C6\u00D8", "ZXCVBNM"
$qwerty = "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"
$languages = [ordered]@{
    da = @{ Genders = "en", "et"; Rows = $nordicDa }
    en = @{ Genders = "a", "an"; Rows = $qwerty }
    de = @{ Genders = "der", "die", "das"; Rows = "QWERTZUIOP\u00DC", "ASDFGHJKL\u00D6\u00C4", "YXCVBNM\u00DF" }
    fr = @{ Genders = "m", "f"; Rows = "AZERTYUIOP", "QSDFGHJKLM", "WXCVBN" }
    it = @{ Genders = "m", "f"; Rows = $qwerty }
    es = @{ Genders = "m", "f"; Rows = "QWERTYUIOP", "ASDFGHJKL\u00D1", "ZXCVBNM" }
    sv = @{ Genders = "en", "ett"; Rows = "QWERTYUIOP\u00C5", "ASDFGHJKL\u00D6\u00C4", "ZXCVBNM" }
    no = @{ Genders = "en", "ei", "et"; Rows = $nordicDa }
}
foreach ($lang in $languages.Values) {
    $lang.KeySet = New-Object 'System.Collections.Generic.HashSet[char]'
    foreach ($c in (U ($lang.Rows -join "")).ToCharArray()) { [void]$lang.KeySet.Add($c) }
}

# Accented letters that aren't their own key are typed as the plain letter.
$folds = @(
    @((U "\u00C0\u00C1\u00C2\u00C3\u00C4\u00C5\u0100"), 'A'), @((U "\u00C7\u0106\u010C"), 'C'),
    @((U "\u00C8\u00C9\u00CA\u00CB\u0112\u0116\u0118"), 'E'), @((U "\u00CC\u00CD\u00CE\u00CF"), 'I'),
    @((U "\u00D1\u0143"), 'N'), @((U "\u00D2\u00D3\u00D4\u00D5\u00D6\u00D8"), 'O'),
    @((U "\u00D9\u00DA\u00DB\u00DC"), 'U'), @((U "\u00DD\u0178"), 'Y')
)
$oe = U "\u0152"

function Get-Letters([string]$word) { $word.Trim().ToUpperInvariant().Replace($oe, "OE") }

function Test-Typeable($lang, [string]$letters) {
    foreach ($c in $letters.ToCharArray()) {
        if (-not [char]::IsLetter($c) -or $lang.KeySet.Contains($c)) { continue }
        $plain = $null
        foreach ($f in $folds) { if ($f[0].IndexOf($c) -ge 0) { $plain = [char]$f[1]; break } }
        if ($null -eq $plain -or -not $lang.KeySet.Contains($plain)) { return $false }
    }
    return $true
}

# Windows PowerShell 5.1 passes the whole JSON array down the pipeline as one object; assigning it
# first and then wrapping it gives the array of nouns.
$json = Get-Content -Raw -Encoding UTF8 $Path | ConvertFrom-Json
$entries = @($json)
try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
$errors = New-Object System.Collections.Generic.List[string]
$warnings = New-Object System.Collections.Generic.List[string]
$english = New-Object "System.Collections.Generic.Dictionary[string,object]" ([StringComparer]::Ordinal)

for ($i = 0; $i -lt $entries.Count; $i++) {
    $entry = $entries[$i]
    $line = $i + 2  # nouns.json has "[" on line 1 and one noun per line after it
    foreach ($code in $languages.Keys) {
        $lang = $languages[$code]
        $value = $entry.$code
        if (-not $value) { $errors.Add("line ${line}: no '$code'"); continue }
        $gender, $word = $value -split " ", 2
        if (-not $word -or -not $word.Trim()) { $errors.Add("line ${line}: $code '$value' is not 'gender word'"); continue }
        $word = $word.Trim()
        if ($lang.Genders -notcontains $gender) {
            $errors.Add("line ${line}: $code gender '$gender' in '$value' (allowed: $($lang.Genders -join ', '))")
        }
        $letters = Get-Letters $word
        if ($letters.Length -gt $MaxLength) {
            $errors.Add("line ${line}: $code '$word' is $($letters.Length) letters long (max $MaxLength)")
        }
        if (@($letters.ToCharArray() | Where-Object { [char]::IsLetter($_) }).Count -lt 2) {
            $warnings.Add("line ${line}: $code '$word' has fewer than two letters, so the game skips it")
        }
        if (-not (Test-Typeable $lang $letters)) {
            $errors.Add("line ${line}: $code '$word' can't be typed on the $code keyboard")
        }
        if ($code -eq "en") {
            $vowel = (U "aeiou\u00E6\u00F8\u00E5\u00E4\u00F6\u00FC").IndexOf([char]::ToLowerInvariant($word[0])) -ge 0
            if ($gender -eq "a" -and $vowel -and $word -notmatch "^(uni|use|usu|eu|one|uti|uk)") {
                $warnings.Add("line ${line}: 'a $word'?")
            }
            if ($gender -eq "an" -and -not $vowel -and $word -notmatch "^(hour|hon|heir)") {
                $warnings.Add("line ${line}: 'an $word'?")
            }
            $labelled = $entry.label -and $entry.label.en
            if (-not $english.ContainsKey($word)) { $english[$word] = New-Object System.Collections.Generic.List[object] }
            $english[$word].Add(@{ Line = $line; Labelled = $labelled })
        }
    }
}

# The same English word twice (case-sensitive: "March" and "march" are different) needs a label
# on all but one of them, or the prompts look the same.
foreach ($word in $english.Keys) {
    $uses = $english[$word]
    $unlabelled = @($uses | Where-Object { -not $_.Labelled })
    if ($uses.Count -gt 1 -and $unlabelled.Count -gt 1) {
        $warnings.Add("lines $(($uses | ForEach-Object { $_.Line }) -join ', '): English '$word' twice without a label")
    }
}

foreach ($m in $warnings) { Write-Host "warning: $m" -ForegroundColor Yellow }
foreach ($m in $errors) { Write-Host "error: $m" -ForegroundColor Red }
Write-Host "$($entries.Count) nouns, $($errors.Count) errors, $($warnings.Count) warnings"
if ($errors.Count -gt 0) { exit 1 }
