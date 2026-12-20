BeforeAll { Import-Module "$PSScriptRoot\..\src\Entorno.psm1" -Force }
Describe 'Add-EntradaPath' {
    It 'no confunde prefijos' { Add-EntradaPath 'C:\Java21' 'C:\Java' | Should -Be 'C:\Java21;C:\Java' }
    It 'no duplica aunque cambien mayusculas o la barra final' { Add-EntradaPath 'c:\java\;C:\X' 'C:\Java' | Should -Be 'c:\java\;C:\X' }
    It 'conserva variables sin expandir' { Add-EntradaPath '%SystemRoot%' 'C:\A' | Should -Be '%SystemRoot%;C:\A' }
    It 'reconoce una entrada escrita con variable' { Add-EntradaPath '%SystemRoot%\System32' "$env:SystemRoot\System32" | Should -Be '%SystemRoot%\System32' }
    It 'no deja punto y coma doble' { Add-EntradaPath 'C:\X;' 'C:\A' | Should -Be 'C:\X;C:\A' }
}
Describe 'Set-EntornoPrograma' {
    BeforeEach {
        $clave = 'HKCU:\Software\LabPrueba'; Remove-Item $clave -Recurse -ErrorAction SilentlyContinue
        New-Item $clave | Out-Null; New-ItemProperty $clave Path -PropertyType ExpandString -Value '%SystemRoot%' | Out-Null
        New-Item -ItemType Directory -Force "$TestDrive\jdk-21.0.1", "$TestDrive\jdk-21.0.9", "$TestDrive\bin" | Out-Null
    }
    AfterEach { Remove-Item 'HKCU:\Software\LabPrueba' -Recurse -ErrorAction SilentlyContinue }
    It 'agrega la ruta y conserva el tipo expandible' {
        Set-EntornoPrograma ([pscustomobject]@{ nombre = 'A'; path = @("$TestDrive\bin") }) -Clave $clave -Respaldo "$TestDrive"
        $k = Get-Item $clave
        $k.GetValue('Path', '', 'DoNotExpandEnvironmentNames') | Should -Be "%SystemRoot%;$TestDrive\bin"
        $k.GetValueKind('Path') | Should -Be 'ExpandString'
    }
    It 'guarda una copia del PATH anterior' {
        Set-EntornoPrograma ([pscustomobject]@{ nombre = 'A'; path = @("$TestDrive\bin") }) -Clave $clave -Respaldo "$TestDrive"
        Get-Content (Get-ChildItem "$TestDrive\path-*.txt" | Select-Object -First 1).FullName | Should -Be '%SystemRoot%'
    }
    It 'avisa y no agrega una carpeta que no existe' {
        $a = Set-EntornoPrograma ([pscustomobject]@{ nombre = 'A'; path = @("$TestDrive\nada") }) -Clave $clave -Respaldo "$TestDrive"
        $a | Should -Match 'no existe'; (Get-Item $clave).GetValue('Path', '', 'DoNotExpandEnvironmentNames') | Should -Be '%SystemRoot%'
    }
    It 'una variable con comodin apunta a la version mas nueva' {
        Set-EntornoPrograma ([pscustomobject]@{ nombre = 'A'; variables = [pscustomobject]@{ JAVA_HOME = "$TestDrive\jdk-21*" } }) -Clave $clave -Respaldo "$TestDrive"
        (Get-Item $clave).GetValue('JAVA_HOME') | Should -Be "$TestDrive\jdk-21.0.9"
    }
}
Describe 'New-Acceso' {
    It 'crea el acceso resolviendo el comodin' {
        New-Item -ItemType Directory -Force "$TestDrive\jdk-21.0.9", "$TestDrive\menu" | Out-Null; Set-Content "$TestDrive\jdk-21.0.9\javaw.exe" x
        New-Acceso ([pscustomobject]@{ nombre = 'JFLAP'; ruta = "$TestDrive\jdk-21*\javaw.exe"; argumentos = '-jar "C:\a b\x.jar"' }) "$TestDrive\menu"
        $l = (New-Object -ComObject WScript.Shell).CreateShortcut("$TestDrive\menu\JFLAP.lnk")
        $l.TargetPath | Should -Match 'jdk-21.0.9\\javaw.exe'; $l.Arguments | Should -Be '-jar "C:\a b\x.jar"'
    }
    It 'avisa si el programa no esta' { New-Acceso ([pscustomobject]@{ nombre = 'X'; ruta = "$TestDrive\no\x.exe" }) "$TestDrive" | Should -Match 'no existe' }
}
