package dev.vasistas.phone;

import android.os.SystemClock;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import org.json.JSONObject;

/** The iPhone runner's commands, each after a handshake: a JSON line and optional bytes come back. */
final class Server implements Runnable {
    static final int PORT = 27183;
    private static final long PATIENCE = 5000;

    static final class Reply {
        final JSONObject header = new JSONObject();
        byte[] body = new byte[0];
    }

    interface Handler { Reply handle(JSONObject request) throws Exception; }

    private final Handler handler;
    private final ExecutorService callers = new ThreadPoolExecutor(0, 16, 10, TimeUnit.SECONDS, new SynchronousQueue<>());
    private final ServerSocket socket;

    Server(Handler handler) throws IOException {
        this.handler = handler;
        // Loopback only: nothing on the network can knock.
        socket = new ServerSocket(PORT, 8, InetAddress.getByAddress(new byte[] {127, 0, 0, 1}));
        new Thread(this, "vasistas").start();
    }

    void close() { try { socket.close(); } catch (IOException ignored) {} }

    // Whoever connects waits its turn beside the others: one that stalls holds back nobody.
    @Override public void run() {
        while (!socket.isClosed()) {
            try {
                Socket client = socket.accept();
                try { callers.execute(() -> serve(client)); }
                catch (RejectedExecutionException full) { client.close(); }
            } catch (IOException ignored) {
                // A client that leaves early only ends its own connection.
            }
        }
        callers.shutdown();
    }

    private void serve(Socket client) {
        try (Socket open = client) { answer(open); }
        catch (Exception | StackOverflowError ignored) { /* JSON nested without end is no reason to stop. */ }
    }

    /** Both ends prove they hold the key before anything is said, so a program that took
     *  the port in place of Vasistas learns neither the key nor the command. */
    private void answer(Socket client) throws Exception {
        long deadline = SystemClock.elapsedRealtime() + PATIENCE;
        String hello = new JSONObject(readLine(client, deadline, 1024)).getString("hello");
        byte[] random = new byte[16];
        new SecureRandom().nextBytes(random);
        StringBuilder hex = new StringBuilder();
        for (byte b : random) hex.append(String.format("%02x", b));
        String nonce = hex.toString();
        String proof = Session.prove("phone:" + hello + ":" + nonce);
        if (proof == null) { refuse(client); return; }
        client.getOutputStream().write((new JSONObject().put("proof", proof).put("nonce", nonce) + "\n").getBytes(StandardCharsets.UTF_8));

        JSONObject envelope = new JSONObject(readLine(client, deadline, 262_144));
        String body = envelope.getString("body");
        String signed = "computer:" + hello + ":" + nonce + ":" + body;
        // One command at a time. The key is checked when its turn comes: the session may have ended meanwhile.
        synchronized (handler) {
            if (Session.accepts(envelope.optString("proof"), signed)) carryOut(client, new JSONObject(body), handler);
            else refuse(client);
        }
    }

    /** Lets the computer begin a new session: the key goes with the app's process. */
    static void refuse(Socket client) throws Exception { refuse(client, "no-session"); }

    static void refuse(Socket client, String why) throws Exception {
        Reply refusal = new Reply();
        refusal.header.put("error", why);
        send(client, refusal);
    }

    static void carryOut(Socket client, JSONObject request, Handler handler) throws Exception {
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

    static void send(Socket client, Reply reply) throws Exception {
        reply.header.put("ok", !reply.header.has("error"));
        reply.header.put("bytes", reply.body.length);
        OutputStream output = client.getOutputStream();
        output.write((reply.header + "\n").getBytes(StandardCharsets.UTF_8));
        output.write(reply.body);
        output.flush();
    }

    /** The whole line has to come before the deadline, however slowly its bytes trickle in. */
    static String readLine(Socket client, long deadline, int limit) throws IOException {
        InputStream input = client.getInputStream();
        ByteArrayOutputStream line = new ByteArrayOutputStream();
        byte[] chunk = new byte[8192];
        while (line.size() <= limit) {
            long remaining = deadline - SystemClock.elapsedRealtime();
            if (remaining <= 0) break;
            client.setSoTimeout((int) remaining);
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
