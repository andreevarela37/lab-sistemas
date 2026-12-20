# Una prueba por hallazgo de la revision final.
BeforeAll {
    foreach ($m in 'Catalogo', 'Instalar', 'Entorno', 'UsuarioLab', 'BasesDatos', 'Pruebas', 'Ejecucion', 'Ventana') { Import-Module "$PSScriptRoot\..\src\$m.psm1" -Force }
    $cat = Get-Catalogo "$PSScriptRoot\..\config\programas.json"
    $ajustes = [pscustomobject]@{ usuarioAlumno = 'Lab Sistemas'; carpetasInstaladores = @('\\s\lab'); carpetaEnUnidades = 'LabInstaladores'; espacioMinimoGB = 20; minutosPorPrograma = 30 }
    $clave = ConvertTo-SecureString 'secreta' -AsPlainText -Force
    function Uno($n) { (Get-Seleccion $cat $n)[0] }
}
Describe 'Seguridad' {
    It '1: nunca busca instaladores en el disco del sistema' {
        $c = Get-CarpetasInstaladores $ajustes
        $c | Should -Contain '\\s\lab'; $c | Should -Not -Contain "$env:SystemDrive\LabInstaladores"
    }
    It '1: solo acepta unidades externas' {
        Mock Test-UnidadExterna -ModuleName Catalogo { $false }; Get-CarpetasInstaladores $ajustes | Should -Be '\\s\lab'
    }
    It '2: los alumnos no pueden modificar programas protegidos, pero si sus carpetas' {
        $d = "$TestDrive\xa"; New-Item -ItemType Directory "$d\php", "$d\htdocs" | Out-Null; Set-Content "$d\php\php.exe" x
        & icacls.exe $d /grant '*S-1-5-11:(OI)(CI)M' | Out-Null
        Protect-Carpeta ([pscustomobject]@{ carpeta = $d; escribibles = @('htdocs', 'nueva') })
        $de = { param($r, $sid) (Get-Acl $r).GetAccessRules($true, $true, [Security.Principal.SecurityIdentifier]) | Where-Object { $_.IdentityReference.Value -eq $sid } }
        & $de "$d\php\php.exe" 'S-1-5-11' | Should -BeNullOrEmpty
        "$((& $de "$d\php\php.exe" 'S-1-5-32-545').FileSystemRights)" | Should -Not -Match 'Modify|Write|FullControl'
        "$((& $de "$d\htdocs" 'S-1-5-32-545').FileSystemRights)" | Should -Match 'Modify'
        "$d\nueva" | Should -Exist
    }
    It '2: XAMPP esta protegido y Flutter no entra al PATH del equipo' {
        (Uno 'XAMPP').protegido.escribibles | Should -Contain 'htdocs'
        Get-Campo (Uno 'SDK de Flutter') 'path' | Should -BeNullOrEmpty; (Uno 'SDK de Flutter').pathUsuario | Should -Not -BeNullOrEmpty
    }
    It '6: un claves.json mal escrito no revela su contenido' {
        Set-Content "$TestDrive\claves.json" '{"sa":"Secreta1" "SYSTEM":"otra"}'
        $e = { Read-Claves "$TestDrive" } | Should -Throw -PassThru
        "$e" | Should -Not -Match 'Secreta1'; "$e" | Should -Match 'claves.json'
    }
    It '10: rechaza un destino demasiado corto, porque se sincroniza borrando' {
        $c = [pscustomobject]@{ materias = [pscustomobject]@{}; categorias = @([pscustomobject]@{ nombre = 'X'; programas = @([pscustomobject]@{ nombre = 'A'; origen = 'zip'; url = 'https://x'; sha256 = 'a' * 64; destino = 'C:\A' }) }) }
        Test-Catalogo $c | Should -Match 'destino'
    }
}
Describe 'Oracle' {
    BeforeAll {
        New-Item -ItemType Directory "$TestDrive\o" | Out-Null; Set-Content "$TestDrive\o\setup.exe" x; Set-Content "$TestDrive\o\FREEInstall.rsp" 'PASSWORD=p'
        Compress-Archive "$TestDrive\o\*" "$TestDrive\oracle-free.zip"; $p = [pscustomobject]@{ nombre = 'Oracle Database'; archivo = @('oracle-free.zip') }
    }
    It '3: un fallo inmediato se informa al instante con su codigo' {
        Mock Test-OracleListo -ModuleName BasesDatos { $false }; Mock Invoke-Proceso -ModuleName BasesDatos { [pscustomobject]@{ Codigo = 1; Vencido = $false } }
        Mock Start-Sleep -ModuleName BasesDatos { throw 'no debia esperar' }
        $r = Install-Oracle $p $clave "$TestDrive" 5; $r.Codigo | Should -Be 1; $r.Detalle | Should -Match 'codigo 1'
    }
    It '9: si ya estaba, avisa que la clave no se cambio' { Mock Test-OracleListo -ModuleName BasesDatos { $true }; (Install-Oracle $p $clave "$TestDrive" 1).Detalle | Should -Match 'clave' }
}
Describe 'Resumen' {
    It '4: un error tardio no borra lo ya informado' {
        Mock Install-Programa -ModuleName Ejecucion { New-Resultado 'SQL' 'Instalado' '' 3010 $true }
        Mock Set-EntornoPrograma -ModuleName Ejecucion { }; Mock Update-EntornoSesion -ModuleName Ejecucion { }; Mock Send-CambioEntorno -ModuleName Ejecucion { }; Mock Set-Suspension -ModuleName Ejecucion { }
        Mock Set-ClaveMotor -ModuleName Ejecucion { New-Resultado 'Clave de sa' 'Fallido' }; Mock Grant-AccesoSql -ModuleName Ejecucion { throw 'login' }
        Mock Register-TareaUsuario -ModuleName Ejecucion { }; Mock Test-Lenguajes -ModuleName Ejecucion { }
        $s = [pscustomobject]@{ nombre = 'SQL'; origen = 'winget'; id = 'x'; pideClave = 'sa'; especial = 'sqlserver' }
        $r = Invoke-Laboratorio -Catalogo $cat -Seleccion @($s) -Ajustes $ajustes -Claves @{ sa = $clave } -Registros "$TestDrive\r"
        ($r | Where-Object Nombre -eq 'SQL').Reiniciar | Should -BeTrue; $r.Nombre | Should -Contain 'Clave de sa'; $r.Nombre | Should -Contain 'Acceso de Lab Sistemas a SQL Server'
    }
    It '7: sin Npcap lo advierte' {
        Mock Install-Programa -ModuleName Ejecucion { New-Resultado 'Wireshark' 'Instalado' }; Mock Set-EntornoPrograma -ModuleName Ejecucion { }; Mock Get-Service -ModuleName Ejecucion { }
        (Install-Uno (Uno 'Wireshark') $ajustes @{} @()).Detalle | Should -Match 'Npcap'
        (Uno 'Npcap').manual | Should -BeTrue
    }
    It '8: lo omitido no cuenta como bien' {
        $t = Get-TextoFinal @((New-Resultado 'A' 'Instalado'), (New-Resultado 'B' 'Omitido'), (New-Resultado 'C' 'Fallido'))
        $t | Should -Match '1 bien'; $t | Should -Match '1 con problemas'; $t | Should -Match '1 pendiente'
    }
    It '5: un error en la revision inicial se muestra' {
        $v = New-Ventana $cat @{}; $ps = [powershell]::Create()
        $e = @{ V = $v; Datos = (New-DatosVentana 'x' $cat $ajustes); Fase = 'revision'; Tarea = @{ PS = $ps } }; $e.Datos.Error = 'roto'; $e.Datos.Listo = $true
        Step-Laboratorio $e; $v.uiEstado.Text | Should -Match 'roto'; $v.uiEjecutar.IsEnabled | Should -BeFalse
    }
}
Describe 'Instalacion' {
    It '10: una version nueva no deja restos de la anterior' {
        foreach ($n in 1, 2) { New-Item -ItemType Directory "$TestDrive\v$n\r" | Out-Null; Set-Content "$TestDrive\v$n\r\core-$n.jar" $n; Set-Content "$TestDrive\v$n\r\otro.txt" x; Compress-Archive "$TestDrive\v$n\r" "$TestDrive\z$n.zip" }
        foreach ($n in 1, 2) { $r = Install-Programa ([pscustomobject]@{ nombre = 'Z'; origen = 'zip'; url = "https://e.invalid/z$n.zip"; sha256 = (Get-FileHash "$TestDrive\z$n.zip").Hash; destino = "$TestDrive\dest\z" }) "$TestDrive" }
        $r.Estado | Should -Be 'Instalado'; "$TestDrive\dest\z\core-2.jar" | Should -Exist; "$TestDrive\dest\z\core-1.jar" | Should -Not -Exist
    }
    It '12: las herramientas de Java piden el JDK' { foreach ($n in 'Maven', 'Gradle', 'Apache Tomcat', 'Apache JMeter', 'SonarQube Community') { (Uno $n).requiere | Should -Be 'JDK 21 (Temurin)' } }
    It '13: si habia otra instalacion en curso espera y reintenta una vez' {
        $script:n = 0; Mock Get-RutaWinget -ModuleName Instalar { 'w' }; Mock Wait-InstaladorLibre -ModuleName Instalar { }
        Mock Invoke-Proceso -ModuleName Instalar { $script:n++; [pscustomobject]@{ Codigo = $(if ($script:n -eq 1) { -1978334974 } else { 0 }); Vencido = $false } }
        (Install-Programa ([pscustomobject]@{ nombre = 'A'; origen = 'winget'; id = 'a' })).Estado | Should -Be 'Instalado'
        Should -Invoke Wait-InstaladorLibre -ModuleName Instalar -Times 1
    }
    It '11: el avance del alumno se guarda tras cada elemento' {
        Mock Get-RutaCode -ModuleName UsuarioLab { 'c' }; $script:k = 0
        Mock Invoke-Proceso -ModuleName UsuarioLab { $script:k++; if ($script:k -eq 3) { throw 'sesion cerrada' }; [pscustomobject]@{ Codigo = [int]($script:k -eq 1); Vencido = $false } }
        try { Invoke-PendientesUsuario ([pscustomobject]@{ extensiones = @('a.a', 'b.b'); programas = @(); npm = @() }) "$TestDrive\e.json" } catch { }
        (Get-Content "$TestDrive\e.json" -Raw | ConvertFrom-Json).hechos | Should -Contain 'ext:a.a'
    }
}
