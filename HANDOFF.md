# HANDOFF – benchris (Windows vs Ubuntu)

Estado: scripts listos y PR abierto (rama `claude/project-thread-8um5yi`). Falta que Chris los corra en su PC.

## Hecho
- [x] `linux/bench_linux.py` (+ `bench_linux.sh`, `config.json`): probado de punta a punta en un contenedor Linux (disco + app simulada).
- [x] `windows/bench_windows.ps1` (+ `config.json`): sintaxis validada con PowerShell 7. El flujo, el progreso y la salida JSON/CSV se probaron en Linux; las llamadas a kernel32 (I/O sin caché, MoveFileEx) **solo se pueden probar en Windows real**.
- [x] `tools/compare.py`: compara las corridas con mediana, CV, Δ% y Welch t/p (p verificado: t=2, df=8 → p=0.0805).
- [x] README con uso y recomendaciones de metodología.

## Pendiente / próximos pasos
1. Chris: ajustar las rutas de los discos (`label` ↔ mismo disco físico) y las rutas de las apps en ambos `config.json`.
2. Correr `-Quick` en Windows y revisar si fallan las llamadas nativas o la detección de Rekordbox/Ableton (`process_names`, `candidates`).
3. Correr la versión completa en ambos SO, commitear `results/` y ejecutar `tools/compare.py results/`.
4. Opcional: proyecto de prueba equivalente en Ableton/Bitwig y `save.enabled=true` para medir el guardado real con Ctrl+S.
