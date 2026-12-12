# HANDOFF – benchris (Windows vs Ubuntu)

Estado: Windows CORRIDO y subido (results/windows_LAPTOPCHRIS_20261212-121315, commit 5df29f0). Falta la corrida en Ubuntu. No hay PR: el repo no tiene `main` y esta rama es la default.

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
