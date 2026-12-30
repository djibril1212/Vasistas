package dev.vasistas.phone;

import android.content.Context;
import android.net.ConnectivityManager;
import android.net.LinkAddress;
import android.net.LinkProperties;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.nsd.NsdManager;
import android.net.nsd.NsdServiceInfo;
import android.os.Build;
import android.os.SystemClock;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import java.io.IOException;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.security.GeneralSecurityException;
import java.security.KeyPairGenerator;
import java.security.KeyStore;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.security.cert.Certificate;
import java.security.spec.ECGenParameterSpec;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.SynchronousQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;
import org.json.JSONObject;

/** The same commands over Wi-Fi, for the one computer the person paired. Everything goes through TLS,
 *  under a key that never leaves the phone's keystore and that the computer recognizes. */
final class Wifi implements Runnable {
    static final int PORT = 27184;
    private static final String ALIAS = "wifi";
    private static final long PATIENCE = 5000;

    private final Context context;
    private final Server.Handler handler;
    private final SSLContext tls;
    private final String certificate;
    private final ServerSocket socket;
    // Few and apart from those of the cable: strangers on the network can't use those up.
    private final ExecutorService callers = new ThreadPoolExecutor(0, 6, 10, TimeUnit.SECONDS, new SynchronousQueue<>());
    private final ScheduledExecutorService clock = Executors.newSingleThreadScheduledExecutor();
    private final NsdManager.RegistrationListener announcement = new NsdManager.RegistrationListener() {
        @Override public void onRegistrationFailed(NsdServiceInfo service, int error) {}
        @Override public void onUnregistrationFailed(NsdServiceInfo service, int error) {}
        @Override public void onServiceRegistered(NsdServiceInfo service) {}
        @Override public void onServiceUnregistered(NsdServiceInfo service) {}
    };

    Wifi(Context context, Server.Handler handler) throws IOException, GeneralSecurityException {
        this.context = context;
        this.handler = handler;
        KeyStore keys = KeyStore.getInstance("AndroidKeyStore");
        keys.load(null);
        if (!keys.containsAlias(ALIAS)) {
            KeyPairGenerator generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore");
            generator.initialize(new KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                    .setAlgorithmParameterSpec(new ECGenParameterSpec("secp256r1"))
                    .setDigests(KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256).build());
            generator.generateKeyPair();
        }
        Certificate own = keys.getCertificate(ALIAS);
        certificate = Pairing.hex(MessageDigest.getInstance("SHA-256").digest(own.getEncoded()));
        KeyManagerFactory manager = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        manager.init(keys, null);
        tls = SSLContext.getInstance("TLSv1.3");
        tls.init(manager.getKeyManagers(), null, null);

        // IPv4 only: behind a home router, its addresses can't be reached from the internet.
        socket = new ServerSocket();
        socket.setReuseAddress(true);
        socket.bind(new InetSocketAddress(InetAddress.getByAddress(new byte[] {0, 0, 0, 0}), PORT), 8);
        new Thread(this, "vasistas-wifi").start();

        NsdServiceInfo service = new NsdServiceInfo();
        service.setServiceName(Build.MODEL);
        service.setServiceType("_vasistas._tcp");
        service.setPort(PORT);
        context.getSystemService(NsdManager.class).registerService(service, NsdManager.PROTOCOL_DNS_SD, announcement);
    }

    void close() {
        try { context.getSystemService(NsdManager.class).unregisterService(announcement); }
        catch (IllegalArgumentException neverAnnounced) { /* Nothing to take back. */ }
        try { socket.close(); } catch (IOException ignored) {}
    }

    @Override public void run() {
        while (!socket.isClosed()) {
            try {
                Socket client = socket.accept();
                try {
                    if (!fromHere(client)) client.close();
                    else callers.execute(() -> serve(client));
                } catch (RejectedExecutionException full) { client.close(); }
            } catch (IOException ignored) {
                // A client that leaves early only ends its own connection.
            }
        }
        callers.shutdown();
        clock.shutdown();
    }

    /** The port is open on every network the phone is on. Only the Wi-Fi's own addresses get an answer. */
    private boolean fromHere(Socket client) {
        InetAddress other = client.getInetAddress();
        return other instanceof Inet4Address && (other.isSiteLocalAddress() || other.isLinkLocalAddress())
                && addresses(context).contains(client.getLocalAddress());
    }

