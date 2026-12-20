# Ejecuta las pruebas: .\probar.ps1  o  .\probar.ps1 Catalogo
param([string[]]$Nombre)
Import-Module "$PSScriptRoot\.tools\Pester\Pester.psd1" -Force
$c = New-PesterConfiguration
$c.Run.Path = if ($Nombre) { $Nombre | ForEach-Object { "$PSScriptRoot\tests\$_.Tests.ps1" } } else { "$PSScriptRoot\tests" }
$c.Run.PassThru = $true
$c.Output.Verbosity = 'Normal'
$c.Output.RenderMode = 'PlainText'
$r = Invoke-Pester -Configuration $c
exit ([int]($r.Result -ne 'Passed'))
