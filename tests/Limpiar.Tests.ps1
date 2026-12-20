BeforeAll {
    Import-Module "$PSScriptRoot\..\src\Limpiar.psm1" -Force
    function Archivo($ruta, $bytes = 1) { New-Item -ItemType Directory -Force (Split-Path $ruta) | Out-Null; [IO.File]::WriteAllBytes($ruta, (New-Object byte[] $bytes)) }
}
Describe 'Get-PlanLimpieza' {
    BeforeAll {
        $c = "$TestDrive\c"; $p = "$c\Users\Lab Sistemas"
        Archivo "$p\Desktop\tarea1\src\Main.java" 2MB
        Archivo "$p\Desktop\notas.txt"; Archivo "$p\Desktop\Eclipse.lnk"; Archivo "$p\Desktop\desktop.ini"
        Archivo "$p\Desktop\LabInstaladores\OracleXE213_Win64.zip"
        Archivo "$p\Documents\NetBeansProjects\Proyecto\A.java"; Archivo "$p\Downloads\x.pdf"
        Archivo "$p\eclipse-workspace\P\B.java"; Archivo "$p\AppData\Roaming\Code\settings.json"
        Archivo "$c\Users\Public\Documents\compartido.txt"; Archivo "$c\Users\Instructor\Documents\examen.docx"
        Archivo "$c\xampp\htdocs\index.php"; Archivo "$c\xampp\htdocs\dashboard\a.html"; Archivo "$c\xampp\htdocs\tienda\index.php"
        Archivo "$c\Windows\a.dll"; Archivo "$c\Lab\tomcat\a.jar"; Archivo "$c\Proyecto Juan\a.cpp"
        $plan = @(Get-PlanLimpieza $p $c); $rutas = $plan.Ruta
    }
    It 'lista lo del alumno: <_>' -ForEach 'Desktop\tarea1', 'Desktop\notas.txt', 'Documents\NetBeansProjects', 'Downloads\x.pdf', 'eclipse-workspace\P' { $rutas | Should -Contain "$p\$_" }
    It 'lista Publico y los sitios de htdocs' {
        $rutas | Should -Contain "$c\Users\Public\Documents\compartido.txt"; $rutas | Should -Contain "$c\xampp\htdocs\tienda"
    }
    It 'nunca lista <_>' -ForEach 'Eclipse.lnk', 'desktop.ini', 'LabInstaladores', 'AppData', 'Instructor', 'dashboard', 'htdocs\index.php', 'Windows', 'c\Lab' {
        $n = $_ -replace '^c\\', ''; @($rutas | ForEach-Object { $_.Substring($c.Length) + '\' } | Where-Object { $_.Contains("\$n\") }).Count | Should -Be 0
    }
    It 'lo suelto en el disco sale para que lo decida una persona' {
        ($plan | Where-Object Ruta -eq "$c\Proyecto Juan").Accion | Should -Be 'Revisar'
        ($plan | Where-Object Ruta -eq "$p\Desktop\notas.txt").Accion | Should -Be 'Limpiar'
    }
    It 'calcula el tamano de una carpeta completa' { ($plan | Where-Object Ruta -eq "$p\Desktop\tarea1").MB | Should -Be 2 }
    It 'no entra en enlaces a otras carpetas' {
        New-Item -ItemType Junction "$p\Documents\Enlace" -Target "$c\Users\Instructor" | Out-Null
        @((Get-PlanLimpieza $p $c).Ruta | Where-Object { $_ -like '*Enlace*' }).Count | Should -Be 0
        [IO.Directory]::Delete("$p\Documents\Enlace")
    }
    It 'un perfil que no existe es un error, no una lista vacia' { { Get-PlanLimpieza "$c\Users\nadie" $c } | Should -Throw '*no existe*' }
}
Describe 'Limpieza' {
    BeforeEach {
        $c = "$TestDrive\d$(Get-Random)"; $p = "$c\Users\Alumno"; $ajeno = "$c\Users\Instructor\Documents\examen.docx"
        Archivo $ajeno; Archivo "$p\Desktop\tarea\src\A.java" 1MB; Archivo "$p\Documents\b.txt"; Archivo "$p\Desktop\Eclipse.lnk"
        Archivo "$p\Desktop\LabInstaladores\o.zip"; Archivo "$p\OneDrive\nube.txt"; Archivo "$c\Proyecto Juan\a.cpp"; Archivo "$c\xampp\htdocs\tienda\i.php"
    }
    It 'sin confirmar no borra nada' {
        Start-Limpieza $p $c { param($t) $false } { param($t) }
        foreach ($r in "$p\Desktop\tarea\src\A.java", "$p\Documents\b.txt") { Test-Path $r | Should -BeTrue }
    }
    It 'al confirmar borra lo del alumno y respeta lo demas' {
        $script:pregunta = ''; $script:aviso = ''
        Start-Limpieza $p $c { param($t) $script:pregunta = $t; $true } { param($t) $script:aviso = $t }
        foreach ($r in "$p\Desktop\tarea", "$p\Documents\b.txt", "$c\xampp\htdocs\tienda") { Test-Path $r | Should -BeFalse }
        foreach ($r in $ajeno, "$p\Desktop\Eclipse.lnk", "$p\Desktop\LabInstaladores\o.zip", "$p\OneDrive\nube.txt", "$c\Proyecto Juan\a.cpp", "$p\Desktop", "$p\Documents") { Test-Path $r | Should -BeTrue }
        $script:pregunta | Should -Match ([regex]::Escape($p)); $script:pregunta | Should -Match '3 elementos'; $script:pregunta | Should -Match 'no se puede deshacer'
        $script:aviso | Should -Match '3 elementos'
    }
    It 'un enlace dentro de una carpeta se quita sin borrar su destino' {
        New-Item -ItemType Junction "$p\Desktop\tarea\trampa" -Target "$c\Users\Instructor\Documents" | Out-Null
        Start-Limpieza $p $c { $true } { }
        Test-Path "$p\Desktop\tarea" | Should -BeFalse; Test-Path $ajeno | Should -BeTrue
    }
    It 'borra archivos de solo lectura, como los de Git, y rutas muy largas' {
        (Get-Item "$p\Desktop\tarea\src\A.java").IsReadOnly = $true
        $l = '\\?\' + "$p\Desktop\tarea\" + ((1..8 | ForEach-Object { 'n' * 40 }) -join '\'); [void][IO.Directory]::CreateDirectory($l); [IO.File]::WriteAllText("$l\x.js", 'x')
        Start-Limpieza $p $c { $true } { }
        Test-Path "$p\Desktop\tarea" | Should -BeFalse
    }
    It 'un archivo abierto se informa y lo demas se borra' {
        $h = [IO.File]::Open("$p\Desktop\tarea\src\A.java", 'Open', 'Read', 'None')
        try { $script:aviso = ''; Start-Limpieza $p $c { $true } { param($t) $script:aviso = $t } } finally { $h.Close() }
        Test-Path "$p\Documents\b.txt" | Should -BeFalse; Test-Path "$p\Desktop\tarea\src\A.java" | Should -BeTrue
        $script:aviso | Should -Match '1 .*no se'
    }
    It 'la cuenta es la de la sesion abierta, sin depender de su nombre' { Get-PerfilSesion | Should -Be $env:USERPROFILE }
}
