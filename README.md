# Concordia

Concordia — prototipo convertido a aplicación real (branch feature/supabase-backend)

Este PR agrega la migración inicial para Supabase/Postgres, archivos base para integrar Supabase en el frontend y una estructura inicial para dividir el código en módulos.

IMPORTANTE:
- Ejecuta `migrations/001_init.sql` en tu proyecto Supabase (SQL Editor o supabase CLI). Contiene tablas, RLS, triggers y funciones RPC necesarias.
- No subas claves privadas al repositorio. Usa `.env` para variables de entorno.

Archivos añadidos en la rama feature/supabase-backend:
- migrations/001_init.sql
- .env.example
- src/js/services/supabase.js
- src/js/services/trips.js
- src/js/services/driver.js
- src/js/maps/maplibre.js
- src/js/bootstrap.js

Siguientes pasos recomendados:
1) Aplicar la migración en Supabase.
2) Proveer SUPABASE_URL y SUPABASE_ANON_KEY en el frontend (o en un archivo .env local que tu servidor de desarrollo lea).
3) Ejecutar el frontend (sirve la carpeta `src/`) y probar flujo con dos navegadores (pasajero y conductor).

Si quieres que yo ejecute la migración en tu proyecto Supabase, invítame como miembro al proyecto o crea un token temporal con permisos para ejecutar SQL. Me indicas y la aplico y pruebo.
