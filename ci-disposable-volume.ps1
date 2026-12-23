# Only for newly provisioned GitHub-hosted Windows job. Never run on production.
$ErrorActionPreference = "Stop"
if ($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_OS -ne 'Windows' -or $env:GITHUB_ACTIONS -ne 'true') { throw "Not an isolated GitHub-hosted Windows job." }
if (-not (Get-Command New-VHD -ErrorAction SilentlyContinue) -or -not (Get-Command Mount-VHD -ErrorAction SilentlyContinue)) { throw "VHD API unavailable. Volume tests must remain NOT RUN." }
$base = Join-Path $env:RUNNER_TEMP ("bridge-volume-" + [Guid]::NewGuid().ToString("N"))
$null = New-Item -ItemType Directory -Path $base
$vhd = Join-Path $base 'disposable.vhdx'
if (Test-Path -LiteralPath $vhd) { throw "Refuse existing VHD" }
$used = @((Get-PSDrive -PSProvider FileSystem).Name) + @((Get-Volume | Where-Object DriveLetter).DriveLetter)
$letter = @('D','V','W','X','Y','Z') | Where-Object { $_ -notin $used } | Select-Object -First 1
if (-not $letter) { throw "No unused volume letter" }
$null = New-VHD -Path $vhd -SizeBytes 512MB -Dynamic
$mounted = Mount-VHD -Path $vhd -PassThru
$disk = $mounted | Get-Disk
if (@($disk).Count -ne 1 -or $disk.IsBoot -or $disk.IsSystem -or $disk.PartitionStyle -ne 'RAW' -or $disk.Size -gt 520MB) { throw "Refuse formatting unknown disk" }
$actual = Get-VHD -DiskNumber $disk.Number
if ([IO.Path]::GetFullPath($actual.Path) -ne [IO.Path]::GetFullPath($vhd)) { throw "Mounted disk does not match newly created VHD" }
$partition = Initialize-Disk -Number $disk.Number -PartitionStyle GPT -PassThru | New-Partition -UseMaximumSize -DriveLetter $letter
if ($partition.DiskNumber -ne $disk.Number -or "$($partition.DriveLetter)" -ne "$letter") { throw "Partition binding mismatch" }
$partition | Format-Volume -FileSystem NTFS -NewFileSystemLabel 'BridgeDisposable' -Confirm:$false | Out-Null
$root = "$($letter):\"
$marker = Join-Path $root '.bridge-disposable-test-volume'
[IO.File]::WriteAllText($marker,('DISPOSABLE BRIDGE TEST VOLUME' + [char]10),[Text.UTF8Encoding]::new($false))
$outside = Join-Path $base 'outside'
$null = New-Item -ItemType Directory -Path $outside
[IO.File]::WriteAllText((Join-Path $outside 'sentinel.txt'),'outside fixture',[Text.UTF8Encoding]::new($false))
if ([IO.Path]::GetPathRoot($outside).TrimEnd('\') -eq $root.TrimEnd('\')) { throw "Cross-volume fixture is not cross-volume" }
$junction = Join-Path $root 'bridge-test-cross-volume-junction'
$null = New-Item -ItemType Junction -Path $junction -Target $outside
$subdir = Join-Path $root 'bridge-test-subst-target'
$null = New-Item -ItemType Directory -Path $subdir
$used = @((Get-PSDrive -PSProvider FileSystem).Name) + @((Get-Volume | Where-Object DriveLetter).DriveLetter)
$aliasLetter = @('R','S','T','U','X','Y','Z') | Where-Object { $_ -notin $used } | Select-Object -First 1
if (-not $aliasLetter) { throw "No unused alias letter" }
& subst "$($aliasLetter):" $subdir
if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath "$($aliasLetter):\")) { throw "Unable to create disposable SUBST fixture" }
Add-Content -LiteralPath $env:GITHUB_ENV 'BRIDGE_TEST_DISPOSABLE_VM=1'
Add-Content -LiteralPath $env:GITHUB_ENV "BRIDGE_TEST_DISPOSABLE_VOLUME=$($letter):/"
Add-Content -LiteralPath $env:GITHUB_ENV "BRIDGE_TEST_CROSS_VOLUME_FILE=bridge-test-cross-volume-junction/sentinel.txt"
Add-Content -LiteralPath $env:GITHUB_ENV "BRIDGE_TEST_SUBST_ALIAS=$($aliasLetter):/"
Add-Content -LiteralPath $env:GITHUB_ENV "BRIDGE_TEST_SUBST_TARGET=$subdir"
# Hosted job VM is discarded after job; never dismount/delete any other drive.
Write-Output "Prepared new isolated NTFS VHD with letter $letter; alias letter $aliasLetter"
