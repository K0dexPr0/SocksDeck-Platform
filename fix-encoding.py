import sys

path = sys.argv[1]
data = open(path, 'rb').read()

# Replace the placeholder ?? pairs with the correct UTF-8 accented characters.
# These correspond to Spanish words in the error/log messages.
replacements = [
    (b'??ltima', 'última'.encode('utf-8')),
    (b'versi??n', 'versión'.encode('utf-8')),
    (b'Versi??n', 'Versión'.encode('utf-8')),
    (b'm??s', 'más'.encode('utf-8')),
    (b'est??', 'está'.encode('utf-8')),
    (b'p??blica', 'pública'.encode('utf-8')),
    (b'v??lida', 'válida'.encode('utf-8')),
    (b'v??lido', 'válido'.encode('utf-8')),
    (b'actualizaci??n', 'actualización'.encode('utf-8')),
    (b'Actualizaci??n', 'Actualización'.encode('utf-8')),
    (b'encontr??', 'encontró'.encode('utf-8')),
    (b'tocar??', 'tocará'.encode('utf-8')),
    (b'configuraci??n', 'configuración'.encode('utf-8')),
    (b'Configuraci??n', 'Configuración'.encode('utf-8')),
    (b'inv??lido', 'inválido'.encode('utf-8')),
    (b'conexi??n', 'conexión'.encode('utf-8')),
    (b'cl??ster', 'clúster'.encode('utf-8')),
    (b'Fall??', 'Falló'.encode('utf-8')),
    (b'N??mero', 'Número'.encode('utf-8')),
    (b'migraci??n', 'migración'.encode('utf-8')),
    (b'vac??o', 'vacío'.encode('utf-8')),
    (b'CR??TICO', 'CRÍTICO'.encode('utf-8')),
    (b'reconciliaci??n', 'reconciliación'.encode('utf-8')),
    (b'restauraci??n', 'restauración'.encode('utf-8')),
    (b'inici??', 'inició'.encode('utf-8')),
    (b'autom??ticamente', 'automáticamente'.encode('utf-8')),
    (b'ATENCI??N', 'ATENCIÓN'.encode('utf-8')),
    (b'a??n', 'aún'.encode('utf-8')),
    (b'recuperaci??n', 'recuperación'.encode('utf-8')),
    (b'qued??', 'quedó'.encode('utf-8')),
    (b'detect??', 'detectó'.encode('utf-8')),
    (b'super??', 'superó'.encode('utf-8')),
    (b'interrupci??n', 'interrupción'.encode('utf-8')),
    (b'aplicaci??n', 'aplicación'.encode('utf-8')),
    (b'instalaci??n', 'instalación'.encode('utf-8')),
    (b'recuper??', 'recuperó'.encode('utf-8')),
    (b'restaur??', 'restauró'.encode('utf-8')),
]
for old, new in replacements:
    data = data.replace(old, new)

# Any remaining ?? pairs should not exist; report them.
remaining = data.count(b'??')
open(path, 'wb').write(data)
print(f"remaining={remaining}")
