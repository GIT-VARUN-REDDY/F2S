Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Storage.StorageFile,Windows.Storage,ContentType=WindowsRuntime]
$null = [Windows.Storage.StorageFolder,Windows.Storage,ContentType=WindowsRuntime]
$null = [Windows.Media.Transcoding.MediaTranscoder,Windows.Media.Transcoding,ContentType=WindowsRuntime]
$null = [Windows.Media.Transcoding.PrepareTranscodeResult,Windows.Media.Transcoding,ContentType=WindowsRuntime]
$null = [Windows.Media.MediaProperties.MediaEncodingProfile,Windows.Media.MediaProperties,ContentType=WindowsRuntime]
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' }
function Await-Result($operation, [type]$resultType) {
    $task = $asTask.MakeGenericMethod($resultType).Invoke($null, @($operation))
    $task.GetAwaiter().GetResult()
}
$dir = (Resolve-Path '.promo-render').Path
$source = Await-Result ([Windows.Storage.StorageFile]::GetFileFromPathAsync((Join-Path $dir 'F2S-Promo.avi'))) ([Windows.Storage.StorageFile])
$folder = Await-Result ([Windows.Storage.StorageFolder]::GetFolderFromPathAsync($dir)) ([Windows.Storage.StorageFolder])
$target = Await-Result ($folder.CreateFileAsync('F2S-Promo.mp4', 'ReplaceExisting')) ([Windows.Storage.StorageFile])
$profile = [Windows.Media.MediaProperties.MediaEncodingProfile]::CreateMp4('HD720p')
$profile.Video.Width = 720
$profile.Video.Height = 1280
$profile.Video.FrameRate.Numerator = 24
$profile.Video.FrameRate.Denominator = 1
$transcoder = [Windows.Media.Transcoding.MediaTranscoder]::new()
$transcoder.AlwaysReencode = $true
$prepared = Await-Result ($transcoder.PrepareFileTranscodeAsync($source,$target,$profile)) ([Windows.Media.Transcoding.PrepareTranscodeResult])
if (!$prepared.CanTranscode) { throw $prepared.FailureReason }
$progressTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object { $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncActionWithProgress`1' }
$task = $progressTask.MakeGenericMethod([double]).Invoke($null,@($prepared.TranscodeAsync()))
$task.GetAwaiter().GetResult()
Get-Item (Join-Path $dir 'F2S-Promo.mp4') | Select-Object FullName,Length
