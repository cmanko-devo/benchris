# Windows: antes vs despues de la optimizacion

- **Antes** `results\windows_LAPTOPCHRIS_20261212-121315\results.json` - 2026-12-12T12:13:15.7764182-03:00 | energia: Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced) | Defender RT: True | uptime al inicio: 949 s
- **Despues** `results\windows_LAPTOPCHRIS_20261212-135509\results.json` - 2026-12-12T13:55:09.2766587-03:00 | energia: Power Scheme GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (Balanced) | Defender RT: True | uptime al inicio: 307 s

**Cambios aplicados entre corridas:** overlay de energía con corriente ya estaba en Mejor rendimiento (sin cambio); suspensión selectiva de USB con corriente 1→0; PCIe ASPM con corriente 2→0; Defender: exclusiones de rutas D:\Tracks, C:\Produccion, D:\Produccion, AppData\Roaming\Pioneer, Music\rekordbox, D:\PIONEER, D:\Rekordbox y de procesos rekordbox.exe y Ableton Live 12 Suite.exe; inicio: uTorrent Web y Docker Desktop deshabilitados; reinicio entre corridas. Las carpetas temporales del benchmark (C:\benchris_tmp, D:\benchris_tmp) NO están excluidas en Defender, así que las pruebas de disco no miden el efecto de las exclusiones.

Δ% = (despues − antes) / antes sobre medianas. Significativo = p Welch < 0.05 **y** |Δ%| mayor que el CV más alto de ambas corridas; si no, *ruido*. Con n=5 por lado, la potencia es baja: "ruido" no prueba que no haya efecto.

| metrica | target | unidad | antes (mediana) | despues (mediana) | Δ% | CV antes % | CV despues % | n antes/despues | p | veredicto |
|---|---|---|---|---|---|---|---|---|---|---|
| app/cierre | chrome | s | 0.215 | 0.217 | +0.9 | 3.1 | 3.0 | 5 / 5 | 0.218 | ruido |
| app/primer arranque | chrome | s | 0.600 | 0.605 | +0.8 | 0.0 | 0.0 | 1 / 1 |  | n=1 (orientativo) |
| app/listo (en caliente) | chrome | s | 0.523 | 0.526 | +0.6 | 0.8 | 1.8 | 5 / 5 | 0.768 | ruido |
| app/ventana visible | chrome | s | 0.260 | 0.258 | -0.9 | 2.1 | 3.0 | 5 / 5 | 0.477 | ruido |
| app/cierre | ableton | s | 1.524 | 1.717 | +12.7 | 6.2 | 10.9 | 5 / 5 | 0.240 | ruido |
| app/primer arranque | ableton | s | 4.351 | 6.060 | +39.3 | 0.0 | 0.0 | 1 / 1 |  | n=1 (orientativo) |
| app/listo (en caliente) | ableton | s | 4.310 | 4.273 | -0.9 | 3.1 | 8.1 | 5 / 5 | 0.708 | ruido |
| app/ventana visible | ableton | s | 4.310 | 4.031 | -6.5 | 3.1 | 3.8 | 5 / 5 | 0.295 | ruido |
| app/cierre | rekordbox | s | 7.520 | 5.995 | -20.3 | 19.1 | 22.0 | 5 / 5 | 0.127 | ruido |
| app/primer arranque | rekordbox | s | 155.7 | 127.6 | -18.0 | 0.0 | 0.0 | 1 / 1 |  | n=1 (orientativo) |
| app/listo (en caliente) | rekordbox | s | 20.420 | 29.609 | +45.0 | 62.9 | 46.6 | 5 / 2 (+3 timeout) | 0.969 | ruido ⚠ timeouts |
| app/ventana visible | rekordbox | s | 19.839 | 27.501 | +38.6 | 65.9 | 50.8 | 5 / 2 | 0.952 | ruido |
| disk/rand_read_4k | disco_datos | IOPS | 13384.1 | 13473.3 | +0.7 | 0.4 | 1.2 | 5 / 5 | 0.349 | ruido |
| disk/save_sim_100MB | disco_datos | s | 0.168 | 0.180 | +7.0 | 26.9 | 28.3 | 5 / 5 | 0.985 | ruido |
| disk/save_sim_5MB | disco_datos | s | 0.011 | 0.012 | +1.5 | 29.3 | 24.5 | 5 / 5 | 0.602 | ruido |
| disk/seq_read | disco_datos | MB/s | 2457.0 | 2461.0 | +0.2 | 1.7 | 3.9 | 5 / 5 | 0.399 | ruido |
| disk/seq_write | disco_datos | MB/s | 2170.6 | 2104.3 | -3.1 | 8.7 | 14.0 | 5 / 5 | 0.368 | ruido |
| disk/small_create_fsync | disco_datos | files/s | 868.4 | 709.2 | -18.3 | 1.7 | 5.1 | 5 / 5 | 0.000 | **empeora** significativa |
| disk/small_delete | disco_datos | files/s | 7817.7 | 6433.6 | -17.7 | 17.7 | 3.1 | 5 / 5 | 0.181 | ruido |
| disk/small_read_cached | disco_datos | files/s | 10401.5 | 8538.2 | -17.9 | 2.8 | 0.6 | 5 / 5 | 0.000 | **empeora** significativa |
| disk/rand_read_4k | disco_sistema | IOPS | 14553.9 | 14736.7 | +1.3 | 1.9 | 2.1 | 5 / 5 | 0.216 | ruido |
| disk/save_sim_100MB | disco_sistema | s | 0.080 | 0.076 | -5.2 | 6.7 | 7.4 | 5 / 5 | 0.363 | ruido |
| disk/save_sim_5MB | disco_sistema | s | 0.006 | 0.007 | +14.4 | 5.9 | 9.6 | 5 / 5 | 0.093 | ruido |
| disk/seq_read | disco_sistema | MB/s | 3303.1 | 3302.5 | +0.0 | 0.8 | 2.3 | 5 / 5 | 0.752 | ruido |
| disk/seq_write | disco_sistema | MB/s | 3162.4 | 3224.4 | +2.0 | 4.5 | 13.0 | 5 / 5 | 0.554 | ruido |
| disk/small_create_fsync | disco_sistema | files/s | 1001.6 | 891.1 | -11.0 | 3.2 | 9.4 | 5 / 5 | 0.010 | **empeora** significativa |
| disk/small_delete | disco_sistema | files/s | 8276.5 | 6287.2 | -24.0 | 1.4 | 11.4 | 5 / 5 | 0.003 | **empeora** significativa |
| disk/small_read_cached | disco_sistema | files/s | 12776.6 | 10101.6 | -20.9 | 4.0 | 7.5 | 5 / 5 | 0.000 | **empeora** significativa |

