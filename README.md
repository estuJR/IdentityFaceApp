# Identity FaceApp

App de iPhone (SwiftUI) para proteger tu Mac con reconocimiento facial.

## La idea

1. Al encender la Mac aparece la pantalla de la contraseña.
2. Al poner la contraseña y entrar, la Mac toma una foto automáticamente.
3. La foto se analiza biométricamente. Si no es un rostro guardado (Dueño o Familia), se bloquean apps, archivos, atajos y notificaciones, y llega una notificación al iPhone.
4. Desde el iPhone se acepta o se rechaza a la persona. Al aceptar, la foto va a la papelera.
5. La app tiene una sección de Familia para agregar rostros que también pueden entrar.

Las notas originales están en `IMG_9222_1.jpeg` y `IMG_9223_1.jpeg`, y el prototipo visual en `identity-faceapp.html`.

## Pantallas

| Pestaña | Qué hace |
| --- | --- |
| **Home** | Estado de la Mac, entradas recientes y 4 accesos: **Bloquear** (apps, archivos, atajos, notificaciones o toda la Mac), **Actividad** (qué se hace en la Mac, en vivo), **Mensaje** (texto que aparece en la pantalla de la Mac) y **Foto** (tomar foto con la cámara de la Mac). |
| **Face ID** | Rostro del dueño y de la Familia. Agregar rostros con la cámara o desde Fotos, quitar acceso y probar el reconocimiento con una foto. |
| **Days** | Calendario del mes con las horas de uso por día y una línea de tiempo de cada día (inicios de sesión, apps, intrusos). |
| **Bank** | Saldo, cuenta de ahorros y monetaria, pasar dinero entre cuentas, gastos por categoría, movimientos, suscripciones con aviso 3 días antes y exportar a Excel (CSV). |

El botón de la laptop en Home abre el **simulador de la Mac**: muestra su pantalla y permite simular quién entra (desconocido, dueño, familia o una foto real).

## App de la Mac (FaceApp Mac)

Vive en la barra de menú (ícono de Face ID) y no aparece en el Dock.

1. **Al iniciar sesión** (o al desbloquear la pantalla con la contraseña) toma una foto con la cámara y la compara con los rostros del dueño y la familia que se registraron en el iPhone.
2. **Si te reconoce**, muestra "Bienvenido" y avisa al iPhone.
3. **Si no te reconoce** (o no se ve ningún rostro), cubre todas las pantallas, desactiva Dock, menú, Cmd+Tab, Forzar salida y Cerrar sesión, oculta las apps y el Finder, guarda la foto en `~/Library/Application Support/IdentityFaceMac/Intrusos` y manda la alerta con la foto al iPhone.
4. **Desde el iPhone**: Aceptar libera la Mac y manda la foto a la Papelera; Rechazar la deja bloqueada. En la pantalla de bloqueo, el dueño puede tocar "Soy yo" para que vuelva a verificar su rostro.
5. Desde el iPhone también se puede: bloquear apps, archivos, atajos y notificaciones por separado, bloquear toda la Mac, mandar mensajes que aparecen en la pantalla, tomar fotos y ver la actividad (qué app está al frente y cuánto se usó cada una hoy).

**Mientras no haya un rostro del dueño registrado, la Mac no bloquea a nadie**, para no dejarte fuera.

### Primera vez

1. Abre el esquema **IdentityFaceMac** en Xcode y córrelo (o copia `IdentityFaceMac.app` a Aplicaciones).
2. En la ventana de FaceApp Mac: permite la **Cámara**, la **Accesibilidad** (para bloquear atajos) y activa **Abrir FaceApp al iniciar sesión**.
3. En el iPhone: toca tu inicial (Ajustes) → **Vincular Mac** y escanea el código QR. También puedes tocar "Copiar enlace" en la Mac y pegarlo en el iPhone.
4. En el iPhone, pestaña **Face ID**: toca tu nombre y mueve la cabeza en círculo, como al configurar Face ID. El rostro se manda solo a la Mac.
5. En la Mac, **Probar reconocimiento (sin bloquear)** para ver si te reconoce.

