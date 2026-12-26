import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

import static java.net.http.HttpResponse.BodyHandlers.ofString;
import static java.nio.charset.StandardCharsets.UTF_8;

public class VirtualFetch {
    static final int COUNT = 16;

    static String json(int id) {
        return "{\"id\":" + id + ",\"title\":\"Book #" + id + "\"}";
    }

    static void serve(HttpExchange exchange) throws IOException {
        try (exchange) {
            String path = exchange.getRequestURI().getPath();
            exchange.getResponseHeaders().set("Connection", "close");
            if (!exchange.getRequestMethod().equals("GET") || !path.matches("/books/[0-9]+")) {
                exchange.sendResponseHeaders(404, -1);
                return;
            }
            Thread.sleep(25);
            byte[] body = json(Integer.parseInt(path.substring(7))).getBytes(UTF_8);
            exchange.getResponseHeaders().set("Content-Type", "application/json");
            exchange.sendResponseHeaders(200, body.length);
            exchange.getResponseBody().write(body);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    static void report(String mode, List<HttpResponse<String>> responses) {
        if (responses.size() != COUNT) throw new AssertionError(mode);
        var titles = new ArrayList<String>();
        for (int i = 0; i < COUNT; i++) {
            var response = responses.get(i);
            if (response.statusCode() != 200 || !response.body().equals(json(i + 1))) {
                throw new AssertionError(response.body());
            }
            String body = response.body();
            titles.add(body.substring(body.indexOf("Book #"), body.length() - 2));
        }
        System.out.printf("%s count=%d first=%s last=%s%n", mode, titles.size(), titles.getFirst(), titles.getLast());
    }

    public static void main(String[] args) throws Exception {
        var server = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 32);
        try (var threads = Executors.newVirtualThreadPerTaskExecutor();
             var client = HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).build()) {
            server.setExecutor(threads);
            server.createContext("/", VirtualFetch::serve);
            server.start();
            try {
                var requests = new ArrayList<HttpRequest>();
                String base = "http://127.0.0.1:" + server.getAddress().getPort();
                for (int id = 1; id <= COUNT; id++) {
                    requests.add(HttpRequest.newBuilder(URI.create(base + "/books/" + id))
                            .timeout(Duration.ofSeconds(5)).build());
                }

                var serial = new ArrayList<HttpResponse<String>>();
                for (var request : requests) serial.add(client.send(request, ofString()));
                report("serial", serial);

                var batch = requests.stream().map(r -> client.sendAsync(r, ofString())).toList();
                report("reactor", batch.stream().map(f -> f.join()).toList());

                var jobs = new ArrayList<Future<HttpResponse<String>>>();
                for (var request : requests) jobs.add(threads.submit(() -> client.send(request, ofString())));
                var tasks = new ArrayList<HttpResponse<String>>();
                for (var job : jobs) tasks.add(job.get());
                report("tasks", tasks);
            } finally {
                server.stop(0);
            }
        }
    }
}
