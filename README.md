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

## Cómo está hecho

```
IdentityFaceApp/
├── MyApp.swift, RootView.swift      Entrada de la app y pestañas
├── Models/                          Modelos (Mac, personas, entradas, banco) y datos de ejemplo
├── Services/
│   ├── AppStore.swift               Estado de la app y toda la lógica; se guarda en JSON cifrado
│   ├── FaceAnalyzer.swift           Análisis biométrico con Vision (detecta, recorta y compara rostros)
│   ├── MacConnection.swift          Protocolo para hablar con la Mac + Mac simulada
│   ├── NotificationService.swift    Alerta de intruso con Aceptar/Rechazar y recordatorios de pago
│   └── Formatters.swift             Quetzales y fechas en español
└── Views/                           Home, FaceID, Days, Bank, Mac y componentes
```

- La app empieza vacía: solo existe el dueño, sin fotos. Los rostros, fotos, entradas y movimientos que agregues se guardan en `Application Support/identity-faceapp.json` dentro del iPhone, con cifrado de iOS (`completeFileProtection`). No se sube nada a internet.
- De cada rostro se guarda una miniatura recortada y su "huella" de Vision (los números que se comparan para reconocer a la persona), no la foto completa.
- iOS 18 o superior, SwiftUI, `@Observable`, Vision y UserNotifications. Sin dependencias externas.
- Abre `IdentityFaceApp/IdentityFaceApp.xcodeproj` en Xcode y corre el esquema **IdentityFaceApp**.

## Pendiente

- **Agente de macOS**: la app que corre en la Mac al iniciar sesión, toma la foto, aplica los bloqueos y muestra los mensajes. Hoy la Mac está simulada con `SimulatedMacConnection`.
- **Conexión real iPhone ↔ Mac** (por ejemplo CloudKit o push notifications con un servidor) implementando `MacConnection`.
- Afinar el reconocimiento: el análisis actual usa "feature prints" de Vision; un modelo de reconocimiento facial dedicado será más preciso.
- Conectar Bank con datos reales del banco / Apple Pay.
