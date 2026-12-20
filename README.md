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
3. Elige: **Base** o casillas sueltas. Si tienes `claves.json` en el USB, las contraseñas aparecen puestas.
4. Pulsa **RUN TWEAKS**.
5. Espera el resumen. Si lo ejecutaste desde Lab Sistemas, las extensiones también quedan listas; si fue desde Administrador, se instalan la próxima vez que entres en Lab Sistemas.

## Limpieza

El botón **Limpieza** borra los archivos de la cuenta que tenga la sesión abierta, las carpetas públicas y los sitios de `htdocs`. Antes muestra la cuenta, cuántos elementos son y pide confirmar. **No se puede deshacer.** No toca programas, accesos directos, `LabInstaladores`, OneDrive ni lo suelto en `C:\`.

Los registros quedan en `C:\Program Files\LabSistemas\registros`.
