$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$patterns = @(
  'package:flutter/material\.dart',
  'package:flutter/cupertino\.dart',
  '//\s*ignore:'
)
$hits = @()
Get-ChildItem -Path (Join-Path $root 'lib'), (Join-Path $root 'test') -Recurse -Filter *.dart | ForEach-Object {
  foreach ($pat in $patterns) {
    $matches = Select-String -Path $_.FullName -Pattern $pat
    if ($matches) { $hits += $matches }
  }
}
if ($hits.Count -gt 0) {
  $hits | ForEach-Object { Write-Output "$($_.Path):$($_.LineNumber): $($_.Line.Trim())" }
  exit 1
}
Write-Output 'Zero deprecated imports or ignore comments found.'
