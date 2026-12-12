# HANDOFF – benchris (Windows vs Ubuntu)

Estado: **TERMINADO** (12/12/2026). Windows y Ubuntu corridos; comparación en `results/comparacion.md`. Chris dio el benchmark por cerrado.

## Resumen Windows vs Ubuntu (medianas, n=5, mismo KIOXIA / partición NTFS D:)
| métrica | Windows | Ubuntu (ntfs3) | gana |
|---|---|---|---|
| lectura secuencial | 2457 MB/s | 1599 MB/s | Windows (p<0.001) |
| escritura secuencial | 2171 MB/s | 2025 MB/s | empate (p=0.21) |
| lectura aleatoria 4K | 13384 IOPS | 13621 IOPS | ~empate (+1.8%) |
| crear archivos chicos + fsync | 868/s | 948/s | Ubuntu |
| borrar archivos chicos | 7818/s | 81245/s | Ubuntu (×10) |
| leer archivos chicos (cache) | 10401/s | 61604/s | Ubuntu (×6) |
| guardado simulado 100 MB | 0.168 s | 0.090 s | Ubuntu (p=0.021) |
| Chrome ventana / listo | 0.26 / 0.52 s | 0.52 / 2.40 s | Windows |
| DAW ventana (Ableton vs Bitwig) | 4.31 s | 4.07 s | empate (p=0.059) |
| DAW listo | 4.31 s | 5.69 s | no concluyente (p=0.14) |

Ubuntu NTFS vs ext4 (mismo KIOXIA): NTFS gana escritura secuencial (2025 vs 1014 MB/s), archivos chicos y guardado; ext4 gana algo en lectura secuencial (+9%) y aleatoria (+4%).

Discos en Ubuntu: `disco_datos` = NTFS "Nuevo vol" (BitLocker desbloqueado, driver **ntfs3**); `disco_datos_ext4` = ~/benchris_tmp en la partición ext4 de Ubuntu (también en el KIOXIA). El UMIS (C:) tiene BitLocker y no se montó: `disco_sistema` no se midió en Linux.
Resultados Linux: discos de `linux_..._20261212-130119`, apps de `linux_..._20261212-131608`, combinados en `linux_..._20261212-131608_combinada` (es la que toma compare.py).

## Desinstalación de Ubuntu (12/12/2026)
Chris decidió quedarse solo con Windows: Ubuntu no gana lo suficiente como para justificar usar software alternativo (Bitwig en vez de Ableton/Rekordbox).
- Layout previo: disco 0 UMIS = ESP Windows 200 MB + C: (BitLocker TPM, PCR 7/11) + Recovery. Disco 1 KIOXIA = MSR + D: 180 GB (BitLocker, auto-unlock) + ESP Ubuntu 1,05 GB (part 3) + Linux ext4 ~296 GB (part 4). No era WSL (sin distros).
- [x] Paso 1: BitLocker de C: suspendido por 2 reinicios, `{bootmgr}` primero en `{fwbootmgr}`, entrada `ubuntu` (shimx64.efi) borrada con bcdedit. Windows arranca directo.
- [x] Paso 2 (hecho, D: = 512.093.392.896 B ≈ 476,9 GiB, libres 339,2 GB): diskpart `delete partition override` de las particiones 4 y 3 del disco 1, y `Resize-Partition` de D: a SizeMax (~477 GiB). Nada del home de Ubuntu hacía falta.
- [ ] Rotar la clave de recuperación de C: (quedó expuesta en el chat).
- Desde ahora el benchmark Linux no se puede volver a correr en esta PC.

## Advertencias
- Umbral de "listo" del DAW: 15% de CPU en Windows (Ableton) vs **40%** en Ubuntu (Bitwig en reposo usa 20–30%, con 15% nunca se estabilizaba). La comparación DAW es aproximada; además son programas distintos. 1 de 5 iteraciones de Bitwig abrió un proyecto con motor de audio (15.9 s).
- Escritura en ext4 sospechosa: en kernel 7.0 O_DIRECT sobre ext4 pasa por la page cache (verificado con /proc/diskstats); `rand_read_4k` se corrigió leyendo cada bloque una sola vez, pero `seq_write` en ext4 puede no ser comparable.
- Chrome en Ubuntu corre por XWayland (`--ozone-platform=x11`) para que wmctrl vea la ventana; puede sumar tiempo frente a Wayland nativo.
- `small_read_cached`/`small_delete` dependen de la cache del SO y de Defender (activo en Windows).

## Pendiente / abierto
- Medir el UMIS en Ubuntu si se desbloquea su BitLocker (clave de recuperación) y se monta.
- Revisar O_DIRECT en ext4 (¿fallback a buffered en este kernel?) y re-medir `seq_write` ext4, p.ej. con fio.
- Guardado real con Ctrl+S en Ableton/Bitwig (`save.enabled`) no se midió: falta un proyecto de prueba equivalente.

## Historial
## Hecho
- [x] `linux/bench_linux.py` (+ `bench_linux.sh`, `config.json`): probado de punta a punta en un contenedor Linux (disco + app simulada).
- [x] `windows/bench_windows.ps1` (+ `config.json`): sintaxis validada con PowerShell 7. El flujo, el progreso y la salida JSON/CSV se probaron en Linux; las llamadas a kernel32 (I/O sin caché, MoveFileEx) **solo se pueden probar en Windows real**.
- [x] `tools/compare.py`: compara las corridas con mediana, CV, Δ% y Welch t/p (p verificado: t=2, df=8 → p=0.0805).
- [x] README con uso y recomendaciones de metodología.

## Pendiente / próximos pasos
1. [hecho en Windows] ajustar las rutas de los discos (`label` ↔ mismo disco físico) y las rutas de las apps en ambos `config.json`.
2. [hecho] Correr `-Quick` en Windows y revisar si fallan las llamadas nativas o la detección de Rekordbox/Ableton (`process_names`, `candidates`).
3. Correr la versión completa en ambos SO, commitear `results/` y ejecutar `tools/compare.py results/`.
4. Opcional: proyecto de prueba equivalente en Ableton/Bitwig y `save.enabled=true` para medir el guardado real con Ctrl+S.

## Siguiente: Ubuntu
- En la PC con Ubuntu (dispositivo chris-manko-ubuntux): ajustar linux/config.json. `disco_sistema` y `disco_datos` tienen que apuntar a los mismos NVMe que en Windows: C: = UMIS RPJYJ512MML1QWY, D: = KIOXIA KBG50ZNT512G.
- Correr `./linux/bench_linux.sh --quick --yes`, después la corrida completa, y por último `python3 tools/compare.py results/`.
- Gotchas que se vieron en Windows: rekordbox necesita close_timeout_s=90, y en Ableton la ventana aparece recién cuando termina de cargar.