### Notificaciones

macOS no permite activar "No molestar" desde una app. Para que el bloqueo de notificaciones funcione, crea dos atajos en la app **Atajos** de la Mac: **FaceApp silenciar** (activa No molestar) y **FaceApp avisos** (lo desactiva).

### Sin internet: código para desbloquear

Si la Mac no tiene internet, no puede avisarte, pero igual puedes aceptar a alguien desde el iPhone:
FaceApp → **Bloquear → Código para desbloquear** (pide Face ID). Es un código de 6 números que cambia cada 30 s,
como los de verificación de los bancos. Se escribe en la pantalla de bloqueo de la Mac, o se dicta por teléfono.
La Mac lo calcula con la misma llave del QR, así que **no necesita internet ni red**. Después de 5 códigos incorrectos espera 1 minuto (y luego más).

Si la Mac no tenía internet cuando detectó al intruso, guarda la alerta y la manda en cuanto vuelva la conexión.

### Si te quedas bloqueado

1. En la pantalla de bloqueo toca **"Soy yo: verificar mi rostro"**, o escribe el **código** de tu iPhone.
2. O toca **Aceptar** en la alerta del iPhone (en la misma red Wi-Fi).
3. Si nada funciona: apaga la Mac manteniendo presionado el botón de encendido y arranca en **modo seguro** (en Mac con Apple Silicon: mantén el botón de encendido hasta ver las opciones, elige el disco y mantén **Mayúsculas** → "Continuar en modo seguro"). En modo seguro no se abren las apps de inicio de sesión, así que FaceApp no corre y puedes entrar a revisar.

Solo en las compilaciones **Debug** (las que se corren desde Xcode), **Cmd + Opción + Mayús + U** quita el bloqueo. La versión final (Release) no tiene ese atajo.

### Cómo reconoce

- Se recorta **solo la cara** (sin fondo ni pelo) y se compara en **escala de grises**, para que no influyan el cuarto ni la luz.
- Para dejar pasar a alguien, la cara tiene que parecerse en promedio a **sus 3 huellas más parecidas**, no a una sola.
- Cuando la Mac te reconoce con mucha seguridad (o tocas "Soy yo"), guarda esa huella tomada con **su propia cámara** (máximo 10 por persona) y te reconoce mejor con su luz.
- Si **rechazas** a alguien desde el iPhone, la Mac recuerda su cara: si alguien se parece más a un rechazado que al dueño, no entra.
- Ajusta el límite en el iPhone: Ajustes → Sensibilidad del reconocimiento (Estricto ↔ Flexible).

## Conexión iPhone ↔ Mac

- Por la **red Wi-Fi local**: la Mac se anuncia con Bonjour (`_identityface._tcp`) y el iPhone la busca. No hacen falta cuentas ni servidores.
- Se vinculan con un **código QR** que trae una llave secreta de 32 bytes. Cada mensaje va cifrado con **ChaCha20-Poly1305** (CryptoKit), y lleva el reto de la conexión y un contador para que nadie pueda repetir mensajes viejos. Si alguien en la red no tiene la llave, la conexión se corta.
- **Fuera de casa: iCloud (CloudKit).** Cuando la Mac detecta a un intruso, guarda el aviso cifrado en la base de datos privada de tu iCloud y iCloud manda una **notificación push** al iPhone (con Aceptar / Rechazar), aunque la app esté cerrada. Las órdenes del iPhone (aceptar, rechazar, bloquear, mensajes) viajan igual y la Mac las lee cada pocos segundos. Todo va cifrado con la misma llave del código QR. La extensión **FaceAppNotification** descifra el aviso antes de mostrarlo y pone la **foto de quien está frente a la Mac** dentro de la notificación y el **logo de FaceApp a la izquierda** (notificación de comunicación, como las de mensajes). Tocar la notificación abre la app en la alerta.
- Requisito: el iPhone y la Mac deben usar **la misma cuenta de iCloud**. En la Mac, "Probar alerta en el iPhone" manda una alerta de prueba sin bloquear nada.

