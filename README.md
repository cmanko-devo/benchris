# benchris: Windows vs Ubuntu en la misma PC

Mide con varias repeticiones y estadística (media, mediana, desvío, CV, Welch t):

| Área | Test | Unidad | Cómo |
|---|---|---|---|
| Disco | `seq_write` / `seq_read` | MB/s | Archivo de 1 GiB en bloques de 1 MiB **sin caché** (Win: `FILE_FLAG_NO_BUFFERING`; Linux: `O_DIRECT`) + flush final |
| Disco | `rand_read_4k` | IOPS (+ latencia media) | Lecturas aleatorias 4K sin caché durante 10 s |
| Disco | `small_create_fsync` / `small_read_cached` / `small_delete` | archivos/s | 500 archivos de 32 KB, flush por archivo (patrón de librerías de samples / proyectos) |
| Disco | `save_sim_5MB` / `save_sim_100MB` | s | Guardado tipo DAW: temp → fsync → rename atómico |
| Apps | `launch_window` | s | Desde el lanzamiento hasta que aparece la ventana |
| Apps | `launch_ready` | s | Hasta que la CPU de la app queda por debajo del umbral (p.ej. 15 % de un núcleo) durante `settle_s` segundos: proxy de "ya cargó" |
| Apps | `launch_first` | s | El primer arranque (warmup, iteración 0), que se reporta aparte y no entra en las estadísticas |
| Apps | `close` | s | Cierre ordenado (si no responde, kill y se marca) |
| Apps | `save_ctrl_s` (opcional) | s | Envía Ctrl+S y mide hasta que el archivo del proyecto deja de cambiar |

Ambos scripts muestran una **barra de progreso con % y ETA** (hora estimada de fin) que se recalibra en vivo con la duración real de cada tipo de paso.

## Uso

### 1. Configurar los discos (importante)
En `windows/config.json` y `linux/config.json`, el mismo `label` tiene que apuntar al **mismo disco físico** en ambos SO (p.ej. `disco_datos` = `D:\benchris_tmp` en Windows y `/mnt/datos/benchris_tmp` en Ubuntu). El script crea la carpeta y al terminar borra los archivos temporales.

### 2. Windows (PowerShell 5.1+, sin instalar nada)
```powershell
powershell -ExecutionPolicy Bypass -File windows\bench_windows.ps1 -Quick -Yes   # prueba rápida (~2-3 min)
powershell -ExecutionPolicy Bypass -File windows\bench_windows.ps1               # corrida completa
# opciones: -Only disk|apps  -Iterations 10  -Config ruta.json
```

### 3. Ubuntu (Python 3 de serie)
```bash
sudo apt install wmctrl xdotool   # detección de ventanas y Ctrl+S (en sesión Xorg o apps XWayland)
./linux/bench_linux.sh --quick --yes
./linux/bench_linux.sh
# opciones: --only disk|apps  --iterations 10  --config ruta.json
```

### 4. Comparar
Cada corrida crea `results/<os>_<host>_<fecha>/results.json` + `samples.csv`. Commiteá y pusheá la carpeta para tenerla en la otra instalación, y después:
```bash
python3 tools/compare.py results/ --md results/comparacion.md   # la última corrida de cada SO
python3 tools/compare.py results/windows_X/results.json results/linux_Y/results.json
```

## Para que las cifras sean comparables
- Misma alimentación (enchufado), mismo plan de energía (Windows "Alto rendimiento" ↔ Ubuntu `performance`). El script lo registra en la metadata.
- Cerrar apps pesadas y esperar unos minutos después del arranque (indexado, updates). En Windows, Defender en tiempo real afecta los archivos chicos: también queda registrado.
- Usar el mismo proyecto de prueba en Ableton y Bitwig (pasalo por `args`; con `window_title_regex` se espera a que el título muestre el proyecto). Para medir el guardado activá `save.enabled` y apuntá `save.file` al archivo del proyecto.
- Chrome usa un perfil dedicado temporal, así no toca tu perfil, y el script no mata apps que ya estaban abiertas: te pide cerrarlas.
- `daw` empareja Ableton (Win) con Bitwig (Linux): son programas distintos. Es útil como experiencia, pero no aísla el SO. Chrome y los tests de disco sí son comparables 1:1.
- Si lees el NTFS de Windows desde Ubuntu, en la metadata queda el `fs` (`ntfs3` o `fuseblk`/ntfs-3g), y eso pesa mucho en el resultado.

## Limitaciones conocidas
- `launch_ready` es una heurística de CPU. Si una app tiene CPU de fondo constante (motor de audio), subí `cpu_idle_pct`.
- En Wayland puro no se detectan ventanas nativas. Por eso Chrome se lanza con `--ozone-platform=x11` y Bitwig (Java) usa XWayland.
- No se vacía la caché del SO para el arranque de apps (Windows no lo permite sin herramientas externas). Para mantener la simetría, los arranques medidos son "en caliente" y el primero se reporta aparte.
