$ErrorActionPreference='Stop'
if($env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_OS -ne 'Windows' -or $env:BRIDGE_TEST_DISPOSABLE_VM -ne '1'){throw 'Only on a new GitHub-hosted disposable test volume'}
$root=$env:BRIDGE_TEST_DISPOSABLE_VOLUME.Replace('/','\')
if($root -notmatch '^[A-Za-z]:\\$' -or !(Test-Path -LiteralPath (Join-Path $root '.bridge-disposable-test-volume'))){throw 'Missing disposable fixture marker'}
Add-Type -Path "$PSScriptRoot\DirectoryScopeProbe.cs"
Write-Output "Windows $([Environment]::OSVersion.VersionString) MXC export: $([DirectoryScopeProbe]::HasMxcExport()) (availability only, not effective sandbox)"
$script:pass=0;$script:fail=0
function Check($name,[scriptblock]$body){try{if(-not (& $body)){throw 'assertion returned false'};Write-Output "PASS $name";$script:pass++}catch{Write-Output "FAIL $name : $($_.Exception.Message)";$script:fail++}}
function Denied([scriptblock]$body){try{$null=& $body;return $false}catch{return $true}}
$a=Join-Path $root 'Scope-A';$b=Join-Path $root 'Scope-AB';$child=Join-Path $a 'New Child'
$null=New-Item -ItemType Directory -Path $a,$b,$child
$identity=([DirectoryScopeProbe]::Inspect($root,'',$null)).Split('|')[0]
Check 'root spelling equivalence' {([DirectoryScopeProbe]::Inspect($root.Replace('\','/'),'',$identity)).Split('|')[0] -eq $identity}
Check 'existing child' {([DirectoryScopeProbe]::Inspect($root,'Scope-A/New Child',$identity)).Split('|')[2] -eq $child}
Check 'new directory inherits resolution' {$null=New-Item -ItemType Directory -Path (Join-Path $b 'Later');[DirectoryScopeProbe]::Inspect($root,'Scope-AB/Later',$identity) -like '*Later'}
Check 'case alias canonical path check' {([DirectoryScopeProbe]::Inspect($root,'scope-a',$identity)).Split('|')[2] -ieq $a}
Check 'path traversal rejected' {Denied {[DirectoryScopeProbe]::Inspect($root,'Scope-A/../Scope-AB',$identity)}}
Check 'absolute outside path rejected' {Denied {[DirectoryScopeProbe]::Inspect($root,'C:\Windows',$identity)}}
Check 'UNC rejected' {Denied {[DirectoryScopeProbe]::Inspect('\\server\share','',$null)}}
Check 'drive-relative root rejected' {Denied {[DirectoryScopeProbe]::Inspect($root.TrimEnd('\'),'',$null)}}
Check 'cross-volume junction rejected' {Denied {[DirectoryScopeProbe]::Inspect($root,'bridge-test-cross-volume-junction',$identity)}}
Check 'SUBST alias rejected' {Denied {[DirectoryScopeProbe]::Inspect($env:BRIDGE_TEST_SUBST_ALIAS,'',$null)}}
Check 'wrong root identity rejected' {Denied {[DirectoryScopeProbe]::Inspect($root,'Scope-A','0:0')}}
Check 'missing path rejected' {Denied {[DirectoryScopeProbe]::Inspect($root,'nonexistent',$identity)}}
Check 'ADS rejected' {Denied {[DirectoryScopeProbe]::Inspect($root,'Scope-A:stream',$identity)}}
Check 'in-volume symbolic link rejected' {$link=Join-Path $root 'Scope-Link';$null=New-Item -ItemType SymbolicLink -Path $link -Target $a;Denied {[DirectoryScopeProbe]::Inspect($root,'Scope-Link',$identity)}}
Write-Output "Pass=$script:pass Fail=$script:fail. Read-only path identity probe only; native execution, OS D-only isolation, approvals, persistence are NOT validated."
if($script:fail -ne 0){exit 1}
