import java.io.IOException;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorCompletionService;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

public class Mirrors {
    record Mirror(String name, int delayMs, boolean ok) implements Callable<String> {
        public String call() throws Exception {
            Thread.sleep(delayMs);
            if (!ok) throw new IOException(name + " unavailable");
            return "from-" + name;
        }
    }

    static void join(ExecutorService pool) throws InterruptedException {
        pool.shutdownNow();
        while (!pool.awaitTermination(1, TimeUnit.SECONDS)) {
            // A cancelled Future can be done before its worker finishes cleanup.
        }
    }

    static String race(Mirror primary, Mirror backup, boolean firstSuccess) throws Exception {
        var pool = Executors.newFixedThreadPool(2);
        var results = new ExecutorCompletionService<String>(pool);
        Future<String> a = results.submit(primary);
        Future<String> b = results.submit(backup);
        try {
            for (int i = 0; i < 2; i++) {
                try {
                    return results.take().get();
                } catch (ExecutionException error) {
                    if (!firstSuccess) throw error;
                }
            }
            // Both failed. Re-throw the primary's error, regardless of finish order.
            return a.get();
        } finally {
            a.cancel(true);
            b.cancel(true);
            join(pool);
        }
    }

    static String download(Map<String, String> files, String path, int chunks,
                           int delayMs, int timeoutMs) throws Exception {
        var pool = Executors.newSingleThreadExecutor();
        Future<String> writer = pool.submit(() -> {
            var body = new StringBuilder();
            String part = path + ".part";
            try {
                for (int i = 1; i <= chunks; i++) {
                    Thread.sleep(delayMs);
                    body.append("chunk-").append(i).append('\n');
                    files.put(part, body.toString());
                }
                return body.toString();
            } finally {
                files.remove(part);
            }
        });
        try {
            String body = writer.get(timeoutMs, TimeUnit.MILLISECONDS);
            files.put(path, body);
            return body;
        } finally {
            writer.cancel(true);
            join(pool);
        }
    }

    public static void main(String[] args) throws Exception {
        System.out.println("race winner=" + race(
                new Mirror("primary", 80, true), new Mirror("backup", 10, true), false));
        System.out.println("race_ok winner=" + race(
                new Mirror("primary", 5, false), new Mirror("backup", 25, true), true));

        var files = new HashMap<String, String>();
        try {
            download(files, "slow.txt", 4, 30, 45);
            throw new AssertionError("expected timeout");
        } catch (TimeoutException expected) {
            System.out.println("timeout status=timed_out clean=" + files.isEmpty());
        }
        String body = download(files, "fast.txt", 3, 5, 200);
        boolean clean = body.equals(files.get("fast.txt")) && !files.containsKey("fast.txt.part");
        System.out.println("complete status=ok lines=" + body.lines().count() + " clean=" + clean);
    }
}
