$ErrorActionPreference='Stop'
# Active shared production policy checks. Legacy MST2 arithmetic is historical.
& (Join-Path $PSScriptRoot '../../../tools/test_scanner_reclaim.ps1')