    static List<InetAddress> addresses(Context context) {
        List<InetAddress> found = new ArrayList<>();
        ConnectivityManager networks = context.getSystemService(ConnectivityManager.class);
        for (Network network : networks.getAllNetworks()) {
            NetworkCapabilities kind = networks.getNetworkCapabilities(network);
            LinkProperties link = networks.getLinkProperties(network);
            if (kind == null || link == null || kind.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
                    || !(kind.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || kind.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET))) continue;
            for (LinkAddress address : link.getLinkAddresses()) {
                if (address.getAddress() instanceof Inet4Address) found.add(address.getAddress());
            }
        }
        return found;
    }

    private void serve(Socket client) {
        // One limit for the whole introduction, however slowly it trickles in.
        ScheduledFuture<?> limit = clock.schedule(() -> close(client), PATIENCE, TimeUnit.MILLISECONDS);
        try (SSLSocket secure = (SSLSocket) tls.getSocketFactory().createSocket(client, null, client.getPort(), true)) {
            secure.setUseClientMode(false);
            secure.setEnabledProtocols(new String[] {"TLSv1.3"});
            secure.startHandshake();
            JSONObject request = new JSONObject(Server.readLine(secure, SystemClock.elapsedRealtime() + PATIENCE, 262_144));
            limit.cancel(false);
            if (request.has("pair")) pair(secure, request);
            else answer(secure, request);
        } catch (Exception | StackOverflowError ignored) {
            // Anyone on the network can send nonsense, or JSON nested without end: it only ends their connection.
        } finally {
            limit.cancel(false);
            close(client);
        }
    }

    private static void close(Socket client) { try { client.close(); } catch (IOException ignored) {} }

    private void answer(Socket client, JSONObject request) throws Exception {
        String key = request.optString("token");
        request.remove("token");
        // One command at a time, those of the cable included. The key is checked when its turn comes.
        synchronized (handler) {
            if (!Pairing.knows(context, key)) { Server.refuse(client, "not-paired"); return; }
            if (request.optString("cmd").equals("begin")) {
                if (Pairing.open()) { Server.refuse(client, "pairing"); return; }
                Session.begin(key);
                request.put("cmd", "ping");
            }
            if (Session.holds(key)) Server.carryOut(client, request, handler);
            else Server.refuse(client);
        }
    }

    /** The computer first commits to its key without showing it, so that nobody in between can search
     *  for one that gives the digits they want. */
    private void pair(Socket client, JSONObject request) throws Exception {
        String commitment = request.getString("pair");
        if (!Pairing.attempt()) { Server.refuse(client, "not-pairing"); return; }
        byte[] random = new byte[16];
        new SecureRandom().nextBytes(random);
        String nonce = Pairing.hex(random);
        Server.Reply first = new Server.Reply();
        first.header.put("nonce", nonce);
        Server.send(client, first);

        String key = new JSONObject(Server.readLine(client, SystemClock.elapsedRealtime() + PATIENCE, 4096)).getString("key");
        if (!key.matches("[0-9a-f]{64}") || !Pairing.hash(key).equals(commitment)) { Server.refuse(client, "not-pairing"); return; }
        String name = request.optString("name").replaceAll("[^\\p{L}\\p{N}\\p{Zs}\\p{P}]", "").trim();
        if (name.isEmpty()) name = "?";
        if (name.length() > 40) name = name.substring(0, 40);

        CompletableFuture<Boolean> answer = Pairing.ask(name, Pairing.digits(certificate, key, nonce));
        if (answer == null) { Server.refuse(client, "not-pairing"); return; }
        boolean same = false;
        try {
            // Both people must agree, so that neither end remembers what the other turned down.
            long deadline = SystemClock.elapsedRealtime() + 60_000;
            same = answer.get(60, TimeUnit.SECONDS)
                    && new JSONObject(Server.readLine(client, deadline, 4096)).optBoolean("same");
            same = same && Pairing.admit(context, answer, name, key);
        } catch (TimeoutException nobodyAnswered) {
            // As good as a no.
        } finally { Pairing.drop(answer); }
        if (same) Server.send(client, new Server.Reply());
        else Server.refuse(client, "refused");
    }
}
