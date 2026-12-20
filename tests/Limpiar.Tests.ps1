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
    It 'el modulo no contiene ninguna orden que borre o mueva' {
        foreach ($f in 'src\Limpiar.psm1', 'src\VerLimpieza.ps1') {
            $a = [Management.Automation.Language.Parser]::ParseFile((Resolve-Path "$PSScriptRoot\..\$f"), [ref]$null, [ref]$null)
            $ordenes = $a.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() }
            $ordenes | Should -Not -BeNullOrEmpty
            $ordenes | Where-Object { $_ -match '^(Remove|Move|Clear|Set|Rename|Copy|New-Item|Start|Invoke)|^(del|rm|rd|ri|mv|erase|robocopy|cmd)' } | Should -BeNullOrEmpty
            $a.Extent.Text | Should -Not -Match '\.Delete|::Move'
        }
    }
}
