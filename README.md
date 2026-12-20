# Laboratorio de Sistemas

Instala y configura las PC del laboratorio desde una ventana: marca, pulsa **RUN TWEAKS** y espera el resumen.

![Ventana](ventana.png)

## Usarlo

Entra en **Lab Sistemas** y ejecuta esto en PowerShell. Windows pedirá la contraseña de Administrador:

```powershell
irm "https://raw.githubusercontent.com/andreevarela37/lab-sistemas/main/instalar-lab.ps1" | iex
```

También funciona desde una copia en USB, sin GitHub:

```powershell
powershell -ExecutionPolicy Bypass -File .\instalar-lab.ps1
```

1. Conecta el USB con la carpeta `LabInstaladores` ([qué poner en ella](docs/instaladores-locales.md)).
2. Espera a que termine la revisión del equipo.
3. Elige: **Base**, una materia o casillas sueltas. Si tienes `claves.json` en el USB, las contraseñas aparecen puestas.
4. Pulsa **RUN TWEAKS**.
5. Espera el resumen. Si lo ejecutaste desde Lab Sistemas, las extensiones también quedan listas; si fue desde Administrador, se instalan la próxima vez que entres en Lab Sistemas.

## Archivos de alumnos

El botón **Archivos de alumnos** muestra lo que se limpiaría al final del periodo en la cuenta Lab Sistemas, en las carpetas públicas y en `htdocs`. Por ahora **solo es una lista: no borra ni mueve nada**.

Los registros quedan en `C:\Program Files\LabSistemas\registros`.
