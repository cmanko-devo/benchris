# benchris: windows (Microsoft Windows 11 Home) vs linux (Ubuntu 26.04.1 LTS)

- **A** `results/windows_LAPTOPCHRIS_20261212-121315/results.json`: Microsoft Windows 11 Home | 10.0.26300 build 26300 | AMD Ryzen 7 7735HS with Radeon Graphics | 35.7 GB | energia: Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced) | 2026-12-12T12:13:15.7764182-03:00
  - disco `disco_sistema`: C:\benchris_tmp UMIS RPJYJ512MML1QWY NTFS SSD 
  - disco `disco_datos`: D:\benchris_tmp KBG50ZNT512G LS KIOXIA NTFS SSD 
- **B** `results/linux_chris-manko-ubuntux_20261212-131608_combinada/results.json`: Ubuntu 26.04.1 LTS | 7.0.0-48-generic | AMD Ryzen 7 7735HS with Radeon Graphics | 33.9 GB | energia: performance | 2026-12-12T13:01:19.028942-03:00
  - disco `disco_datos`: /run/media/cmanko/Nuevo vol/benchris_tmp KBG50ZNT512G LS KIOXIA ntfs3 SSD rw,nosuid,nodev,relatime,uid=1000,gid=1000,acl,iocharset=utf
  - disco `disco_datos_ext4`: /home/cmanko/benchris_tmp KBG50ZNT512G LS KIOXIA ext4 SSD rw,relatime

Δ% = (B − A) / A sobre medianas. 'Gana' tiene en cuenta si mas alto es mejor. p = Welch t de dos colas (p<0.05 ⇒ diferencia probablemente real).

| categoria | test | target | unidad | A mediana | A CV% | A n | B mediana | B CV% | B n | Δ% | gana | p |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| app | close | chrome | s | 0.215 | 3.1 | 5 | 0.204 | 0.1 | 5 | -5.1 | B | 0.036 |
| app | close | daw | s | 1.524 | 6.2 | 5 | 0.605 | 193.5 | 5 | -60.3 | B | 0.492 |
| app | close | rekordbox | s | 7.520 | 19.1 | 5 |  |  |  |  |  |  |
| app | launch_first | chrome | s | 0.600 | 0.0 | 1 | 2.397 | 0.0 | 1 | +299.8 | A |  |
| app | launch_first | daw | s | 4.351 | 0.0 | 1 | 5.937 | 0.0 | 1 | +36.5 | A |  |
| app | launch_first | rekordbox | s | 155.701 | 0.0 | 1 |  |  |  |  |  |  |
| app | launch_ready | chrome | s | 0.523 | 0.8 | 5 | 2.397 | 0.1 | 5 | +358.5 | A | 0.000 |
| app | launch_ready | daw | s | 4.310 | 3.1 | 5 | 5.686 | 56.2 | 5 | +31.9 | A | 0.137 |
| app | launch_ready | rekordbox | s | 20.420 | 62.9 | 5 |  |  |  |  |  |  |
| app | launch_window | chrome | s | 0.260 | 2.1 | 5 | 0.521 | 0.1 | 5 | +100.2 | A | 0.000 |
| app | launch_window | daw | s | 4.310 | 3.1 | 5 | 4.069 | 0.2 | 5 | -5.6 | B | 0.059 |
| app | launch_window | rekordbox | s | 19.839 | 65.9 | 5 |  |  |  |  |  |  |
| disk | rand_read_4k | disco_datos | IOPS | 13384.106 | 0.4 | 5 | 13621.100 | 0.3 | 5 | +1.8 | B | 0.000 |
| disk | rand_read_4k | disco_datos_ext4 | IOPS |  |  |  | 14120.124 | 0.7 | 5 |  |  |  |
| disk | rand_read_4k | disco_sistema | IOPS | 14553.912 | 1.9 | 5 |  |  |  |  |  |  |
| disk | save_sim_100MB | disco_datos | s | 0.168 | 26.9 | 5 | 0.090 | 12.3 | 5 | -46.3 | B | 0.021 |
| disk | save_sim_100MB | disco_datos_ext4 | s |  |  |  | 0.126 | 7.1 | 5 |  |  |  |
| disk | save_sim_100MB | disco_sistema | s | 0.080 | 6.7 | 5 |  |  |  |  |  |  |
| disk | save_sim_5MB | disco_datos | s | 0.011 | 29.3 | 5 | 0.007 | 7.3 | 5 | -37.9 | B | 0.111 |
| disk | save_sim_5MB | disco_datos_ext4 | s |  |  |  | 0.011 | 26.6 | 5 |  |  |  |
| disk | save_sim_5MB | disco_sistema | s | 0.006 | 5.9 | 5 |  |  |  |  |  |  |
| disk | seq_read | disco_datos | MB/s | 2457.037 | 1.7 | 5 | 1598.904 | 0.7 | 5 | -34.9 | A | 0.000 |
| disk | seq_read | disco_datos_ext4 | MB/s |  |  |  | 1747.100 | 1.7 | 5 |  |  |  |
| disk | seq_read | disco_sistema | MB/s | 3303.091 | 0.8 | 5 |  |  |  |  |  |  |
| disk | seq_write | disco_datos | MB/s | 2170.643 | 8.7 | 5 | 2025.254 | 3.7 | 5 | -6.7 | A | 0.211 |
| disk | seq_write | disco_datos_ext4 | MB/s |  |  |  | 1014.205 | 4.0 | 5 |  |  |  |
| disk | seq_write | disco_sistema | MB/s | 3162.417 | 4.5 | 5 |  |  |  |  |  |  |
| disk | small_create_fsync | disco_datos | files/s | 868.431 | 1.7 | 5 | 948.388 | 0.9 | 5 | +9.2 | B | 0.000 |
| disk | small_create_fsync | disco_datos_ext4 | files/s |  |  |  | 772.671 | 29.3 | 5 |  |  |  |
| disk | small_create_fsync | disco_sistema | files/s | 1001.598 | 3.2 | 5 |  |  |  |  |  |  |
| disk | small_delete | disco_datos | files/s | 7817.728 | 17.7 | 5 | 81245.408 | 3.6 | 5 | +939.2 | B | 0.000 |
| disk | small_delete | disco_datos_ext4 | files/s |  |  |  | 46140.495 | 0.9 | 5 |  |  |  |
| disk | small_delete | disco_sistema | files/s | 8276.474 | 1.4 | 5 |  |  |  |  |  |  |
| disk | small_read_cached | disco_datos | files/s | 10401.498 | 2.8 | 5 | 61604.168 | 5.8 | 5 | +492.3 | B | 0.000 |
| disk | small_read_cached | disco_datos_ext4 | files/s |  |  |  | 61554.917 | 3.3 | 5 |  |  |  |
| disk | small_read_cached | disco_sistema | files/s | 12776.581 | 4.0 | 5 |  |  |  |  |  |  |

