param([string]$Serial = "")
$target = if ($Serial) { @("-s", $Serial) } else { @() }
adb @target emu kill
Write-Host "Emulator stop requested."
