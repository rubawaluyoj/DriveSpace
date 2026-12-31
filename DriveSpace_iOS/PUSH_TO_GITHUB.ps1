$ErrorActionPreference = 'Stop'

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    Write-Host 'Git belum terpasang. Instal Git for Windows terlebih dahulu: https://git-scm.com/download/win' -ForegroundColor Yellow
    exit 1
}

$repoUrl = Read-Host 'Masukkan URL repository GitHub (contoh: https://github.com/USERNAME/DriveSpace-iOS.git)'
if ([string]::IsNullOrWhiteSpace($repoUrl) -or $repoUrl -notmatch '^https://github\.com/.+/.+\.git$') {
    Write-Host 'URL repository tidak valid. Gunakan URL HTTPS repository GitHub yang diakhiri .git.' -ForegroundColor Red
    exit 1
}

if (-not (Test-Path '.git')) {
    git init
}

git add -A
$hasCommit = $true
git rev-parse --verify HEAD *> $null
if ($LASTEXITCODE -ne 0) { $hasCommit = $false }
if (-not $hasCommit) {
    git commit -m 'Initial DriveSpace iOS source'
} else {
    git commit -m 'Update DriveSpace iOS source'
    if ($LASTEXITCODE -ne 0) {
        Write-Host 'Tidak ada perubahan baru untuk commit; melanjutkan push.' -ForegroundColor DarkYellow
    }
}

git branch -M main
$existingRemote = git remote get-url origin 2>$null
if ($LASTEXITCODE -eq 0 -and $existingRemote) {
    git remote set-url origin $repoUrl
} else {
    git remote add origin $repoUrl
}

git push -u origin main
Write-Host ''
Write-Host 'Source berhasil dikirim. Buka repository GitHub > Actions untuk melihat build IPA.' -ForegroundColor Green