**Resumen:** A gana 7 metricas, B gana 9; 9 diferencias con p<0.05.
Nota: en apps, 'daw' empareja Ableton (Windows) con Bitwig (Linux): son programas distintos, compara experiencia, no el SO puro.

## Ubuntu: NTFS (ntfs3) vs ext4, mismo disco KIOXIA

A = `disco_datos` (NTFS, BitLocker, driver ntfs3) · B = `disco_datos_ext4` (ext4, particion de Ubuntu). Δ% = (B − A) / A sobre medianas.

| test | unidad | NTFS mediana | ext4 mediana | Δ% | gana | p |
|---|---|---|---|---|---|---|
| seq_write | MB/s | 2025.254 | 1014.205 | -49.9 | NTFS | 0.000 |
| seq_read | MB/s | 1598.904 | 1747.100 | +9.3 | ext4 | 0.000 |
| rand_read_4k | IOPS | 13621.100 | 14120.124 | +3.7 | ext4 | 0.000 |
| small_create_fsync | files/s | 948.388 | 772.671 | -18.5 | NTFS | 0.041 |
| small_read_cached | files/s | 61604.168 | 61554.917 | -0.1 | NTFS | 0.946 |
| small_delete | files/s | 81245.408 | 46140.495 | -43.2 | NTFS | 0.000 |
| save_sim_5MB | s | 0.007 | 0.011 | +57.8 | NTFS | 0.024 |
| save_sim_100MB | s | 0.090 | 0.126 | +39.5 | NTFS | 0.002 |

## Notas de la corrida Linux

- Discos: el UMIS (C: en Windows) tiene BitLocker y no esta montado en Ubuntu, asi que `disco_sistema` no se midio. Ubuntu esta instalado en el KIOXIA (ext4).
- `disco_datos` en Linux = particion NTFS 'Nuevo vol' desbloqueada (dm-crypt BitLocker) y montada con **ntfs3** (driver del kernel), no ntfs-3g/fuseblk.
- Los resultados de Linux combinan dos corridas: discos de `linux_..._20261212-130119` y apps de `linux_..._20261212-131608` (la primera se interrumpio porque Bitwig nunca bajaba del umbral de CPU de 15%).
- Umbral de 'listo' de Bitwig: 40% de un nucleo (Ableton en Windows: 15%). Bitwig en reposo consume ~20-30% (GUI + motor de audio). En 1 de 5 iteraciones Bitwig abrio un proyecto con motor de audio y tardo 15,9 s (y no cerro solo: se mato a los 20 s); por eso el CV alto.
- Chrome Linux: corre por XWayland (`--ozone-platform=x11`) para que wmctrl vea la ventana; puede ser algo mas lento que Wayland nativo.
- `small_read_cached` / `small_delete`: dependen mucho de la cache del SO y de Defender en Windows (tiempo real activo); no reflejan solo el disco.
- ext4 `seq_write` mas lento que ntfs3: en este kernel O_DIRECT sobre ext4 termina pasando por la page cache (verificado con /proc/diskstats), y se suma el fsync final.