## Lectura

- **Chrome, Ableton (arranque en caliente y ventana) y lecturas/escrituras secuenciales:** no hay cambio. Todas las diferencias caen dentro del ruido.
- **Rekordbox:** en 3 de las 5 repeticiones en caliente la ventana no apareció en 240 s (timeout), con el proceso vivo y la CPU cerca de 0%. Esto apunta a un diálogo o un bloqueo (login, actualización, aviso de la base de datos) y no a lentitud de disco o CPU. Las 2 repeticiones válidas (39,4 s y 19,9 s) no alcanzan para concluir nada. El primer arranque bajó de 155,7 s a 127,6 s (−18%), pero con n=1 es orientativo. El cierre bajó un 20%, pero está dentro del ruido. **Hay que repetir la medición de Rekordbox mirando la pantalla.**
- **Archivos chicos (crear+fsync, leer en caché, borrar) en C: y D::** empeoraron entre 11% y 24%, y la diferencia es estadísticamente significativa. No lo explican los cambios aplicados: las carpetas del benchmark no están excluidas en Defender, y apagar ASPM o la suspensión USB no frena el sistema de archivos. La causa más probable es la diferencia de condiciones. La corrida "después" empezó 307 s después del arranque (contra 949 s en la línea base), tras tres reinicios seguidos, con el indexado, Defender y las tareas de mantenimiento todavía activos. Para separar las dos cosas hay que repetir la corrida con más de 15 minutos de uptime y la laptop en reposo.
- **Guardado simulado de 5 y 100 MB:** sin cambio significativo en ningún disco.
- **Conclusión provisional:** los ajustes no muestran mejoras medibles con este benchmark. El efecto que más interesa, las exclusiones de Defender sobre la música, los proyectos y la base de Rekordbox, no lo cubren las pruebas de disco (que escriben en `benchris_tmp`). Se vería en el análisis o la importación de pistas y en la exportación a USB dentro de Rekordbox, que no se miden acá.