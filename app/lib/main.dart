import 'dart:convert'; // jsonEncode / jsonDecode: convertir entre texto JSON y objetos Dart
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

// ===== CONFIGURACIÓN: lo único que cambia al pasar a la nube =====
// En Render será algo como 'wss://tu-servicio.onrender.com'
// const String servidor = 'ws://localhost:8080';
// El servidor se elige AL COMPILAR con --dart-define. Si no se indica,
// se usa el servidor local. Así el mismo código sirve para desarrollo y para la nube.
const String servidor =
    String.fromEnvironment('SERVIDOR', defaultValue: 'ws://localhost:8080');
const String conversacion = 'con-general';

void main() => runApp(const UditChatApp());

/// La aplicación: define el tema y la primera pantalla.
class UditChatApp extends StatelessWidget {
  const UditChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UDIT Chat',
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: const PantallaNombre(),
    );
  }
}

// ---------------------------------------------------------------------
// PANTALLA 1: pedir el nombre (no hay login, solo un nombre)
// ---------------------------------------------------------------------
class PantallaNombre extends StatefulWidget {
  const PantallaNombre({super.key});

  @override
  State<PantallaNombre> createState() => _PantallaNombreState();
}

class _PantallaNombreState extends State<PantallaNombre> {
  // Controla el texto que escribe el usuario en el campo.
  final _controlador = TextEditingController();

  void _entrar() {
    final nombre = _controlador.text.trim();
    if (nombre.isEmpty) return; // sin nombre no se entra
    // Navegar a la pantalla del chat pasándole el nombre.
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PantallaChat(nombre: nombre)),
    );
  }

  @override
  void dispose() {
    _controlador.dispose(); // liberar recursos al salir de la pantalla
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('UDIT Chat')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TextField(
              controller: _controlador,
              decoration: const InputDecoration(
                labelText: 'Tu nombre',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (_) => _entrar(), // Enter también entra
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _entrar, child: const Text('Entrar al chat')),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// PANTALLA 2: el chat
// ---------------------------------------------------------------------
class PantallaChat extends StatefulWidget {
  final String nombre;
  const PantallaChat({super.key, required this.nombre});

  @override
  State<PantallaChat> createState() => _PantallaChatState();
}

class _PantallaChatState extends State<PantallaChat> {
  WebSocketChannel? _canal;          // la conexión con el servidor
  final _texto = TextEditingController();
  // Cada mensaje es un Map con: id, conversacionId, emisorId, texto, enviadoEn
  final List<Map<String, dynamic>> _mensajes = [];
  String _estado = 'Conectando...';

  @override
  void initState() {
    super.initState();
    _conectar(); // al abrir la pantalla, nos conectamos
  }

  Future<void> _conectar() async {
    try {
      final canal = WebSocketChannel.connect(Uri.parse(servidor));
      await canal.ready; // esperamos a que la conexión esté realmente abierta
      if (!mounted) {    // si el usuario salió mientras esperábamos, cerramos
        canal.sink.close();
        return;
      }
      _canal = canal;
      setState(() => _estado = 'Conectado');

      // Cada mensaje que llegue del servidor se procesa en _alRecibir.
      canal.stream.listen(
        _alRecibir,
        onDone: () {
          if (mounted) setState(() => _estado = 'Desconectado');
        },
      );

      // Primer mensaje del protocolo: UNIRSE (el mismo JSON que en la página HTML).
      canal.sink.add(jsonEncode({
        'evento': 'UNIRSE',
        'conversacionId': conversacion,
        'usuarioId': widget.nombre,
      }));
    } catch (e) {
      if (mounted) setState(() => _estado = 'No se pudo conectar al servidor');
    }
  }

  /// Llega una línea del servidor: miramos su "evento" y actuamos.
  void _alRecibir(dynamic dato) {
    final datos = jsonDecode(dato as String) as Map<String, dynamic>;
    switch (datos['evento']) {
      case 'HISTORIAL': // al entrar: los últimos mensajes guardados en MongoDB
        setState(() {
          _mensajes
            ..clear()
            ..addAll((datos['mensajes'] as List).cast<Map<String, dynamic>>());
        });
      case 'MENSAJE': // un mensaje nuevo en tiempo real
        setState(() => _mensajes.add(datos['mensaje'] as Map<String, dynamic>));
      case 'ERROR': // el servidor rechazó algo: se lo mostramos al usuario
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${datos['codigo']}: ${datos['mensaje']}')),
        );
    }
  }

  void _enviar() {
    final texto = _texto.text.trim();
    if (texto.isEmpty || _canal == null) return;
    // Segundo mensaje del protocolo: ENVIAR. El servidor pone id, emisor y fecha.
    _canal!.sink.add(jsonEncode({
      'evento': 'ENVIAR',
      'conversacionId': conversacion,
      'texto': texto,
    }));
    _texto.clear();
  }

  @override
  void dispose() {
    _canal?.sink.close(); // cerrar la conexión al salir
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Chat · ${widget.nombre}')),
      body: Column(
        children: [
          // Barra con el estado de la conexión
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(4),
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Text(_estado, textAlign: TextAlign.center),
          ),
          // Lista de mensajes. reverse: true la ancla abajo, así siempre se ve
          // el más reciente; por eso leemos la lista "al revés".
          Expanded(
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(8),
              itemCount: _mensajes.length,
              itemBuilder: (context, i) {
                final m = _mensajes[_mensajes.length - 1 - i];
                final mio = m['emisorId'] == widget.nombre;
                return Align(
                  alignment: mio ? Alignment.centerRight : Alignment.centerLeft,
                  child: Card(
                    color: mio ? Theme.of(context).colorScheme.primaryContainer : null,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!mio)
                            Text(m['emisorId'] as String,
                                style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text(m['texto'] as String),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          // Campo de texto y botón de enviar
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _texto,
                      decoration: const InputDecoration(
                        hintText: 'Escribe un mensaje',
                        border: OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => _enviar(),
                    ),
                  ),
                  IconButton(onPressed: _enviar, icon: const Icon(Icons.send)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}