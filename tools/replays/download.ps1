# Download W3Champions replays listed in urls.txt into the replays folder
# next to this script. Already downloaded files are skipped, so it can be
# stopped and run again any time. Waits when the site says "too many requests".
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$out = Join-Path $here "replays"
New-Item -ItemType Directory -Force -Path $out | Out-Null
$urls = Get-Content (Join-Path $here "urls.txt") | Where-Object { $_.Trim() -ne "" }
$wait = 60
$n = 0
foreach ($u in $urls) {
  $n++
  $id = ($u.Trim() -split "/")[-1]
  $file = Join-Path $out "$id.w3g"
  if (Test-Path $file) { continue }
  while ($true) {
    Start-Sleep -Seconds 8
    try {
      Invoke-WebRequest -Uri $u.Trim() -OutFile $file -UseBasicParsing -UserAgent "w3-replay-research"
      Write-Host "[$n/$($urls.Count)] $id"
      $wait = 60
      break
    } catch {
      if (Test-Path $file) { Remove-Item $file }
      $code = $_.Exception.Response.StatusCode.value__
      if ($code -eq 429) {
        Write-Host "too many requests, waiting $wait s"
        Start-Sleep -Seconds $wait
        $wait = [Math]::Min($wait * 2, 900)
      } else {
        Write-Host "[$n/$($urls.Count)] $id failed (HTTP $code), skipping"
        break
      }
    }
  }
}
Write-Host "done: $((Get-ChildItem $out -Filter *.w3g).Count) replays in $out"
