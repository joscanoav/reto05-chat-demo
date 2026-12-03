package es.udit.chat;

import java.net.InetSocketAddress;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import org.java_websocket.WebSocket;
import org.java_websocket.handshake.ClientHandshake;
import org.java_websocket.server.WebSocketServer;

/**
 * Transporte WebSocket. Reutiliza SIN CAMBIOS Protocolo, SesionCliente y
 * GestorConversaciones: solo cambia cómo llegan y salen los mensajes.
 *
 * Diferencia con TCP: aquí NO creamos un hilo por cliente. La librería
 * mantiene un grupo de hilos y llama a onMessage cuando llega algo.
 */
public class ServidorWebSocket extends WebSocketServer {

    // UN solo gestor compartido, igual que en el servidor TCP.
    private final GestorConversaciones gestor = new GestorConversaciones();

    // Para cada conexión WebSocket, su sesión. Mapa concurrente: lo usan varios hilos.
    private final Map<WebSocket, SesionCliente> sesiones = new ConcurrentHashMap<>();

    public ServidorWebSocket(int puerto) {
        super(new InetSocketAddress(puerto));
    }

    /** Un cliente nuevo se conecta: le creamos su sesión. */
    @Override
    public void onOpen(WebSocket conexion, ClientHandshake handshake) {
        // "conexion::send" = "para escribirle a este cliente, usa send de su WebSocket"
        sesiones.put(conexion, new SesionCliente(gestor, conexion::send));
        System.out.println("Cliente conectado: " + conexion.getRemoteSocketAddress());
    }

    /** Llega un mensaje: lo procesa la sesión de ese cliente. */
    @Override
    public void onMessage(WebSocket conexion, String mensaje) {
        SesionCliente sesion = sesiones.get(conexion);
        if (sesion != null) {
            sesion.procesar(mensaje);
        }
    }

    /** El cliente se desconecta: limpiamos, igual que el finally del TCP. */
    @Override
    public void onClose(WebSocket conexion, int codigo, String motivo, boolean remoto) {
        SesionCliente sesion = sesiones.remove(conexion);
        if (sesion != null) {
            gestor.salirDeTodas(sesion);
        }
        System.out.println("Cliente desconectado");
    }

    @Override
    public void onError(WebSocket conexion, Exception e) {
        System.err.println("Error en WebSocket: " + e.getMessage());
    }

    @Override
    public void onStart() {
        System.out.println("Servidor WebSocket escuchando en el puerto " + getPort());
    }

    public static void main(String[] args) {
        // Los servicios en la nube (Render) indican el puerto en la variable PORT.
        String puertoEntorno = System.getenv("PORT");
        int puerto = puertoEntorno != null ? Integer.parseInt(puertoEntorno) : 8080;
        new ServidorWebSocket(puerto).start(); // start() arranca el servidor en sus propios hilos
    }
}