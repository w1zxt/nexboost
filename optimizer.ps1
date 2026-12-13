# NexBoost - Windows PowerShell 5.1
# Run as administrator for power settings and service changes.
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference='Stop'
$store=Join-Path $env:LOCALAPPDATA 'NexBoost'
New-Item -ItemType Directory -Force $store | Out-Null
$backup=Join-Path $store 'backup.json'
$allowed=@('DiagTrack','MapsBroker','Fax','RetailDemo')
function Power([string[]]$a) {
 $out=& powercfg.exe @a 2>&1
 if($LASTEXITCODE -ne 0){throw ($out -join ' ')}
 return ($out -join [Environment]::NewLine)
}
function ActiveScheme {
 $s=Power @('/getactivescheme')
 return [regex]::Match($s,'[0-9a-fA-F-]{36}').Value
}
$form=New-Object Windows.Forms.Form
$form.Text='NexBoost | Windows Gaming Optimizer'
$form.Size=New-Object Drawing.Size(800,650)
$form.BackColor=[Drawing.Color]::FromArgb(20,25,36)
$form.ForeColor=[Drawing.Color]::White
$form.Font=New-Object Drawing.Font('Segoe UI',11)
$panel=New-Object Windows.Forms.FlowLayoutPanel
$panel.Dock='Top'; $panel.Height=160; $panel.Padding=10
$form.Controls.Add($panel)
$log=New-Object Windows.Forms.TextBox
$log.Multiline=$true;$log.ReadOnly=$true;$log.ScrollBars='Vertical';$log.Dock='Fill'
$form.Controls.Add($log);$log.BringToFront()
function Log($s){$log.AppendText("$s"+[Environment]::NewLine)}
function Button($title,$action){
 $b=New-Object Windows.Forms.Button
 $b.Text=$title;$b.Width=230;$b.Height=38;$b.ForeColor=[Drawing.Color]::Black
 $b.Add_Click({try{& $action}catch{Log "Error: $_"}}.GetNewClosure())
 $panel.Controls.Add($b)
}
function Confirm($s){return [Windows.Forms.MessageBox]::Show($s,'NexBoost','YesNo','Warning') -eq 'Yes'}
function Admin {
 $p=New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
 if(!$p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run as administrator.'}
}
Button 'Analyze PC' {
 Log "Processes: $(@(Get-Process).Count)"
 Get-CimInstance Win32_Processor | ForEach-Object {Log "$($_.Name): cores $($_.NumberOfCores), logical $($_.NumberOfLogicalProcessors)"}
 Log (Power @('/getactivescheme'))
 Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 15 | ForEach-Object {Log "$($_.ProcessName): $([math]::Round($_.WorkingSet64/1MB)) MB"}
}
Button 'CPU boot limits (read only)' {
 Admin
 Log (& bcdedit.exe /enum '{current}' | Out-String)
 Log 'numproc/truncatememory are boot limits, not physically locked cores.'
}
Button 'Gaming / CPU unpark (AC)' {
 Admin
 if(Test-Path $backup){throw 'Restore existing session first.'}
 if(!(Confirm 'Create a separate power plan with minimum parked cores set to 100% on AC? May increase heat and power use.')){return}
 $old=ActiveScheme
 if(!$old){throw 'Cannot determine current plan.'}
 $new=[guid]::NewGuid().ToString()
 @{old=$old;new=$new;services=@()} | ConvertTo-Json | Set-Content $backup
 Power @('/duplicatescheme',$old,$new) | Out-Null
 Power @('/changename',$new,'NexBoost Gaming') | Out-Null
 Power @('/setacvalueindex',$new,'54533251-82be-4824-96c1-47b60b740d00','0cc5b647-c1df-4637-891a-dec35c318583','100') | Out-Null
 Power @('/setactive',$new) | Out-Null
 Log 'Gaming plan enabled. Hardware and firmware may override parking.'
}
Button 'Optional services' {
 Admin
 if(!(Test-Path $backup)){@{old='';new='';services=@()}|ConvertTo-Json|Set-Content $backup}
 $state=Get-Content $backup -Raw|ConvertFrom-Json
 foreach($name in $allowed){
 $svc=Get-Service $name -ErrorAction SilentlyContinue
 if($svc -and $svc.Status -eq 'Running' -and @($svc.DependentServices|Where-Object Status -eq Running).Count -eq 0){
 if(Confirm "Temporarily stop $name? Startup settings remain unchanged."){
 $state.services=@($state.services|Where-Object {$_})+@($name)
 $state|ConvertTo-Json|Set-Content $backup
 Stop-Service $name
 Log "Stopped $name"
 }}}
 Log "Processes now: $(@(Get-Process).Count)"
}
Button 'Restore changes' {
 Admin
 if(!(Test-Path $backup)){Log 'No saved changes.';return}
 $state=Get-Content $backup -Raw|ConvertFrom-Json
 foreach($name in @($state.services|Where-Object {$_})){if($name -in $allowed){Start-Service $name}}
 if($state.old){Power @('/setactive',$state.old)|Out-Null}
 if($state.new){$plans=Power @('/list');if($plans -match [regex]::Escape($state.new)){Power @('/delete',$state.new)|Out-Null}}
 Remove-Item $backup
 Log 'Restored.'
}
Button 'Startup settings' {Start-Process 'ms-settings:startupapps'}
Button 'Installed apps / debloat' {Start-Process 'ms-settings:appsfeatures'}
Button 'Storage cleanup' {Start-Process 'ms-settings:storagesense'}
Button 'Background tasks' {Start-Process taskschd.msc}
Log 'Preview build. No changes are made automatically. Restore before uninstalling.'
[void]$form.ShowDialog()
