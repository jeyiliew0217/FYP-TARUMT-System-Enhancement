param(
    [Parameter(Mandatory = $true)]
    [string]$ImagePath
)

try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    
    [Windows.Storage.StorageFile, Windows.Storage, ContentType = WindowsRuntime] | Out-Null
    [Windows.Graphics.Imaging.BitmapDecoder, Windows.Graphics, ContentType = WindowsRuntime] | Out-Null
    [Windows.Media.Ocr.OcrEngine, Windows.Foundation, ContentType = WindowsRuntime] | Out-Null
    [Windows.Storage.FileAccessMode, Windows.Storage, ContentType = WindowsRuntime] | Out-Null

    $asTaskGeneric = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { 
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' 
    }[0]

    function Wait-WinRT($Task, $Type, $StepName) {
        try {
            $method = $asTaskGeneric.MakeGenericMethod($Type)
            $netTask = $method.Invoke($null, @($Task))
            $netTask.Wait(5000) | Out-Null
            return $netTask.Result
        }
        catch {
            throw "Failed at step: $StepName. " + $_.Exception.ToString()
        }
    }

    $bytes = [System.IO.File]::ReadAllBytes((Resolve-Path $ImagePath).Path)
    $memStream = New-Object System.IO.MemoryStream(, $bytes)
    $randomStream = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream($memStream)

    $decoder = Wait-WinRT ([Windows.Graphics.Imaging.BitmapDecoder]::CreateAsync($randomStream)) ([Windows.Graphics.Imaging.BitmapDecoder]) "CreateAsync"
    $bitmap = Wait-WinRT ($decoder.GetSoftwareBitmapAsync()) ([Windows.Graphics.Imaging.SoftwareBitmap]) "GetSoftwareBitmapAsync"
    $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromUserProfileLanguages()
    if ($null -eq $engine) {
        $engine = [Windows.Media.Ocr.OcrEngine]::TryCreateFromLanguage(([Windows.Media.Ocr.OcrEngine]::AvailableRecognizerLanguages)[0])
    }
    $ocrResult = Wait-WinRT ($engine.RecognizeAsync($bitmap)) ([Windows.Media.Ocr.OcrResult]) "RecognizeAsync"
    
    $output = @{
        "success" = $true
        "text"    = $ocrResult.Text
        "lines"   = @($ocrResult.Lines | ForEach-Object { $_.Text })
    }
    $output | ConvertTo-Json -Compress
}
catch {
    $msg = $_.Exception.Message
    if ($_.Exception.InnerException) {
        $msg += " | Inner: " + $_.Exception.InnerException.Message
    }
    $errOutput = @{
        "success" = $false
        "error"   = $msg
        "text"    = ""
    }
    $errOutput | ConvertTo-Json -Compress
}
