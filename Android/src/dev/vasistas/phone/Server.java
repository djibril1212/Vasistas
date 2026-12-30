package dev.vasistas.phone;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import org.json.JSONObject;

/** The protocol of the iPhone runner: a JSON line in, then a JSON line and optional bytes out. */
final class Server implements Runnable {
    static final int PORT = 27183;

    static final class Reply {
        final JSONObject header = new JSONObject();
        byte[] body = new byte[0];
    }

    interface Handler { Reply handle(JSONObject request) throws Exception; }

    private final Handler handler;
    private final ServerSocket socket;

    Server(Handler handler) throws IOException {
        this.handler = handler;
        // Loopback only: nothing on the network can knock.
        socket = new ServerSocket(PORT, 8, InetAddress.getByAddress(new byte[] {127, 0, 0, 1}));
        new Thread(this, "vasistas").start();
    }

    void close() { try { socket.close(); } catch (IOException ignored) {} }

    // One command at a time, in the order they came.
    @Override public void run() {
        while (!socket.isClosed()) {
            try (Socket client = socket.accept()) {
                client.setSoTimeout(5000);
                answer(client);
            } catch (Exception ignored) {
                // A client that leaves early only ends its own connection.
            }
        }
    }

    private void answer(Socket client) throws Exception {
        JSONObject request = new JSONObject(readLine(client.getInputStream()));
        if (!Session.accepts(request.optString("token"))) {
            // The key goes with the app's process. Saying so lets the computer begin a new session.
            Reply refusal = new Reply();
            refusal.header.put("error", "no-session");
            send(client, refusal);
            return;
        }
        String command = request.optString("cmd");
        boolean probing = command.equals("ping") || (command.equals("access") && request.optBoolean("probe"));
        if (!probing) Session.touch();
        Reply reply;
        try {
            reply = handler.handle(request);
        } catch (Problem problem) {
            reply = new Reply();
            reply.header.put("error", problem.getMessage());
        } catch (Exception error) {
            reply = new Reply();
            reply.header.put("error", "The phone couldn't do that: " + error.getClass().getSimpleName());
        }
        send(client, reply);
    }

    private static void send(Socket client, Reply reply) throws Exception {
        reply.header.put("ok", !reply.header.has("error"));
        reply.header.put("bytes", reply.body.length);
        OutputStream output = client.getOutputStream();
        output.write((reply.header + "\n").getBytes(StandardCharsets.UTF_8));
        output.write(reply.body);
        output.flush();
    }

    private static String readLine(InputStream input) throws IOException {
        ByteArrayOutputStream line = new ByteArrayOutputStream();
        byte[] chunk = new byte[8192];
        while (line.size() <= 262_144) {
            int count = input.read(chunk);
            if (count < 0) break;
            for (int i = 0; i < count; i++) {
                if (chunk[i] == '\n') {
                    line.write(chunk, 0, i);
                    return line.toString("UTF-8");
                }
            }
            line.write(chunk, 0, count);
        }
        throw new IOException("No command.");
    }
}

/** A refusal worded for the person or the agent at the computer. */
final class Problem extends Exception {
    Problem(String message) { super(message); }
}
