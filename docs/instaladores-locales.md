# Instaladores que hay que descargar una vez

`winget` no los ofrece. Descárgalos, sin cambiarles el nombre, y colócalos en una de estas carpetas:

- `LabInstaladores` en el Escritorio de la PC. Ahí solo se aceptan archivos auténticos: Oracle y PSeInt por su huella; Packet Tracer y VMware por la firma del fabricante
- `LabInstaladores` en la raíz del USB, por ejemplo `E:\LabInstaladores`
- la carpeta de red indicada en `config\ajustes.json`

| Programa | De dónde | Archivo que busca el script |
|---|---|---|
| VMware Workstation Pro | support.broadcom.com, con cuenta | `VMware-workstation-*.exe` |
| Cisco Packet Tracer | netacad.com, con cuenta | `*Packet*Tracer*.exe` |
| Oracle XE 21c | [descarga oficial, 2 GB](https://download.oracle.com/otn-pub/otn_software/db-express/OracleXE213_Win64.zip) | Opcional: `OracleXE213_Win64.zip`, sin extraer. Si no está, el script lo descarga; en el USB, el Escritorio o Descargas evita bajar 2 GB por PC |
| Oracle Free 26ai (alternativa a XE) | oracle.com/database/free, versión Windows | el `.zip`, sin extraer |
| PSeInt | pseint.sourceforge.net | Opcional: `pseint*.exe`. Si no está, el script lo descarga |
| FileZilla (opcional) | filezilla-project.org | `FileZilla_*setup.exe` |
| Quartus Prime Lite (opcional) | intel.com | `QuartusLiteSetup*.exe` |

Los programas marcados como **manual** en la ventana no tienen instalación silenciosa confirmada o requieren licencia: se instalan a mano.

En la carpeta del USB (nunca en el Escritorio, donde la verían los alumnos) se puede dejar `claves.json` para no escribir las contraseñas en cada PC:

```json
{ "sa": "...", "SYSTEM": "...", "postgres": "..." }
```

Ese archivo nunca se sube a GitHub (está en `.gitignore`).
