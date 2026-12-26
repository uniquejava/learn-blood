import java.util.ArrayList;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ForkJoinPool;
import java.util.concurrent.Future;

public class Pool {
    static long sum(long[] scores) {
        long total = 0;
        for (long score : scores) {
            if (score >= 60) total += score + 5;
        }
        return total;
    }

    static long scoped(ExecutorService pool, long[][] chunks) throws Exception {
        var tasks = new ArrayList<Future<Long>>();
        for (long[] chunk : chunks) {
            tasks.add(pool.submit(() -> sum(chunk)));
        }
        long total = 0;
        for (var task : tasks) total += task.get();
        return total;
    }

    static long parMap(ExecutorService pool, long[][] chunks) throws Exception {
        var jobs = new ArrayList<Callable<Long>>();
        for (long[] chunk : chunks) jobs.add(() -> sum(chunk));
        long total = 0;
        for (var task : pool.invokeAll(jobs)) total += task.get();
        return total;
    }

    static void report(String mode, long total) {
        if (total != 33_800_000) throw new AssertionError(total);
        System.out.println(mode + " chunks=64 sum=" + total);
    }

    public static void main(String[] args) throws Exception {
        long[][] chunks = new long[64][1_000_000 / 64];
        int start = 0;
        for (long[] chunk : chunks) {
            for (int j = 0; j < chunk.length; j++) chunk[j] = (start + j) % 100;
            start += chunk.length;
        }

        var pool = new ForkJoinPool();
        var bounded = Executors.newFixedThreadPool(4);
        try {
            report("scope", scoped(pool, chunks));
            report("par_map", parMap(pool, chunks));
            report("bounded max=4", scoped(bounded, chunks));
        } finally {
            bounded.shutdown();
            pool.shutdown();
        }
    }
}
