import java.util.ArrayList;
import java.util.HashMap;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicInteger;

public class Pipeline {
    record Page(int id, String body) {}

    static void probe() {
        var ch = new ArrayBlockingQueue<Integer>(2);
        int overflow = 0;
        for (int id = 1; id <= 5; id++) {
            if (!ch.offer(id)) overflow++;
        }
        int accepted = 0;
        while (ch.poll() != null) accepted++;
        System.out.println("probe accepted=" + accepted + " overflow=" + overflow);
    }

    public static void main(String[] args) throws Exception {
        probe();
        var jobs = new ArrayBlockingQueue<Integer>(2);
        var ready = new ArrayBlockingQueue<Page>(2);
        var inFlight = new AtomicInteger();
        var peak = new AtomicInteger();
        var pool = Executors.newFixedThreadPool(3);
        try {
            var producer = pool.submit(() -> {
                for (int id = 1; id <= 12; id++) jobs.put(id);
                // One end marker per worker.
                jobs.put(0);
                jobs.put(0);
                return null;
            });
            var workers = new ArrayList<Future<?>>();
            for (int i = 0; i < 2; i++) {
                workers.add(pool.submit(() -> {
                    int id;
                    while ((id = jobs.take()) != 0) {
                        var page = new Page(id, "book #" + id);
                        peak.accumulateAndGet(inFlight.incrementAndGet(), Math::max);
                        ready.put(page);
                    }
                    ready.put(new Page(0, ""));
                    return null;
                }));
            }

            var files = new HashMap<String, String>();
            int finished = 0;
            while (finished < workers.size()) {
                var page = ready.take();
                if (page.id() == 0) {
                    finished++;
                    continue;
                }
                Thread.sleep(10);
                files.put("book-" + page.id() + ".txt", page.body());
                inFlight.decrementAndGet();
            }
            producer.get();
            for (var worker : workers) worker.get();
            if (files.size() != 12 || peak.get() > 5) throw new AssertionError();
            System.out.println("pipeline total=12 workers=2 cap=2 written=" + files.size() + " bounded=true");
        } finally {
            pool.shutdownNow();
        }
    }
}
