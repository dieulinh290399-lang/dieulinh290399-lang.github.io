# Đồng bộ số liệu bị khoá (chỉ thành viên đã duyệt xem được) với Supabase, thay vì để công khai trong kho GitHub.
#   -Mode pull : tải số liệu đã lưu về thư mục data/ (trước khi các script cập nhật chạy)
#   -Mode push : đẩy lên những file đã thay đổi
# Mã bí mật: biến môi trường SUPABASE_UPLOAD_TOKEN (GitHub Secrets) hoặc file secrets/supabase-upload.json trên máy.
param([ValidateSet('pull', 'push')][string]$Mode = 'push')
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$url = 'https://mevspwhlqaammatdcicx.supabase.co'
$key = 'sb_publishable_-VYfbapUo4rEhz9IHvJFOQ_k2oAgyMY'   # khoá công khai của dự án (ai cũng thấy được, không phải bí mật)
$stateFile = Join-Path $root 'data/.sync-state.json'      # mã băm lần đồng bộ trước (không đưa lên GitHub)

$token = $env:SUPABASE_UPLOAD_TOKEN
if (-not $token) {
  $f = Join-Path $root 'secrets/supabase-upload.json'
  if (Test-Path $f) { $token = ([System.IO.File]::ReadAllText($f) | ConvertFrom-Json).token }
}
if (-not $token) { Write-Host 'Chưa có mã đồng bộ Supabase, bỏ qua.'; exit 0 }
$headers = @{ apikey = $key; 'Content-Type' = 'application/json; charset=utf-8' }

# Danh sách file bị khoá: tên trên Supabase -> đường dẫn trong data/
function Get-Protected {
  $list = [ordered]@{ 'vi-mo' = 'data/vi-mo.json'; 'gia-cp' = 'data/gia-cp.json' }
  $dir = Join-Path $root 'data/vi-mo'
  if (Test-Path $dir) { foreach ($f in Get-ChildItem $dir -Filter *.json) { $list['vi-mo/' + $f.BaseName] = 'data/vi-mo/' + $f.Name } }
  return $list
}
function Get-Hash([string]$path) { $b = [System.IO.File]::ReadAllBytes($path); return [BitConverter]::ToString((New-Object Security.Cryptography.SHA256Managed).ComputeHash($b)).Replace('-', '') }

if ($Mode -eq 'pull') {
  $body = @{ p_token = $token } | ConvertTo-Json
  $r = Invoke-WebRequest "$url/rest/v1/rpc/download_data" -Method Post -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($body)) -UseBasicParsing -TimeoutSec 90
  $rows = [System.Text.Encoding]::UTF8.GetString($r.RawContentStream.ToArray()) | ConvertFrom-Json
  $state = [ordered]@{}
  $n = 0
  foreach ($row in @($rows)) {
    $name = [string]$row.name
    $rel = if ($name -like 'vi-mo/*') { 'data/vi-mo/' + $name.Substring(6) + '.json' } else { "data/$name.json" }
    $path = Join-Path $root $rel
    New-Item -ItemType Directory -Force (Split-Path $path) | Out-Null
    # Nội dung trả về dạng chuỗi JSON: ghi nguyên văn, không qua ConvertFrom-Json (tránh PowerShell 7 đổi chuỗi ngày)
    [System.IO.File]::WriteAllText($path, [string]$row.content, (New-Object System.Text.UTF8Encoding $false))
    $state[$name] = Get-Hash $path
    $n++
  }
  [System.IO.File]::WriteAllText($stateFile, ($state | ConvertTo-Json), (New-Object System.Text.UTF8Encoding $false))
  Write-Host "Đã tải $n file số liệu khoá từ Supabase."
  exit 0
}

# push: chỉ đẩy file đã thay đổi so với lần đồng bộ trước
$state = @{}
if (Test-Path $stateFile) { $s = [System.IO.File]::ReadAllText($stateFile) | ConvertFrom-Json; foreach ($p in $s.PSObject.Properties) { $state[$p.Name] = [string]$p.Value } }
$sent = 0; $fail = 0
$prot = Get-Protected
foreach ($name in $prot.Keys) {
  $path = Join-Path $root $prot[$name]
  if (-not (Test-Path $path)) { continue }
  $h = Get-Hash $path
  if ($state[$name] -eq $h) { continue }
  try {
    $content = [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)
    # Ghép JSON thủ công để giữ nguyên nội dung file (không qua ConvertFrom-Json)
    $tokJson = $token | ConvertTo-Json; $nameJson = $name | ConvertTo-Json
    $body = '{"p_token":' + $tokJson + ',"p_name":' + $nameJson + ',"p_content":' + $content + '}'
    Invoke-WebRequest "$url/rest/v1/rpc/upload_data" -Method Post -Headers $headers -Body ([Text.Encoding]::UTF8.GetBytes($body)) -UseBasicParsing -TimeoutSec 90 | Out-Null
    $state[$name] = $h; $sent++
  } catch { $fail++; Write-Warning "Không đẩy được $name : $($_.Exception.Message)" }
}
[System.IO.File]::WriteAllText($stateFile, ($state | ConvertTo-Json), (New-Object System.Text.UTF8Encoding $false))
Write-Host "Đã đẩy $sent file số liệu khoá lên Supabase (lỗi $fail)."
if ($fail -and -not $sent) { exit 1 }
