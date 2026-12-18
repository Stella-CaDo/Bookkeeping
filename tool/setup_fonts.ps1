$ErrorActionPreference = 'Stop'
$fonts = Join-Path $PSScriptRoot '../assets/fonts'
$archive = [System.IO.Path]::GetTempFileName()
try {
    Invoke-WebRequest -UseBasicParsing -Uri 'https://developer.huawei.com/images/download/general/HarmonyOS-Sans.zip' -OutFile $archive
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne 'FB02C86E358CD9AAD8D4DFA957EE502381E7EE2E94499A9133ADD4324B6CE69A') {
        throw 'Unexpected archive checksum. Check the official Huawei download before updating fonts.'
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::OpenRead($archive)
    try {
        foreach ($file in 'HarmonyOS_Sans_SC_Regular.ttf', 'HarmonyOS_Sans_SC_Medium.ttf', 'HarmonyOS_Sans_SC_Bold.ttf', 'LICENSE.txt') {
            $entry = $zip.GetEntry("HarmonyOS Sans/HarmonyOS_Sans_SC/$file")
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $fonts $file), $true)
        }
    } finally {
        $zip.Dispose()
    }
} finally {
    Remove-Item -LiteralPath $archive
}