## Pagos que se restan solos (Bank)

Apple no deja que las apps lean los pagos de Wallet directamente. FaceApp trae dos acciones para la app **Atajos**, y con una automatización cada pago se resta solo de la cuenta monetaria (la categoría se adivina por el comercio: Uber → Transporte, Super La Torre → Comida…).

**Pagos con Apple Pay** (acercando el iPhone o el reloj):
1. Atajos → **Automatización** → **+** → **Transacción**.
2. Elige tus tarjetas, marca **Ejecutar inmediatamente** → Siguiente → **Nuevo atajo**.
3. Agrega la acción **Registrar pago con tarjeta** (de FaceApp). En *Monto* pon la variable **Entrada del atajo → Monto**, en *Comercio* **Comercio** y en *Tarjeta* **Nombre**.

**Pagos con la tarjeta física o en línea** (si tu banco te manda SMS):
1. Atajos → **Automatización** → **+** → **Mensaje**, remitente: tu banco, y marca **Ejecutar inmediatamente**.
2. Agrega la acción **Registrar pago desde mensaje del banco** y en *Mensaje* pon **Entrada del atajo → Contenido**.

## Cómo está hecho

```
Shared/                              Código que usan las dos apps
├── LinkModels.swift                 Mensajes entre iPhone y Mac, rostros, vinculación
├── LinkChannel.swift                Conexión cifrada (Network + CryptoKit)
├── FaceCore.swift                   Análisis biométrico con Vision
└── Keychain.swift                   Llavero

IdentityFaceMac/                     App de la Mac
├── Agent.swift                      Verifica al iniciar sesión, bloquea y responde al iPhone
├── CameraCapture.swift              Foto con la cámara (AVFoundation)
├── LockController.swift             Bloqueo de pantalla, apps, archivos, atajos y notificaciones
├── ActivityTracker.swift            Tiempo de uso por app
├── LinkServer.swift                 Servidor Bonjour
└── MacViews.swift                   Ajustes con código QR y pantalla de bloqueo

IdentityFaceApp/                     App del iPhone
├── MyApp.swift, RootView.swift      Entrada de la app y pestañas
├── Models/                          Modelos (Mac, personas, entradas, banco) y datos de ejemplo
├── Services/
│   ├── AppStore.swift               Estado de la app y toda la lógica; se guarda en JSON cifrado
│   ├── FaceAnalyzer.swift           Fotos del iPhone → análisis compartido (FaceCore)
│   ├── MacConnection.swift          Conexión con la Mac real (Bonjour) y Mac de demostración
│   ├── NotificationService.swift    Alerta de intruso con Aceptar/Rechazar y recordatorios de pago
│   └── Formatters.swift             Quetzales y fechas en español
└── Views/                           Home, FaceID, Days, Bank, Mac y componentes

FaceAppNotification/                 Extensión de notificaciones del iPhone
└── NotificationService.swift        Baja el aviso de iCloud, lo descifra y pone la foto en la notificación
```

- La app empieza vacía: solo existe el dueño, sin fotos. Los rostros, fotos, entradas y movimientos que agregues se guardan en `Application Support/identity-faceapp.json` dentro del iPhone, con cifrado de iOS (`completeFileProtection`). No se sube nada a internet.
- De cada rostro se guarda una miniatura recortada y su "huella" de Vision (los números que se comparan para reconocer a la persona), no la foto completa.
- iOS 18 o superior, SwiftUI, `@Observable`, Vision y UserNotifications. Sin dependencias externas.
- Abre `IdentityFaceApp/IdentityFaceApp.xcodeproj` en Xcode y corre el esquema **IdentityFaceApp**.

## Pendiente

- Pedir el Face ID real del iPhone antes de aceptar a alguien.
- Afinar el reconocimiento: el análisis actual usa "feature prints" de Vision; un modelo de reconocimiento facial dedicado será más preciso.
- Conectar Bank con datos reales del banco / Apple Pay.
